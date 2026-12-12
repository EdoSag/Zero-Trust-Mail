import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/mail_account.dart';
import '../protocol/mail_backend.dart';

/// One message waiting to go: in the few seconds Undo is offered, until
/// the time the user chose (send later), or after a failed try while
/// there is no connection.
///
/// It carries a copy of the account's server settings and the whole
/// message, files included, so Android can send it from the background
/// while the app is closed and the vault locked.
class OutboxEntry {
  const OutboxEntry({
    required this.id,
    required this.account,
    required this.message,
    required this.sendAt,
    required this.queuedAt,
    this.later = false,
    this.attempts = 0,
    this.failure,
    this.failureDetail = '',
    this.sendingSince,
    this.owner,
  });

  final String id;

  /// The Zero-Trust account that queued it: another one signed in on this
  /// phone never sees it. Null when nobody was signed in.
  final String? owner;
  final MailAccount account;
  final OutgoingMessage message;

  /// Not sent before this time.
  final DateTime sendAt;
  final DateTime queuedAt;

  /// The user chose when it goes (send later), rather than "now".
  final bool later;

  /// Tries that failed so far.
  final int attempts;

  /// Why the last try failed; null when none did.
  final MailFailure? failure;
  final String failureDetail;

  /// Set while a send is under way, so the app and the background job
  /// never both send it.
  final DateTime? sendingSince;

  /// Waits for the user: a wrong password or an untrusted certificate is
  /// not fixed by trying again, and a server that keeps refusing the
  /// message won't change its mind.
  bool get held =>
      failure == MailFailure.signIn ||
      failure == MailFailure.certificate ||
      (failure == MailFailure.server && attempts >= maxServerAttempts);

  /// A send that started this recently may still be under way.
  bool sendingAt(DateTime now) {
    final since = sendingSince;
    return since != null && now.difference(since) < sendingTimeout;
  }

  OutboxEntry copyWith({
    DateTime? sendAt,
    int? attempts,
    MailFailure? Function()? failure,
    String? failureDetail,
    DateTime? Function()? sendingSince,
    String? owner,
  }) => OutboxEntry(
    id: id,
    account: account,
    message: message,
    sendAt: sendAt ?? this.sendAt,
    queuedAt: queuedAt,
    later: later,
    attempts: attempts ?? this.attempts,
    failure: failure == null ? this.failure : failure(),
    failureDetail: failureDetail ?? this.failureDetail,
    sendingSince: sendingSince == null ? this.sendingSince : sendingSince(),
    owner: owner ?? this.owner,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'accountId': account.id,
    'account': account.toJson(),
    'message': messageToJson(message),
    'sendAt': sendAt.toUtc().toIso8601String(),
    'queuedAt': queuedAt.toUtc().toIso8601String(),
    'later': later,
    'attempts': attempts,
    'failure': failure?.name,
    'failureDetail': failureDetail,
    'sendingSince': sendingSince?.toUtc().toIso8601String(),
    'owner': owner,
  };

  static OutboxEntry? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final accountId = json['accountId'];
    final rawAccount = json['account'];
    if (id is! String || accountId is! String) return null;
    if (rawAccount is! Map<String, Object?>) return null;
    final account = MailAccount.fromJson(accountId, rawAccount);
    final message = messageFromJson(json['message']);
    final sendAt = DateTime.tryParse('${json['sendAt']}');
    if (account == null || message == null || sendAt == null) return null;
    final failure = json['failure'];
    return OutboxEntry(
      id: id,
      account: account,
      message: message,
      sendAt: sendAt,
      queuedAt: DateTime.tryParse('${json['queuedAt']}') ?? sendAt,
      later: json['later'] == true,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      failure: MailFailure.values.where((f) => f.name == failure).firstOrNull,
      failureDetail: json['failureDetail'] as String? ?? '',
      sendingSince: json['sendingSince'] == null
          ? null
          : DateTime.tryParse('${json['sendingSince']}'),
      owner: json['owner'] as String?,
    );
  }
}

/// A server that refused a message this many times holds it for the user.
const maxServerAttempts = 5;

/// A send that started longer ago than this is taken as lost (the app was
/// killed in the middle) and tried again.
const sendingTimeout = Duration(minutes: 10);

