import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/mail_account.dart';
import 'new_mail_check.dart';
import 'notify_host.dart';

/// Where the check's settings live: this phone's Keystore, readable while
/// the app is locked. Tests keep them in memory.
final notifyStoreProvider = Provider<PreferencesStore>(
  (ref) => SecurePreferencesStore(),
);

final notifyHostProvider = Provider<NotifyHost>(
  (ref) => const ChannelNotifyHost(),
);

final newMailNotifyProvider =
    AsyncNotifierProvider<NewMailNotify, NotifySettings>(NewMailNotify.new);

/// The Settings switches for new-mail notifications.
class NewMailNotify extends AsyncNotifier<NotifySettings> {
  PreferencesStore get _store => ref.read(notifyStoreProvider);
  NotifyHost get _host => ref.read(notifyHostProvider);

  @override
  Future<NotifySettings> build() => NotifySettings.load(_store);

  /// What is stored now: the check may have moved its markers on since
  /// this screen read them, and they are never overwritten with older ones.
  Future<NotifySettings> _latest() => NotifySettings.load(_store);

  Future<void> _save(NotifySettings next) async {
    await next.save(_store);
    if (ref.mounted) state = AsyncData(next);
  }

  /// Switches the check on (after Android lets the app notify) or off.
  /// False when Android or the user refused notifications.
  Future<bool> setOn(
    bool on, {
    required List<MailAccount> accounts,
    required String language,
  }) async {
    final now = await _latest();
    if (!on) {
      // Off: the copies of the server settings go too.
      await _save(now.copyWith(on: false, accounts: const []));
      await _host.cancel();
      return true;
    }
    if (!await _host.askNotifications()) return false;
    await _save(
      now.copyWith(on: true, language: language).withAccounts(accounts),
    );
    await _host.schedule();
    return true;
  }

  Future<void> setDetails(bool details) async {
    await _save((await _latest()).copyWith(details: details));
  }

  /// Keeps the check's copy of the accounts and language up to date.
  Future<void> accountsChanged(
    List<MailAccount> accounts,
    String language,
  ) async {
    final now = await _latest();
    if (!now.on) return;
    await _save(now.copyWith(language: language).withAccounts(accounts));
    // Kept as it is when already scheduled.
    await _host.schedule();
  }
}
