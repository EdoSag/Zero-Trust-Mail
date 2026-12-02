import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'importer.dart';

/// Lets the user pick mbox or `.eml` files; empty when they cancel.
typedef ImportFilePicker = Future<List<ImportFile>> Function();

/// The system file picker. Tests put their own files here.
final importFilePickerProvider = Provider<ImportFilePicker>((ref) => _pick);

Future<List<ImportFile>> _pick() async {
  final picked = await FilePicker.pickFiles();
  return [
    for (final p in picked)
      ImportFile(
        name: p.name,
        size: p.lengthSync() ?? await p.length() ?? 0,
        // Read in pieces: a Takeout file can be many gigabytes.
        open: p.readAsByteStream,
      ),
  ];
}
