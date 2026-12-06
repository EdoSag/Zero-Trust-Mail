import 'dart:typed_data';

import '../protocol/mail_backend.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// The `From ` line that starts each message in an mbox file.
String mboxFromLine(DateTime? date) {
  final d = (date ?? DateTime.utc(1970)).toUtc();
  return 'From MAILER-DAEMON ${_days[d.weekday - 1]} ${_months[d.month - 1]} '
      '${d.day.toString().padLeft(2)} ${_two(d.hour)}:${_two(d.minute)}:'
      '${_two(d.second)} ${d.year}\n';
}

/// [message] as one entry of an mbox file (the "mboxrd" kind that every
/// mail app and Google Takeout read): lines starting `From ` (after any
/// number of `>`) get one more `>`, so they can't be taken for the start
/// of the next message.
Uint8List mboxEntry(RawMessage message) {
  final src = message.bytes;
  final out = BytesBuilder(copy: false)
    ..add(mboxFromLine(message.date).codeUnits);
  var lineStart = 0;
  for (var i = 0; i <= src.length; i++) {
    if (i < src.length && src[i] != 0x0A) continue;
    // [lineStart, i) is a line (without its \n).
    var j = lineStart;
    while (j < i && src[j] == 0x3E) {
      j++; // '>'
    }
    if (i - j >= 5 &&
        src[j] == 0x46 && // F
        src[j + 1] == 0x72 && // r
        src[j + 2] == 0x6F && // o
        src[j + 3] == 0x6D && // m
        src[j + 4] == 0x20) {
      out.addByte(0x3E);
    }
    out.add(Uint8List.sublistView(src, lineStart, i));
    if (i < src.length) out.addByte(0x0A);
    lineStart = i + 1;
  }
  // A blank line between messages.
  if (src.isNotEmpty && src.last != 0x0A) out.addByte(0x0A);
  out.addByte(0x0A);
  return out.takeBytes();
}

/// Writes every message of [folderId] as mbox, in parts of at most about
/// [partBytes] (a phone can't hold a mailbox of gigabytes at once). Each
/// part goes to [save]; when it returns false the export stops. Returns
/// how many messages were written.
Future<int> exportFolder(
  MailBackend backend,
  String folderId, {
  required Future<bool> Function(Uint8List part, int index) save,
  void Function(int done, int total)? onProgress,
  int partBytes = 100 * 1024 * 1024,
  int batch = 25,
}) async {
  final ids = (await backend.allIds(folderId)).ids;
  var done = 0, part = 1;
  var buffer = BytesBuilder(copy: false);
  onProgress?.call(0, ids.length);
  for (var i = 0; i < ids.length; i += batch) {
    final slice = ids.sublist(
      i,
      i + batch > ids.length ? ids.length : i + batch,
    );
    final raws = await backend.raw(folderId, slice);
    for (final r in raws) {
      buffer.add(mboxEntry(r));
      done++;
      // Let the screen draw between messages.
      await Future<void>.delayed(Duration.zero);
    }
    onProgress?.call(done, ids.length);
    if (buffer.length >= partBytes) {
      if (!await save(buffer.takeBytes(), part++)) return done;
      buffer = BytesBuilder(copy: false);
    }
  }
  if (buffer.length > 0 || done == 0) {
    await save(buffer.takeBytes(), part);
  }
  return done;
}
