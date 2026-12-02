import 'package:enough_mail/enough_mail.dart' as em;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../protocol/mail_backend.dart';

/// Lets the user pick files to attach; empty when they cancel. Files over
/// [maxBytes] are left out and named in `tooBig`.
typedef AttachmentPicker =
    Future<({List<OutgoingAttachment> files, List<String> tooBig})> Function(
      int maxBytes,
    );

/// The system file picker. Tests put their own files here.
final attachmentPickerProvider = Provider<AttachmentPicker>(
  (ref) => _pickFiles,
);

Future<({List<OutgoingAttachment> files, List<String> tooBig})> _pickFiles(
  int maxBytes,
) async {
  final picked = await FilePicker.pickFiles();
  final files = <OutgoingAttachment>[];
  final tooBig = <String>[];
  for (final p in picked) {
    final size = p.lengthSync() ?? await p.length() ?? 0;
    if (size > maxBytes) {
      tooBig.add(p.name);
      continue;
    }
    files.add(
      OutgoingAttachment(
        fileName: p.name,
        mimeType: mimeTypeOf(p.name),
        bytes: await p.readAsBytes(),
      ),
    );
  }
  return (files: files, tooBig: tooBig);
}

/// The media type a file name suggests, or a generic one.
String mimeTypeOf(String fileName) {
  try {
    return em.MediaType.guessFromFileName(fileName).text;
  } catch (_) {
    return 'application/octet-stream';
  }
}
