import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'mbox.dart';

/// A file chosen for import. [open] can be called again to read it from
/// the start (a resumed import skips what was done).
class ImportFile {
  const ImportFile({
    required this.name,
    required this.size,
    required this.open,
  });

  final String name;
  final int size;
  final Stream<List<int>> Function() open;

  bool get isEml => name.toLowerCase().endsWith('.eml');
}

sealed class ImportSource {
  const ImportSource();
}

/// Whole folders of another account.
class AccountImport extends ImportSource {
  const AccountImport(this.accountId, this.folders);
  final String accountId;
  final List<MailFolder> folders;
}

/// Exported mail: mbox files (Google Takeout and others) or `.eml` files.
class FileImport extends ImportSource {
  const FileImport(this.files, {required this.folderName});
  final List<ImportFile> files;

  /// The folder for mail that doesn't say where it belongs (anything but
  /// Takeout), in the app's language.
  final String folderName;
}

enum ImportPhase { preparing, copying, paused, done, failed }

@immutable
class ImportStatus {
  const ImportStatus({
    required this.phase,
    required this.targetAccountId,
    this.current = '',
    this.copied = 0,
    this.skipped = 0,
    this.failed = 0,
    this.done = 0,
    this.total = 0,
    this.failure,
    this.detail = '',
  });

  final ImportPhase phase;
  final String targetAccountId;

  /// The folder or file being copied.
  final String current;

  /// Messages added to the target account.
  final int copied;

  /// Already there (same Message-ID), or chats and oversized messages.
  final int skipped;

  /// Refused by the target server; the rest went on.
  final int failed;

  /// Work done out of [total]: messages for an account, bytes for files.
  final int done;
  final int total;
  final MailFailure? failure;
  final String detail;

  bool get running =>
      phase == ImportPhase.preparing || phase == ImportPhase.copying;

  double? get fraction => total <= 0 ? null : (done / total).clamp(0, 1);

  ImportStatus copyWith({
    ImportPhase? phase,
    String? current,
    int? copied,
    int? skipped,
    int? failed,
    int? done,
    int? total,
    MailFailure? failure,
    String? detail,
  }) => ImportStatus(
    phase: phase ?? this.phase,
    targetAccountId: targetAccountId,
    current: current ?? this.current,
    copied: copied ?? this.copied,
    skipped: skipped ?? this.skipped,
    failed: failed ?? this.failed,
    done: done ?? this.done,
    total: total ?? this.total,
    failure: failure ?? this.failure,
    detail: detail ?? this.detail,
  );
}

/// How many messages are fetched and copied together.
const importBatch = 20;

/// The running (or last) import. Runs while the app is open; stopping or
/// losing the connection keeps what was copied, and starting the same
/// import again carries on where it stopped.
final importProvider = NotifierProvider<ImportNotifier, ImportStatus?>(
  ImportNotifier.new,
);

class ImportNotifier extends Notifier<ImportStatus?> {
  bool _stop = false;
  final _open = <MailBackend>[];

  @override
  ImportStatus? build() {
    ref.onDispose(() {
      _stop = true;
      _closeAll();
    });
    return null;
  }

  PreferencesStore get _progress => ref.read(ztPreferencesStoreProvider);

  void _set(ImportStatus Function(ImportStatus s) f) {
    final s = state;
    if (s != null && ref.mounted) state = f(s);
  }

  /// Asks the running import to stop after the message it is on.
  void pause() => _stop = true;

  /// Forgets a finished or stopped import.
  void clear() {
    if (state?.running ?? false) return;
    state = null;
  }

  Future<void> start(ImportSource source, String targetAccountId) async {
    if (state?.running ?? false) return;
    _stop = false;
    state = ImportStatus(
      phase: ImportPhase.preparing,
      targetAccountId: targetAccountId,
    );
    try {
      final backends = ref.read(mailBackendsProvider);
      final target = await backends.separate(targetAccountId);
      _open.add(target);
      final places = _Places(target, await target.folders());
      switch (source) {
        case AccountImport():
          final from = await backends.separate(source.accountId);
          _open.add(from);
          await _fromAccount(source, from, places, targetAccountId);
        case FileImport():
          await _fromFiles(source, places, targetAccountId);
      }
      _set(
        (s) => s.copyWith(phase: _stop ? ImportPhase.paused : ImportPhase.done),
      );
    } on MailException catch (e) {
      _set(
        (s) => s.copyWith(
          phase: ImportPhase.failed,
          failure: e.failure,
          detail: e.detail,
        ),
      );
    } catch (e) {
      _set(
        (s) => s.copyWith(
          phase: ImportPhase.failed,
          failure: MailFailure.server,
          detail: '$e',
        ),
      );
    } finally {
      await _closeAll();
      // The target's folders and lists show the new mail.
      if (ref.mounted) {
        ref.invalidate(foldersProvider(targetAccountId));
        ref.invalidate(folderProvider);
      }
    }
  }

