import 'dart:ui';

import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/credential_store.dart';
import '../accounts/mail_account.dart';
import '../l10n/l10n.dart';
import '../notify/new_mail_check.dart';
import '../notify/notify_host.dart';
import '../protocol/mail_backend.dart';
import 'outbox.dart';
import 'outbox_providers.dart';

/// The notification slot of "not sent" (new mail uses one per account).
const outboxNotifySlot = 90;

/// The outbox run Android starts while the app is closed
/// (ChannelOutboxScheduler.job):
/// sends what is due with the phone-only passwords, tells about a message
/// that failed for the first time or now waits for the user, and asks for
/// the next run. Returns what it did.
Future<OutboxRun> runOutboxInBackground({
  required OutboxStore store,
  required CredentialStore credentials,
  required MailBackend Function(MailAccount account, String secret) connect,
  required NotifyHost host,
  required OutboxScheduler scheduler,
  required PreferencesStore notifyStore,
}) async {
  final run = await runOutbox(
    store: store,
    backendFor: (e) async {
      final secret = await credentials.read(e.account.id);
      if (secret == null || secret.isEmpty) {
        throw const MailException(MailFailure.signIn, 'No password');
      }
      return connect(e.account, secret);
    },
    release: (b) => b.close(),
  );
  final tell = [
    for (final e in run.failed)
      if (e.attempts == 1 || e.held) e,
  ];
  if (tell.isNotEmpty && await host.notificationsAllowed()) {
    final language = (await NotifySettings.load(notifyStore)).language;
    final l = lookupAppL10n(
      AppL10n.supportedLocales.any((x) => x.languageCode == language)
          ? Locale(language)
          : const Locale('en'),
    );
    final e = tell.last;
    final reason = switch (e.failure) {
      MailFailure.signIn => l.outboxReasonSignIn,
      MailFailure.certificate => l.outboxReasonCertificate,
      MailFailure.server => l.outboxReasonServer,
      _ => l.outboxReasonOffline,
    };
    await host.notify(
      slot: outboxNotifySlot,
      channel: l.outboxNotifyChannel,
      title: l.outboxNotifyTitle,
      // Only why: who it was for and the subject stay off the screen.
      text: l.outboxFailedSnack(reason),
    );
  }
  await scheduler.wakeAt(nextWake(await store.all()));
  return run;
}
