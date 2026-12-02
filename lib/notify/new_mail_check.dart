import 'dart:convert';
import 'dart:ui';

import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/credential_store.dart';
import '../accounts/mail_account.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import 'notify_host.dart';

/// What the new-mail check needs, kept on this phone only (Android
/// Keystore, like the passwords): whether it is on, and a copy of each
/// account's server settings. The vault is locked when the check runs, so
/// it can't read the accounts from the encrypted store.
class NotifySettings {
  const NotifySettings({
    this.on = false,
    this.details = false,
    this.language = 'en',
    this.accounts = const [],
  });

  final bool on;

  /// Show who it is from and the subject. Off: only how many.
  final bool details;

  /// The app's language when the settings were last written.
  final String language;
  final List<WatchedAccount> accounts;

  static const key = 'mail_notify';

  NotifySettings copyWith({
    bool? on,
    bool? details,
    String? language,
    List<WatchedAccount>? accounts,
  }) => NotifySettings(
    on: on ?? this.on,
    details: details ?? this.details,
    language: language ?? this.language,
    accounts: accounts ?? this.accounts,
  );

  Map<String, Object?> toJson() => {
    'on': on,
    'details': details,
    'lang': language,
    'accounts': [for (final a in accounts) a.toJson()],
  };

  static NotifySettings fromJson(Object? json) {
    if (json is! Map<String, Object?>) return const NotifySettings();
    return NotifySettings(
      on: json['on'] == true,
      details: json['details'] == true,
      language: json['lang'] as String? ?? 'en',
      accounts: [
        for (final a in (json['accounts'] as List<Object?>?) ?? const [])
          ?WatchedAccount.fromJson(a),
      ],
    );
  }

  static Future<NotifySettings> load(PreferencesStore store) async {
    final raw = await store.read(key);
    if (raw == null) return const NotifySettings();
    try {
      return fromJson(jsonDecode(raw));
    } on FormatException {
      return const NotifySettings();
    }
  }

  Future<void> save(PreferencesStore store) =>
      store.write(key, jsonEncode(toJson()));

  /// [list] as the accounts to watch, keeping what was already seen of
  /// each one that stays.
  NotifySettings withAccounts(List<MailAccount> list) {
    final before = {for (final a in accounts) a.account.id: a};
    return copyWith(
      accounts: [
        for (final a in list)
          WatchedAccount(
            account: a,
            known: before[a.id]?.known ?? const [],
            newest: before[a.id]?.newest,
          ),
      ],
    );
  }
}

/// One account the check looks at, and what it saw last time.
class WatchedAccount {
  const WatchedAccount({
    required this.account,
    this.known = const [],
    this.newest,
  });

  final MailAccount account;

  /// Ids of the newest inbox messages at the last check.
  final List<String> known;

  /// The newest date seen in the inbox, in milliseconds; null before the
  /// first check.
  final int? newest;

  Map<String, Object?> toJson() => {
    'id': account.id,
    'account': account.toJson(),
    'known': known,
    'newest': newest,
  };

  static WatchedAccount? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final raw = json['account'];
    if (id is! String || raw is! Map<String, Object?>) return null;
    final account = MailAccount.fromJson(id, raw);
    if (account == null) return null;
    return WatchedAccount(
      account: account,
      known: [for (final k in (json['known'] as List<Object?>?) ?? []) '$k'],
      newest: (json['newest'] as num?)?.toInt(),
    );
  }
}

/// How many of the newest inbox messages the check reads.
const _window = 20;

/// The id of the inbox on IMAP servers.
const inboxId = 'INBOX';

/// The check, run by Android about every 15 minutes without a screen (see
/// MailCheck.kt): for each account, reads the newest inbox messages and
/// posts one notification for the unread ones that arrived since the last
/// look. The first look only notes where things stand. Returns how many
/// messages it told about.
Future<int> runNewMailCheck({
  required PreferencesStore store,
  required CredentialStore credentials,
  required MailBackend Function(MailAccount account, String secret) connect,
  required NotifyHost host,
}) async {
  final settings = await NotifySettings.load(store);
  if (!settings.on) return 0;
  final l = lookupAppL10n(
    AppL10n.supportedLocales.any((x) => x.languageCode == settings.language)
        ? Locale(settings.language)
        : const Locale('en'),
  );
  final allowed = await host.notificationsAllowed();
  var told = 0;
  final after = <WatchedAccount>[];
  for (final (i, watched) in settings.accounts.indexed) {
    final secret = await credentials.read(watched.account.id);
    if (secret == null || secret.isEmpty) {
      after.add(watched);
      continue;
    }
    final backend = connect(watched.account, secret);
    try {
      final changes = await backend.changes(inboxId, limit: _window);
      final latest = changes.upserted;
      final newestNow = latest.isEmpty
          ? watched.newest
          : latest
                .map((m) => m.date.millisecondsSinceEpoch)
                .reduce((a, b) => a > b ? a : b);
      final fresh = <MessageSummary>[];
      if (watched.newest case final newest?) {
        final known = watched.known.toSet();
        // A minute's slack for clocks; old mail moved into the inbox is
        // left out.
        final since = newest - const Duration(minutes: 1).inMilliseconds;
        for (final m in latest) {
          if (!m.seen &&
              !known.contains(m.id) &&
              m.date.millisecondsSinceEpoch > since) {
            fresh.add(m);
          }
        }
      }
      if (fresh.isNotEmpty && allowed) {
        fresh.sort((a, b) => b.date.compareTo(a.date));
        final email = watched.account.email;
        final (title, text) = !settings.details
            ? (l.notifyTitle, '${l.notifyCount(fresh.length)} · $email')
            : fresh.length == 1
            ? (fresh.first.from.label, fresh.first.subject)
            : (
                l.notifyCount(fresh.length),
                fresh.map((m) => m.from.label).toSet().join(', '),
              );
        if (await host.notify(
          slot: i,
          channel: l.notifyChannel,
          title: title,
          text: text,
        )) {
          told += fresh.length;
        }
      }
      after.add(
        WatchedAccount(
          account: watched.account,
          known: [for (final m in latest) m.id],
          newest: newestNow ?? DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } on Object {
      // Offline or refused: tried again next time, nothing lost.
      after.add(watched);
    } finally {
      try {
        await backend.close();
      } on Object {
        // Already gone.
      }
    }
  }
  // Read again: the app may have changed the settings meanwhile.
  final now = await NotifySettings.load(store);
  if (now.on) {
    final seen = {for (final a in after) a.account.id: a};
    await now
        .copyWith(
          accounts: [
            for (final a in now.accounts)
              if (seen[a.account.id] case final s?
                  when jsonEncode(s.account.toJson()) ==
                      jsonEncode(a.account.toJson()))
                s
              else
                a,
          ],
        )
        .save(store);
  }
  return told;
}