/// How long after the [attempts]th failed try the next one is.
Duration retryDelay(int attempts) => switch (attempts) {
  <= 1 => const Duration(minutes: 1),
  2 => const Duration(minutes: 5),
  3 => const Duration(minutes: 15),
  _ => const Duration(hours: 1),
};

/// When something in [entries] should be sent next; null when nothing
/// waits for a time (empty, or only held ones).
DateTime? nextWake(Iterable<OutboxEntry> entries) {
  DateTime? next;
  for (final e in entries) {
    if (e.held) continue;
    final at = e.sendingSince != null
        ? e.sendingSince!.add(sendingTimeout)
        : e.sendAt;
    if (next == null || at.isBefore(next)) next = at;
  }
  return next;
}

Map<String, Object?> _address(MailAddress a) => {'e': a.email, 'n': a.name};

List<MailAddress> _addresses(Object? json) => [
  for (final a in (json as List<Object?>?) ?? const [])
    if (a is Map<String, Object?> && a['e'] is String)
      MailAddress(a['e']! as String, a['n'] as String? ?? ''),
];

Map<String, Object?> messageToJson(OutgoingMessage m) => {
  'from': _address(m.from),
  'to': [for (final a in m.to) _address(a)],
  'cc': [for (final a in m.cc) _address(a)],
  'bcc': [for (final a in m.bcc) _address(a)],
  'subject': m.subject,
  'text': m.text,
  'html': m.html,
  'inReplyTo': m.inReplyTo,
  'references': m.references,
  'messageId': m.messageIdHeader,
  if (m.pgp != null) 'pgp': m.pgp,
  if (m.autocrypt != null) 'autocrypt': m.autocrypt,
  'files': [
    for (final f in m.attachments)
      {'name': f.fileName, 'type': f.mimeType, 'data': base64Encode(f.bytes)},
  ],
};

OutgoingMessage? messageFromJson(Object? json) {
  if (json is! Map<String, Object?>) return null;
  final from = _addresses([json['from']]);
  if (from.isEmpty) return null;
  return OutgoingMessage(
    from: from.single,
    to: _addresses(json['to']),
    cc: _addresses(json['cc']),
    bcc: _addresses(json['bcc']),
    subject: json['subject'] as String? ?? '',
    text: json['text'] as String? ?? '',
    html: json['html'] as String?,
    inReplyTo: json['inReplyTo'] as String?,
    references: [
      for (final r in (json['references'] as List<Object?>?) ?? const []) '$r',
    ],
    messageIdHeader: json['messageId'] as String?,
    pgp: json['pgp'] as String?,
    autocrypt: json['autocrypt'] as String?,
    attachments: [
      for (final f in (json['files'] as List<Object?>?) ?? const [])
        if (f is Map<String, Object?>)
          OutgoingAttachment(
            fileName: f['name'] as String? ?? 'file',
            mimeType: f['type'] as String? ?? 'application/octet-stream',
            bytes: base64Decode(f['data'] as String? ?? ''),
          ),
    ],
  );
}

/// Where outbox entries are kept.
abstract interface class OutboxStore {
  /// Every entry, in no particular order.
  Future<List<OutboxEntry>> all();
  Future<OutboxEntry?> get(String id);
  Future<void> put(OutboxEntry entry);
  Future<void> remove(String id);

  /// Takes [id] for one sender only (the app and the background job may
  /// both run): false while another holds it. A hold older than
  /// [sendingTimeout] at [now] is taken over, as its holder
  /// stopped.
  Future<bool> claim(String id, DateTime now);

  /// Gives back what [claim] took.
  Future<void> unclaim(String id);
}

class MemoryOutboxStore implements OutboxStore {
  final entries = <String, OutboxEntry>{};

  @override
  Future<List<OutboxEntry>> all() async => entries.values.toList();

  @override
  Future<OutboxEntry?> get(String id) async => entries[id];

  @override
  Future<void> put(OutboxEntry entry) async => entries[entry.id] = entry;

  @override
  Future<void> remove(String id) async => entries.remove(id);

  final claims = <String, DateTime>{};

  @override
  Future<bool> claim(String id, DateTime now) async {
    final since = claims[id];
    if (since != null && now.difference(since) < sendingTimeout) {
      return false;
    }
    claims[id] = now;
    return true;
  }