  Future<void> _closeAll() async {
    final all = [..._open];
    _open.clear();
    for (final b in all) {
      try {
        await b.close();
      } catch (_) {}
    }
  }

  Future<void> _fromAccount(
    AccountImport source,
    MailBackend from,
    _Places places,
    String targetAccountId,
  ) async {
    // Inbox first: it is what people look for. "All mail" last: in Gmail
    // it holds everything again, and only what no other folder had
    // (archived mail) is left to copy from it.
    int rank(MailFolder f) => switch (f.role) {
      FolderRole.inbox => 0,
      FolderRole.all => 2,
      _ => 1,
    };
    final folders = [...source.folders]
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    final work = <(MailFolder, FolderIds, int)>[];
    var total = 0;
    var done = 0;
    for (final folder in folders) {
      _set((s) => s.copyWith(current: folder.name));
      final ids = await from.allIds(folder.id);
      final key = _key(['acct', source.accountId, folder.id, targetAccountId]);
      final saved = await _readProgress(key);
      final last = saved != null && saved.$1 == ids.generation ? saved.$2 : 0;
      final already = ids.ids.where((id) => int.parse(id) <= last).length;
      work.add((folder, ids, last));
      total += ids.ids.length;
      done += already;
    }
    _set(
      (s) => s.copyWith(phase: ImportPhase.copying, total: total, done: done),
    );

    for (final (folder, ids, last) in work) {
      if (_stop) return;
      _set((s) => s.copyWith(current: folder.name));
      final todo = [
        for (final id in ids.ids)
          if (int.parse(id) > last) id,
      ];
      if (todo.isEmpty) continue;
      final target = await places.forFolder(folder);
      final known = folder.role == FolderRole.all
          ? await places.allMessageIds()
          : await places.messageIds(target);
      // Mail already there is skipped before it is downloaded.
      final sourceIds = await from.messageIdHeaders(folder.id);
      final copying = <String>[];
      var skippedNow = 0;
      for (final id in todo) {
        if (known.contains(sourceIds[id])) {
          skippedNow++;
        } else {
          copying.add(id);
        }
      }
      _set(
        (s) => s.copyWith(
          skipped: s.skipped + skippedNow,
          done: s.done + skippedNow,
        ),
      );
      final key = _key(['acct', source.accountId, folder.id, targetAccountId]);
      if (copying.isEmpty) {
        await _writeProgress(key, ids.generation, int.parse(todo.last));
        continue;
      }
      for (var i = 0; i < copying.length; i += importBatch) {
        if (_stop) return;
        final batch = copying.sublist(
          i,
          i + importBatch > copying.length ? copying.length : i + importBatch,
        );
        final messages = await from.raw(folder.id, batch);
        for (final m in messages) {
          await _copy(places.backend, target, m, known);
        }
        // Counted per batch, so a message the server no longer has (it was
        // deleted meanwhile) still moves the bar.
        _set((s) => s.copyWith(done: s.done + batch.length));
        await _writeProgress(key, ids.generation, int.parse(batch.last));
      }
      // Skipped mail after the last copied message counts as done too.
      await _writeProgress(key, ids.generation, int.parse(todo.last));
    }
  }

  Future<void> _fromFiles(
    FileImport source,
    _Places places,
    String targetAccountId,
  ) async {
    final total = source.files.fold(0, (sum, f) => sum + f.size);
    _set((s) => s.copyWith(phase: ImportPhase.copying, total: total));
    String? fallback;
    Future<String> fallbackFolder() async =>
        fallback ??= (await places.named(source.folderName)).id;

    for (final file in source.files) {
      if (_stop) return;
      _set((s) => s.copyWith(current: file.name));
      // Name, size and a fingerprint of the start: two different files
      // with the same name and size never share saved progress.
      final key = _key([
        'file',
        file.name,
        '${file.size}',
        await _fingerprint(file),
        targetAccountId,
      ]);
      final skipFirst = (await _readProgress(key))?.$2 ?? 0;
      var index = 0;
      var read = 0;
      // Counts what was read, for the progress bar.
      final counted = file.open().map((chunk) {
        read += chunk.length;
        return chunk;
      });
      final startDone = state?.done ?? 0;
      final messages = file.isEml ? _emlStream(counted) : mboxMessages(counted);
      await for (final bytes in messages) {
        index++;
        _set((s) => s.copyWith(done: startDone + read));
        if (index <= skipFirst) continue;
        if (_stop) {
          await _writeProgress(key, 0, index - 1);
          return;
        }
        if (bytes == null) {
          _set((s) => s.copyWith(skipped: s.skipped + 1));
        } else {
          final headers = headersOf(bytes);
          final place = headers.isTakeout ? placeOf(headers.labels) : null;
          if (headers.isTakeout && place == null) {
            _set((s) => s.copyWith(skipped: s.skipped + 1));
          } else {
            final folderId = place == null
                ? await fallbackFolder()
                : (await places.forPlace(place.role, place.name)).id;
            await _copy(
              places.backend,
              folderId,
              rawFromFile(bytes, headers),
              await places.messageIds(folderId),
            );
          }
        }
        if (index % importBatch == 0) await _writeProgress(key, 0, index);
      }
      await _writeProgress(key, 0, index);
      _set((s) => s.copyWith(done: startDone + file.size));
    }
  }

