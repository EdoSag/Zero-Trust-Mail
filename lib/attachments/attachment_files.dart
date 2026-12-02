import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// How opening a file in another app went.
enum OpenOutcome { opened, noApp, failed }

/// Hands an attachment to the phone: open it in another app, or save it
/// where the user picks. Tests put their own here.
abstract class AttachmentFiles {
  Future<OpenOutcome> open(String fileName, String mimeType, Uint8List bytes);

  /// False when the user cancelled the save dialog.
  Future<bool> save(String fileName, String mimeType, Uint8List bytes);

  /// Removes the copies made for opening.
  Future<void> clearOpened();
}

final attachmentFilesProvider = Provider<AttachmentFiles>(
  (ref) => DeviceAttachmentFiles(),
);

/// A file name that is safe on disk: no folders, no control characters,
/// at most [maxBytes] in UTF-8 (Android allows 255 per name), never empty.
/// A long name keeps its extension and is never cut inside a character.
String safeFileName(String name, {int maxBytes = 200}) {
  var clean = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
      .trim()
      .replaceAll(RegExp(r'^\.+'), '');
  if (clean.isEmpty) clean = 'attachment';
  if (utf8.encode(clean).length <= maxBytes) return clean;
  final dot = clean.lastIndexOf('.');
  final ext = dot > 0 && clean.length - dot <= 10 ? clean.substring(dot) : '';
  final budget = maxBytes - utf8.encode(ext).length;
  final kept = StringBuffer();
  var used = 0;
  for (final rune in clean.substring(0, clean.length - ext.length).runes) {
    final size = utf8.encode(String.fromCharCode(rune)).length;
    if (used + size > budget) break;
    used += size;
    kept.writeCharCode(rune);
  }
  return '$kept$ext';
}

class DeviceAttachmentFiles implements AttachmentFiles {
  /// Opened files live in the app's private cache, each in a folder of its
  /// own, and are removed when the app starts again.
  Future<Directory> _openedDir() async =>
      Directory('${(await getTemporaryDirectory()).path}/opened_attachments');

  @override
  Future<OpenOutcome> open(
    String fileName,
    String mimeType,
    Uint8List bytes,
  ) async {
    try {
      final dir = Directory(
        '${(await _openedDir()).path}/${const Uuid().v4()}',
      );
      await dir.create(recursive: true);
      final file = File('${dir.path}/${safeFileName(fileName)}');
      await file.writeAsBytes(bytes, flush: true);
      final result = await OpenFilex.open(file.path, type: mimeType);
      return switch (result.type) {
        ResultType.done => OpenOutcome.opened,
        ResultType.noAppToOpen => OpenOutcome.noApp,
        _ => OpenOutcome.failed,
      };
    } catch (_) {
      return OpenOutcome.failed;
    }
  }

  @override
  Future<bool> save(String fileName, String mimeType, Uint8List bytes) async {
    final uri = await FilePicker.saveFile(
      fileName: safeFileName(fileName),
      bytes: bytes,
      mimeType: mimeType,
    );
    return uri != null;
  }

  @override
  Future<void> clearOpened() async {
    try {
      final dir = await _openedDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      // Best effort: the system clears the cache too.
    }
  }
}