  @override
  Future<void> unclaim(String id) async => claims.remove(id);
}

/// The part of [inner] that belongs to the Zero-Trust account [owner]:
/// what it puts is marked as its own, and it sees nothing of another's.
class OwnedOutboxStore implements OutboxStore {
  OwnedOutboxStore(this.inner, this.owner);

  final OutboxStore inner;
  final String owner;

  bool _mine(OutboxEntry e) => e.owner == null || e.owner == owner;

  @override
  Future<List<OutboxEntry>> all() async => [
    for (final e in await inner.all())
      if (_mine(e)) e,
  ];

  @override
  Future<OutboxEntry?> get(String id) async {
    final e = await inner.get(id);
    return e != null && _mine(e) ? e : null;
  }

  @override
  Future<void> put(OutboxEntry entry) =>
      inner.put(entry.owner == null ? entry.copyWith(owner: owner) : entry);

  @override
  Future<void> remove(String id) async {
    if (await get(id) != null) await inner.remove(id);
  }

  @override
  Future<bool> claim(String id, DateTime now) => inner.claim(id, now);

  @override
  Future<void> unclaim(String id) => inner.unclaim(id);
}

/// One file per entry, each sealed (AES-256-GCM) under a key of its own
/// kept in [keys], this phone's Keystore: readable by the background job
/// while the vault is locked, and by nothing off this phone.
class FileOutboxStore implements OutboxStore {
  FileOutboxStore({required this.directory, required this.keys});

  /// The usual place, with the key in the Keystore.
  factory FileOutboxStore.standard() => FileOutboxStore(
    directory: () async =>
        Directory('${(await getApplicationSupportDirectory()).path}/outbox'),
    keys: SecurePreferencesStore(),
  );

  final Future<Directory> Function() directory;
  final PreferencesStore keys;

  static const keyName = 'mail_outbox_key';
  static const _suffix = '.ztout';

  Uint8List? _key;

  Future<Uint8List> _theKey() async {
    if (_key case final k?) return k;
    final stored = await keys.read(keyName);
    if (stored != null) {
      try {
        final k = base64Decode(stored);
        if (k.length == 32) return _key = k;
      } on FormatException {
        // A new key below; files sealed under the old one can't be read.
      }
    }
    final k = Kdf.randomBytes(32);
    await keys.write(keyName, base64Encode(k));
    return _key = k;
  }

  static bool _validId(String id) =>
      RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(id);

  Future<File> _file(String id) async {
    if (!_validId(id)) throw ArgumentError.value(id, 'id');
    final dir = await directory();
    return File('${dir.path}/$id$_suffix');
  }

  Future<OutboxEntry?> _read(File f, String id, Uint8List key) async {
    try {
      final sealed = await f.readAsBytes();
      // Off the screen's thread: a message with big files takes a moment.
      final json = await Isolate.run(() => _open(sealed, key, id));
      final e = OutboxEntry.fromJson(json);
      return e?.id == id ? e : null;
    } on Object {
      // Unreadable (sealed under a key that is gone, or damaged): left
      // alone rather than lost; it never shows.
      return null;
    }
  }

  static Future<Object?> _open(
    Uint8List sealed,
    Uint8List key,
    String id,
  ) async =>
      jsonDecode(await SealedBox.openString(sealed, key, aad: utf8.encode(id)));

  static Future<Uint8List> _seal(
    Map<String, Object?> json,
    Uint8List key,
    String id,
  ) => SealedBox.sealString(jsonEncode(json), key, aad: utf8.encode(id));