  Stream<Uint8List?> _emlStream(Stream<List<int>> input) async* {
    final all = BytesBuilder(copy: false);
    await for (final chunk in input) {
      if (all.length + chunk.length > maxImportedMessageBytes) {
        // Too big for any mail server: stop reading, keep nothing.
        yield null;
        return;
      }
      all.add(chunk);
    }
    yield emlMessage(all.takeBytes());
  }

  /// FNV-1a over the first 64 KB of [file].
  static Future<String> _fingerprint(ImportFile file) async {
    const limit = 64 * 1024;
    var hash = 0xcbf29ce484222325;
    var seen = 0;
    await for (final chunk in file.open()) {
      for (final b in chunk) {
        if (seen++ >= limit) break;
        hash = ((hash ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
      }
      if (seen >= limit) break;
    }
    return hash.toRadixString(16);
  }

  /// Copies [m] unless [known] already has its Message-ID. A message the
  /// server refuses is counted and skipped; losing the connection or the
  /// password stops the import.
  Future<void> _copy(
    MailBackend target,
    String folderId,
    RawMessage m,
    Set<String> known,
  ) async {
    final id = m.messageIdHeader;
    if (id != null && known.contains(id)) {
      _set((s) => s.copyWith(skipped: s.skipped + 1));
      return;
    }
    try {
      await target.appendRaw(folderId, m);
      if (id != null) known.add(id);
      _set((s) => s.copyWith(copied: s.copied + 1));
    } on MailException catch (e) {
      if (e.failure != MailFailure.server) rethrow;
      _set((s) => s.copyWith(failed: s.failed + 1));
    }
  }

  static String _key(List<String> parts) =>
      'mail_import_${base64Url.encode(utf8.encode(parts.join('\u0000')))}';

  Future<(int, int)?> _readProgress(String key) async {
    final text = await _progress.read(key);
    final parts = text?.split(':');
    if (parts == null || parts.length != 2) return null;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    return a == null || b == null ? null : (a, b);
  }

  Future<void> _writeProgress(String key, int generation, int last) =>
      _progress.write(key, '$generation:$last');
}

/// The target account's folders: found by role or name, created when
/// missing, with the Message-IDs each one holds.
class _Places {
  _Places(this.backend, this.folders);
  final MailBackend backend;
  final List<MailFolder> folders;
  final _ids = <String, Set<String>>{};

  Future<Set<String>> messageIds(String folderId) async => _ids[folderId] ??=
      (await backend.messageIdHeaders(folderId)).values.toSet();

  /// Every Message-ID in the target account: what "All mail" checks.
  /// One shared set, so a message copied anywhere counts for all.
  Future<Set<String>> allMessageIds() async {
    if (_all case final all?) return all;
    final all = <String>{};
    for (final f in [...folders]) {
      all.addAll(await messageIds(f.id));
    }
    return _all = all;
  }

  Set<String>? _all;

  Future<MailFolder> named(String name) async {
    for (final f in folders) {
      if (f.id == name || f.name == name) return f;
    }
    final created = await backend.createFolder(name);
    folders.add(created);
    return created;
  }

  Future<MailFolder> forPlace(FolderRole role, String? name) async {
    if (role == FolderRole.other) return named(name!);
    for (final f in folders) {
      if (f.role == role) return f;
    }
    return named(_roleNames[role]!);
  }

  /// Where [source] (another account's folder) lands: the folder with the
  /// same role, or one with the same name.
  Future<String> forFolder(MailFolder source) async {
    // "All mail" holds everything else again; it lands in Archive.
    final role = source.role == FolderRole.all
        ? FolderRole.archive
        : source.role;
    return (await forPlace(role, source.name)).id;
  }

  static const _roleNames = {
    FolderRole.inbox: 'INBOX',
    FolderRole.drafts: 'Drafts',
    FolderRole.sent: 'Sent',
    FolderRole.archive: 'Archive',
    FolderRole.all: 'Archive',
    FolderRole.junk: 'Junk',
    FolderRole.trash: 'Trash',
  };
}
