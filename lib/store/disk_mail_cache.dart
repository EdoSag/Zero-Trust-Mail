import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../protocol/mail_backend.dart';
import 'mail_cache.dart';
import 'mail_codec.dart';

/// The cache file can't be opened with this key (damaged, or written under
/// another key). It is only a copy of the server, so it is replaced.
class MailCacheUnreadable implements Exception {
  const MailCacheUnreadable();
}

/// The phone's copy of mail in one SQLite file, encrypted as a whole
/// (SQLite3 Multiple Ciphers, ChaCha20-Poly1305) under a key derived from
/// the Mail app key. Folders, lists, flags and opened messages survive a
/// restart and are readable offline, and nothing is readable while the
/// vault is locked.
class DiskMailCache implements MailCache {
  DiskMailCache._(this._db, this.maxBodies);

  final Database _db;
  bool _closed = false;

  static const _schemaVersion = 1;

  /// A body bigger than this is not kept: it is fetched again when opened.
  static const maxBodyChars = 2 * 1024 * 1024;

  /// Opened messages kept per account; the ones kept longest go first.
  final int maxBodies;

  /// Opens (creating if needed) the cache at [path], or an in-memory one
  /// when [path] is null. Throws [MailCacheUnreadable] when the file exists
  /// but [appKey] doesn't open it.
  static Future<DiskMailCache> open({
    required Uint8List appKey,
    String? path,
    int maxBodies = 3000,
  }) async {
    final copy = Uint8List.fromList(appKey);
    final key = await Kdf.hkdf(copy, 'zt/mail/cache/v1');
    copy.fillRange(0, copy.length, 0);
    final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    key.fillRange(0, key.length, 0);

    final db = path == null ? sqlite3.openInMemory() : sqlite3.open(path);
    try {
      if (db.select('pragma cipher').isEmpty) {
        throw StateError('The mail cache needs the encrypted SQLite build');
      }
      if (path != null) {
        db.execute("pragma hexkey = '$hex'");
        try {
          db.select('select count(*) from sqlite_master');
        } on SqliteException {
          throw const MailCacheUnreadable();
        }
        db.execute('pragma journal_mode = wal');
      }
      _migrate(db);
      return DiskMailCache._(db, maxBodies);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// Where the cache of the Zero-Trust account [userId] lives.
  static Future<String> pathFor(String userId) async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return '${dir.path}/zt_mail_cache_$userId.db';
  }

  /// Deletes the cache file at [path] and its journal files.
  static Future<void> deleteFiles(String path) async {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (await f.exists()) await f.delete();
    }
  }

  static void _migrate(Database db) {
    final version = db.userVersion;
    if (version > _schemaVersion) {
      // Written by a newer app: only a cache, so start again.
      db.execute('''
        drop table if exists folders; drop table if exists messages;
        drop table if exists states; drop table if exists bodies;
      ''');
    }
    if (version < 1 || version > _schemaVersion) {
      db.execute('''
        create table folders (
          account text primary key,
          json text not null
        ) strict;
        create table messages (
          account text not null,
          folder text not null,
          id text not null,
          date integer not null,
          json text not null,
          primary key (account, folder, id)
        ) strict;
        create index messages_by_date on messages (account, folder, date desc);
        create table states (
          account text not null,
          folder text not null,
          state text not null,
          primary key (account, folder)
        ) strict;
        create table bodies (
          account text not null,
          folder text not null,
          id text not null,
          stored integer not null,
          json text not null,
          primary key (account, folder, id)
        ) strict;
        create index bodies_by_age on bodies (account, stored);
      ''');
    }
    db.userVersion = _schemaVersion;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _db.close();
  }

  T _write<T>(T Function() run) {
    _db.execute('begin immediate');
    try {
      final result = run();
      _db.execute('commit');
      return result;
    } catch (_) {
      _db.execute('rollback');
      rethrow;
    }
  }

  @override
  Future<List<MailFolder>> folders(String accountId) async {
    final rows = _db.select('select json from folders where account = ?', [
      accountId,
    ]);
    if (rows.isEmpty) return const [];
    return List.unmodifiable([
      for (final f in jsonDecode(rows.first['json'] as String) as List)
        folderFromJson(f),
    ]);
  }