  @override
  Future<List<OutboxEntry>> all() async {
    final dir = await directory();
    if (!await dir.exists()) return const [];
    final key = await _theKey();
    final out = <OutboxEntry>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith(_suffix)) continue;
      final name = f.uri.pathSegments.last;
      final id = name.substring(0, name.length - _suffix.length);
      if (await _read(f, id, key) case final e?) out.add(e);
    }
    return out;
  }

  @override
  Future<OutboxEntry?> get(String id) async {
    final f = await _file(id);
    if (!await f.exists()) return null;
    return _read(f, id, await _theKey());
  }

  @override
  Future<void> put(OutboxEntry entry) async {
    final key = await _theKey();
    final f = await _file(entry.id);
    await f.parent.create(recursive: true);
    final json = entry.toJson();
    final id = entry.id;
    final sealed = await Isolate.run(() => _seal(json, key, id));
    // Written next to it first, so a crash never leaves half a file.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(sealed, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> remove(String id) async {
    final f = await _file(id);
    if (await f.exists()) await f.delete();
  }

  Future<File> _claimFile(String id) async =>
      File('${(await _file(id)).path}.claim');

  @override
  Future<bool> claim(String id, DateTime now) async {
    final f = await _claimFile(id);
    await f.parent.create(recursive: true);
    for (var tries = 0; tries < 2; tries++) {
      try {
        // Made only if it is not there: the file system decides who won,
        // even across the app and the background job.
        await f.create(exclusive: true);
        await f.writeAsString('${now.millisecondsSinceEpoch}', flush: true);
        return true;
      } on FileSystemException {
        DateTime since;
        try {
          final ms = int.tryParse(await f.readAsString());
          since = ms != null
              ? DateTime.fromMillisecondsSinceEpoch(ms)
              : await f.lastModified();
        } on FileSystemException {
          continue; // Given back meanwhile: try again.
        }
        if (now.difference(since) < sendingTimeout) return false;
        // Left by a sender that stopped.
        try {
          await f.delete();
        } on FileSystemException {
          // Someone else cleared it first.
        }
      }
    }
    return false;
  }

  @override
  Future<void> unclaim(String id) async {
    final f = await _claimFile(id);
    try {
      await f.delete();
    } on FileSystemException {
      // Not there.
    }
  }
}

/// What one run did.
class OutboxRun {
  const OutboxRun({this.sent = const [], this.failed = const []});

  final List<OutboxEntry> sent;

  /// As they are stored now, with the failure and the next try's time.
  final List<OutboxEntry> failed;
}

/// Sends what in [store] is due (with [ids], those entries
/// whatever their time), one at a time. [clockNow] stands in for the
/// clock in tests. A failed one stays, with its next
/// try set by [retryDelay], or held for the user (see [OutboxEntry.held]).
/// [backendFor] connects to the entry's server; [release] is called on
/// every connection afterwards.
Future<OutboxRun> runOutbox({
  required OutboxStore store,
  required Future<MailBackend> Function(OutboxEntry entry) backendFor,
  Future<void> Function(MailBackend backend)? release,
  DateTime Function()? clockNow,
  Set<String>? ids,
}) async {
  final now = clockNow ?? clock.now;
  final sent = <OutboxEntry>[];
  final failed = <OutboxEntry>[];
  final due = [
    for (final e in await store.all())
      if (ids != null
          ? ids.contains(e.id)
          : !e.held && !e.sendAt.isAfter(now()))
        e,
  ]..sort((a, b) => a.sendAt.compareTo(b.sendAt));
  for (final candidate in due) {
    // The other side (app or background job) may be sending it.
    if (!await store.claim(candidate.id, now())) continue;
    // Read again: the user may have taken it back.
    final e = await store.get(candidate.id);
    if (e == null) {
      await store.unclaim(candidate.id);
      continue;
    }
    MailBackend? backend;
    try {
      await store.put(e.copyWith(sendingSince: () => now()));
      backend = await backendFor(e);
      await backend.send(e.message);
      await store.remove(e.id);
      sent.add(e);
    } on Object catch (error) {
      final failure = error is MailException
          ? error.failure
          : MailFailure.server;
      final attempts = e.attempts + 1;
      final after = e.copyWith(
        attempts: attempts,
        failure: () => failure,
        failureDetail: error is MailException ? error.detail : '',
        sendAt: now().add(retryDelay(attempts)),
        sendingSince: () => null,
      );
      // Taken back while it was trying: stays gone.
      if (await store.get(e.id) != null) {
        await store.put(after);
        failed.add(after);
      }
    } finally {
      await store.unclaim(e.id);
      if (backend != null && release != null) {
        try {
          await release(backend);
        } on Object {
          // Closing a broken connection may fail too.
        }
      }
    }
  }
  return OutboxRun(sent: sent, failed: failed);
}
