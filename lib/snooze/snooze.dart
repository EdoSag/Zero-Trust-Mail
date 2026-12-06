import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../protocol/mail_backend.dart';
import '../store/item_list.dart';

/// The server folder snoozed mail waits in, made when first needed.
const snoozedFolderName = 'Snoozed';

/// How long mail that came back stays at the top of the inbox while unread.
const snoozeBackFor = Duration(days: 3);

/// When and where a snoozed message comes back. What the phone needs to
/// wake it, also with the vault locked: no subject or sender.
class SnoozeAlarm {
  const SnoozeAlarm({
    required this.accountId,
    required this.folderId,
    required this.messageIdHeader,
    required this.returnTo,
    required this.until,
  });

  final String accountId;

  /// The Snoozed folder it waits in.
  final String folderId;
  final String messageIdHeader;

  /// The folder it came from, where it goes back.
  final String returnTo;
  final DateTime until;

  Map<String, Object?> toJson() => {
    'a': accountId,
    'f': folderId,
    'm': messageIdHeader,
    'r': returnTo,
    'u': until.millisecondsSinceEpoch,
  };

  static SnoozeAlarm? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final (a, f, m, r, u) = (
      json['a'],
      json['f'],
      json['m'],
      json['r'],
      json['u'],
    );
    if (a is! String || f is! String || m is! String || r is! String) {
      return null;
    }
    if (u is! int) return null;
    return SnoozeAlarm(
      accountId: a,
      folderId: f,
      messageIdHeader: m,
      returnTo: r,
      until: DateTime.fromMillisecondsSinceEpoch(u),
    );
  }
}

/// A snoozed message as the app shows it: in the vault, so every phone of
/// the account knows it.
class Snooze {
  const Snooze({
    required this.id,
    required this.alarm,
    this.subject = '',
    this.from = '',
    this.back,
  });

  factory Snooze.create(
    SnoozeAlarm alarm, {
    String subject = '',
    String from = '',
  }) =>
      Snooze(id: const Uuid().v4(), alarm: alarm, subject: subject, from: from);

  final String id;
  final SnoozeAlarm alarm;
  final String subject;
  final String from;

  /// When it came back; null while it sleeps.
  final DateTime? back;

  String get accountId => alarm.accountId;
  String get messageIdHeader => alarm.messageIdHeader;
  DateTime get until => alarm.until;

  Snooze wokeAt(DateTime at) =>
      Snooze(id: id, alarm: alarm, subject: subject, from: from, back: at);

  Map<String, Object?> toJson() => {
    ...alarm.toJson(),
    's': subject,
    'w': from,
    if (back case final b?) 'b': b.millisecondsSinceEpoch,
  };

  static Snooze? fromJson(String id, Map<String, Object?> json) {
    final alarm = SnoozeAlarm.fromJson(json);
    if (alarm == null) return null;
    final back = json['b'];
    return Snooze(
      id: id,
      alarm: alarm,
      subject: json['s'] as String? ?? '',
      from: json['w'] as String? ?? '',
      back: back is int ? DateTime.fromMillisecondsSinceEpoch(back) : null,
    );
  }
}

final snoozeCollection = ZtCollection<Snooze?>(
  kind: 'mail_snooze',
  fromJson: (id, json, _) => Snooze.fromJson(id, json),
  toJson: (s) => s!.toJson(),
  idOf: (s) => s!.id,
);

final snoozeListProvider = Provider<ItemList<Snooze>>(
  (ref) => VaultItemList<Snooze>(ref, snoozeCollection),
);

final snoozesProvider = StreamProvider<List<Snooze>>(
  (ref) => ref.watch(snoozeListProvider).watch(),
);

/// This phone's copy of the alarms, in the Keystore, for the background
/// check that runs while the vault is locked.
class SnoozeAlarms {
  const SnoozeAlarms(this.store);
  final PreferencesStore store;

  static const key = 'mail_snooze_wake';

  Future<List<SnoozeAlarm>> all() async {
    final raw = await store.read(key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final j in list)
          if (SnoozeAlarm.fromJson(j) case final a?) a,
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> _save(List<SnoozeAlarm> alarms) =>
      store.write(key, jsonEncode([for (final a in alarms) a.toJson()]));

  Future<void> add(SnoozeAlarm alarm) async {
    final now = await all();
    await _save([
      for (final a in now)
        if (!_same(a, alarm)) a,
      alarm,
    ]);
  }

  /// Forgets the alarms of [messageIdHeaders] in [accountId].
  Future<void> remove(
    String accountId,
    Iterable<String> messageIdHeaders,
  ) async {
    final gone = messageIdHeaders.toSet();
    if (gone.isEmpty) return;
    final now = await all();
    final kept = [
      for (final a in now)
        if (a.accountId != accountId || !gone.contains(a.messageIdHeader)) a,
    ];
    if (kept.length != now.length) await _save(kept);
  }

  static bool _same(SnoozeAlarm a, SnoozeAlarm b) =>
      a.accountId == b.accountId && a.messageIdHeader == b.messageIdHeader;
}

/// Brings [due] back: unread, into the folder each came from. Returns the
/// Message-ID headers that are no longer snoozed: those moved back, and
/// those no longer in the Snoozed folder (another phone woke them, or the
/// user moved them). Stops at the first server error, which it throws.
Future<Set<String>> wakeSnoozed(
  MailBackend backend,
  List<SnoozeAlarm> due,
) async {
  final done = <String>{};
  final byFolder = <String, List<SnoozeAlarm>>{};
  for (final a in due) {
    (byFolder[a.folderId] ??= []).add(a);
  }
  for (final MapEntry(key: folderId, value: alarms) in byFolder.entries) {
    final idOf = <String, String>{
      for (final MapEntry(key: id, value: header)
          in (await backend.messageIdHeaders(folderId)).entries)
        header: id,
    };
    for (final a in alarms) {
      final id = idOf[a.messageIdHeader];
      if (id != null) {
        await backend.setSeen(folderId, [id], false);
        await backend.move(folderId, [id], a.returnTo);
      }
      done.add(a.messageIdHeader);
    }
  }
  return done;
}

/// The Snoozed folder of an account: the one there, or a new one (inside
/// the inbox on servers that keep every folder there).
Future<MailFolder> snoozedFolder(
  MailBackend backend,
  List<MailFolder> folders,
) async {
  for (final f in folders) {
    if (f.name == snoozedFolderName && f.role == FolderRole.other) return f;
  }
  try {
    return await backend.createFolder(snoozedFolderName);
  } on MailException {
    final inbox = folderWithRole(folders, FolderRole.inbox);
    if (inbox == null) rethrow;
    return backend.createFolder(snoozedFolderName, parentId: inbox.id);
  }
}

/// The usual snooze times from [now]: later today (in three hours, when
/// that is still before 20:00), this evening at 18:00 (before 17:00), then
/// tomorrow morning and next week as for sending later.
({DateTime? laterToday, DateTime? thisEvening}) snoozeTodayChoices(
  DateTime now,
) {
  final later = DateTime(now.year, now.month, now.day, now.hour + 3);
  final evening = DateTime(now.year, now.month, now.day, 18);
  return (
    laterToday: later.day == now.day && later.hour < 20 ? later : null,
    thisEvening: now.hour < 17 ? evening : null,
  );
}