  @override
  Future<void> putFolders(String accountId, List<MailFolder> folders) async {
    _db.execute(
      'insert or replace into folders (account, json) values (?, ?)',
      [
        accountId,
        jsonEncode([for (final f in folders) folderToJson(f)]),
      ],
    );
  }

  @override
  Future<List<MessageSummary>> messages(
    String accountId,
    String folderId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = _db.select(
      'select json from messages where account = ? and folder = ? '
      'order by date desc, id desc limit ? offset ?',
      [accountId, folderId, limit, offset],
    );
    return [
      for (final r in rows) summaryFromJson(jsonDecode(r['json'] as String)),
    ];
  }

  @override
  Future<String?> folderState(String accountId, String folderId) async {
    final rows = _db.select(
      'select state from states where account = ? and folder = ?',
      [accountId, folderId],
    );
    return rows.isEmpty ? null : rows.first['state'] as String;
  }

  @override
  Future<void> applyChanges(
    String accountId,
    String folderId,
    FolderChanges changes,
  ) async {
    _write(() {
      if (changes.resync) {
        for (final table in const ['messages', 'bodies']) {
          _db.execute('delete from $table where account = ? and folder = ?', [
            accountId,
            folderId,
          ]);
        }
      }
      if (changes.removedIds.isNotEmpty) {
        final del = _db.prepare(
          'delete from messages where account = ? and folder = ? and id = ?',
        );
        final delBody = _db.prepare(
          'delete from bodies where account = ? and folder = ? and id = ?',
        );
        try {
          for (final id in changes.removedIds) {
            del.execute([accountId, folderId, id]);
            delBody.execute([accountId, folderId, id]);
          }
        } finally {
          del.close();
          delBody.close();
        }
      }
      if (changes.upserted.isNotEmpty) {
        final put = _db.prepare(
          'insert or replace into messages (account, folder, id, date, json) '
          'values (?, ?, ?, ?, ?)',
        );
        try {
          for (final m in changes.upserted) {
            put.execute([
              accountId,
              folderId,
              m.id,
              m.date.millisecondsSinceEpoch,
              jsonEncode(summaryToJson(m)),
            ]);
          }
        } finally {
          put.close();
        }
      }
      _db.execute(
        'insert or replace into states (account, folder, state) values (?, ?, ?)',
        [accountId, folderId, changes.state],
      );
    });
  }

  @override
  Future<MessageBody?> body(
    String accountId,
    String folderId,
    String id,
  ) async {
    final rows = _db.select(
      'select json from bodies where account = ? and folder = ? and id = ?',
      [accountId, folderId, id],
    );
    return rows.isEmpty
        ? null
        : bodyFromJson(jsonDecode(rows.first['json'] as String));
  }

  int _stamp = 0;

  @override
  Future<void> putBody(
    String accountId,
    String folderId,
    String id,
    MessageBody body,
  ) async {
    final json = jsonEncode(bodyToJson(body));
    if (json.length > maxBodyChars) return;
    // Strictly increasing, so the order of storing is kept within a
    // millisecond too.
    final now = DateTime.now().microsecondsSinceEpoch;
    _stamp = now > _stamp ? now : _stamp + 1;
    _write(() {
      _db.execute(
        'insert or replace into bodies (account, folder, id, stored, json) '
        'values (?, ?, ?, ?, ?)',
        [accountId, folderId, id, _stamp, json],
      );
      _db.execute(
        'delete from bodies where account = ?1 and stored <= ('
        'select stored from bodies where account = ?1 '
        'order by stored desc limit 1 offset ?2)',
        [accountId, maxBodies],
      );
    });
  }

