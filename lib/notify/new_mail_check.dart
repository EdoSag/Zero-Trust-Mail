import 'dart:convert';
import 'dart:ui';

import 'package:clock/clock.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/credential_store.dart';
import '../accounts/mail_account.dart';
import '../l10n/l10n.dart';
import '../protocol/imap_backend.dart';
import '../protocol/mail_backend.dart';
import '../snooze/snooze.dart';
import '../widget/home_widget.dart';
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
            checked: before[a.id]?.checked ?? false,
            top: before[a.id]?.top,
            validity: before[a.id]?.validity,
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
    this.checked = false,
    this.top,
    this.validity,
  });

  final MailAccount account;

  /// Ids of the newest inbox messages at the last check.
  final List<String> known;

  /// Whether the inbox was looked at once: the first look only notes
  /// where things stand.
  final bool checked;

  /// The highest IMAP UID seen. UIDs only grow as mail arrives, unlike the
  /// sender's Date header, so anything above it is new.
  final int? top;

  /// The inbox's UIDVALIDITY with [top]; when the server changes it, UIDs
  /// start over and the next look sets a new starting point.
  final int? validity;

  Map<String, Object?> toJson() => {
    'id': account.id,
    'account': account.toJson(),
    'known': known,
    'checked': checked,
    'top': top,
    'validity': validity,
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
      checked: json['checked'] == true,
      top: (json['top'] as num?)?.toInt(),
      validity: (json['validity'] as num?)?.toInt(),
    );
  }
}

/// How many of the newest inbox messages the check reads.
const _window = 20;

/// The id of the inbox on IMAP servers.
const inboxId = 'INBOX';

/// The check, run by Android about every 15 minutes without a screen (see
/// ChannelNotifyHost.newMailJob): for each account, reads the newest inbox
/// messages and posts one notification for the unread ones that arrived
/// since the last look. The first look only notes where things stand.
/// Returns how many messages it told about.
Future<int> runNewMailCheck({
  required PreferencesStore store,
  required CredentialStore credentials,
  required MailBackend Function(MailAccount account, String secret) connect,
  required NotifyHost host,
  WidgetHost? widget,
}) async {
  final settings = await NotifySettings.load(store);
  if (!settings.on) return 0;
  final details = widget != null && await widgetDetails(store);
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
      await _wakeSnoozed(store, backend, watched.account.id);
      final changes = await backend.changes(inboxId, limit: _window);
      final latest = changes.upserted;
      if (widget != null) {
        try {
          await showInboxOnWidget(
            widget,
            watched.account.id,
            latest,
            details: details,
          );
        } on Object {
          // The home screen keeps what it had.
        }
      }
      final validity = ImapWindow.decode(changes.state)?.uidValidity;
      int? topNow = watched.top;
      for (final m in latest) {
        final uid = int.tryParse(m.id);
        if (uid != null && (topNow == null || uid > topNow)) topNow = uid;
      }
      final restarted =
          validity != null &&
          watched.validity != null &&
          validity != watched.validity;
      final fresh = <MessageSummary>[];
      if (watched.checked && !restarted) {
        final known = watched.known.toSet();
        for (final m in latest) {
          if (m.seen) continue;
          final uid = int.tryParse(m.id);
          final top = watched.top;
          // Arrival order, never the sender's clock.
          final isNew = uid != null && top != null
              ? uid > top
              : !known.contains(m.id);
          if (isNew) fresh.add(m);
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
          checked: true,
          top: restarted ? _highest(latest) : topNow,
          validity: validity ?? watched.validity,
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

/// Snoozed mail that is due goes back, unread, so this look tells about
/// it as new mail. A failure leaves it for the next look.
Future<void> _wakeSnoozed(
  PreferencesStore store,
  MailBackend backend,
  String accountId,
) async {
  final alarms = SnoozeAlarms(store);
  final now = clock.now();
  final due = [
    for (final a in await alarms.all())
      if (a.accountId == accountId && !a.until.isAfter(now)) a,
  ];
  if (due.isEmpty) return;
  try {
    await alarms.remove(accountId, await wakeSnoozed(backend, due));
  } on Object {
    // Still snoozed; tried again next time.
  }
}

int? _highest(List<MessageSummary> messages) {
  int? top;
  for (final m in messages) {
    final uid = int.tryParse(m.id);
    if (uid != null && (top == null || uid > top)) top = uid;
  }
  return top;
}