  @override
  Future<List<MessageSummary>> search(
    String accountId,
    String query, {
    int limit = 100,
  }) async {
    final words = searchWords(query);
    if (words.isEmpty) return const [];
    // A plain ASCII word narrows the rows in SQLite (LIKE ignores case only
    // for ASCII, and JSON escapes quotes); the full check is in Dart, on
    // the fields only, not the JSON keys.
    String? narrow;
    for (final w in words) {
      if (RegExp(r'^[ -~]+$').hasMatch(w) &&
          !w.contains('"') &&
          !w.contains(r'\') &&
          (narrow == null || w.length > narrow.length)) {
        narrow = w;
      }
    }
    final found = <MessageSummary>[];
    final rows = narrow == null
        ? _db.select(
            'select json from messages where account = ? '
            'order by date desc, id desc',
            [accountId],
          )
        : _db.select(
            "select json from messages where account = ? and json like ? escape '!' "
            'order by date desc, id desc',
            [
              accountId,
              '%${narrow.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%',
            ],
          );
    for (final r in rows) {
      final m = summaryFromJson(jsonDecode(r['json'] as String));
      if (summaryMatches(m, query)) found.add(m);
      if (found.length >= limit) break;
    }
    return found;
  }

  @override
  Future<List<MessageSummary>> withMessageIds(
    String accountId,
    String folderId,
    Set<String> messageIdHeaders,
  ) async {
    final found = <MessageSummary>[];
    for (final header in messageIdHeaders) {
      // The JSON text of the header, as the codec writes it.
      final needle = jsonEncode(header);
      final rows = _db.select(
        'select json from messages where account = ? and folder = ? '
        'and instr(json, ?) > 0',
        [accountId, folderId, needle],
      );
      for (final r in rows) {
        final m = summaryFromJson(jsonDecode(r['json'] as String));
        if (m.messageIdHeader == header) found.add(m);
      }
    }
    return found;
  }

  @override
  Future<void> clearAccount(String accountId) async {
    _write(() {
      for (final table in const ['folders', 'messages', 'states', 'bodies']) {
        _db.execute('delete from $table where account = ?', [accountId]);
      }
    });
  }
}

/// Opens the disk cache of the Zero-Trust account [userId]. A file the key
/// can't open is replaced by an empty one: it only held copies of mail that
/// is still on the server. [appKey] is zeroed once used.
Future<MailCache> openDiskMailCache(Uint8List appKey, String userId) async {
  try {
    final path = await DiskMailCache.pathFor(userId);
    try {
      return await DiskMailCache.open(appKey: appKey, path: path);
    } on MailCacheUnreadable {
      await DiskMailCache.deleteFiles(path);
      return await DiskMailCache.open(appKey: appKey, path: path);
    }
  } finally {
    appKey.fillRange(0, appKey.length, 0);
  }
}

/// A cache that is still opening: every call waits for it. If it can't be
/// opened at all, mail is kept in memory instead, as before.
class OpeningMailCache implements MailCache {
  OpeningMailCache(Future<MailCache> opening)
    : _ready = opening.then<MailCache>(
        (c) => c,
        onError: (Object _) => MemoryMailCache(),
      );

  final Future<MailCache> _ready;
  bool _closed = false;

  /// Closes the file once it is open; later calls use memory.
  Future<void> close() async {
    _closed = true;
    final cache = await _ready;
    if (cache is DiskMailCache) cache.close();
  }

  final _afterClose = MemoryMailCache();

  Future<MailCache> get _cache async {
    final cache = await _ready;
    return _closed ? _afterClose : cache;
  }

  @override
  Future<List<MailFolder>> folders(String accountId) async =>
      (await _cache).folders(accountId);

  @override
  Future<void> putFolders(String accountId, List<MailFolder> folders) async =>
      (await _cache).putFolders(accountId, folders);

  @override
  Future<List<MessageSummary>> messages(
    String accountId,
    String folderId, {
    int limit = 50,
    int offset = 0,
  }) async => (await _cache).messages(
    accountId,
    folderId,
    limit: limit,
    offset: offset,
  );

  @override
  Future<String?> folderState(String accountId, String folderId) async =>
      (await _cache).folderState(accountId, folderId);

  @override
  Future<void> applyChanges(
    String accountId,
    String folderId,
    FolderChanges changes,
  ) async => (await _cache).applyChanges(accountId, folderId, changes);

  @override
  Future<MessageBody?> body(
    String accountId,
    String folderId,
    String id,
  ) async => (await _cache).body(accountId, folderId, id);

  @override
  Future<void> putBody(
    String accountId,
    String folderId,
    String id,
    MessageBody body,
  ) async => (await _cache).putBody(accountId, folderId, id, body);

  @override
  Future<List<MessageSummary>> search(
    String accountId,
    String query, {
    int limit = 100,
  }) async => (await _cache).search(accountId, query, limit: limit);

  @override
  Future<List<MessageSummary>> withMessageIds(
    String accountId,
    String folderId,
    Set<String> messageIdHeaders,
  ) async =>
      (await _cache).withMessageIds(accountId, folderId, messageIdHeaders);

  @override
  Future<void> clearAccount(String accountId) async =>
      (await _cache).clearAccount(accountId);
}
