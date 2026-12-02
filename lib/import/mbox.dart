import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' as em;

import '../protocol/imap_backend.dart' show messageIdOf;
import '../protocol/mail_backend.dart';

/// Messages over this size are left out of a file import: no mail server
/// takes them.
const maxImportedMessageBytes = 50 * 1024 * 1024;

const _lf = 10;
const _cr = 13;

/// The `From ` line that starts a message in an mbox file.
/// The `From ` line that starts a message: sender, then a ctime date
/// (`From a@b Mon Nov 30 09:15:00 2026`). Body lines that start with
/// "From " are escaped by every mbox writer, and the date shape keeps an
/// unescaped "From here on…" from splitting a message.
final _fromLine = RegExp(
  r'^From \S+ +(Mon|Tue|Wed|Thu|Fri|Sat|Sun) +'
  r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) +\d',
);

/// Splits an mbox file into messages, one at a time, so a file of many
/// gigabytes (a Google Takeout export) never sits in memory whole.
///
/// Each message comes out with CRLF line ends, as IMAP wants, and with the
/// `>From ` escaping of mbox undone. Messages over
/// [maxImportedMessageBytes] come out as null, to be counted as skipped.
Stream<Uint8List?> mboxMessages(
  Stream<List<int>> input, {
  int maxBytes = maxImportedMessageBytes,
}) async* {
  var current = BytesBuilder(copy: false);
  var size = 0;
  var tooBig = false;
  var started = false;
  // Blank lines are held back: the last one before the next `From ` line
  // belongs to the file, not to the message.
  var pendingBlank = 0;
  final carry = BytesBuilder(copy: false);

  void addLine(Uint8List line) {
    if (tooBig) return;
    size += line.length + 2;
    if (size > maxBytes) {
      tooBig = true;
      current = BytesBuilder(copy: false);
      return;
    }
    current
      ..add(line)
      ..addByte(_cr)
      ..addByte(_lf);
  }

  Uint8List? finish() {
    if (!started) return null;
    // All but the last blank line belong to the message.
    for (; pendingBlank > 1; pendingBlank--) {
      addLine(Uint8List(0));
    }
    final bytes = tooBig ? null : current.takeBytes();
    current = BytesBuilder(copy: false);
    size = 0;
    tooBig = false;
    pendingBlank = 0;
    return bytes;
  }

  bool isFrom(Uint8List line) =>
      line.length > 5 &&
      line[0] == 0x46 && // F
      line[1] == 0x72 &&
      line[2] == 0x6f &&
      line[3] == 0x6d &&
      line[4] == 0x20 &&
      _fromLine.hasMatch(
        latin1.decode(line.sublist(0, line.length.clamp(0, 200))),
      );

  Iterable<Uint8List?> handle(Uint8List raw) sync* {
    // Line without its end.
    var line = raw;
    if (line.isNotEmpty && line.last == _cr) {
      line = Uint8List.sublistView(line, 0, line.length - 1);
    }
    if (isFrom(line)) {
      final done = finish();
      if (started) yield done;
      started = true;
      return;
    }
    if (!started) return; // Anything before the first message.
    if (line.isEmpty) {
      pendingBlank++;
      return;
    }
    for (; pendingBlank > 0; pendingBlank--) {
      addLine(Uint8List(0));
    }
    // mboxrd: ">From " and ">>From " lose one ">".
    var start = 0;
    while (start < line.length && line[start] == 0x3e) {
      start++;
    }
    if (start > 0 &&
        line.length >= start + 5 &&
        latin1.decode(line.sublist(start, start + 5)) == 'From ') {
      line = Uint8List.sublistView(line, 1);
    }
    addLine(line);
  }

  await for (final chunk in input) {
    final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    var from = 0;
    while (true) {
      final end = bytes.indexOf(_lf, from);
      if (end < 0) {
        carry.add(Uint8List.sublistView(bytes, from));
        break;
      }
      Uint8List line;
      if (carry.isNotEmpty) {
        carry.add(Uint8List.sublistView(bytes, from, end));
        line = carry.takeBytes();
      } else {
        line = Uint8List.sublistView(bytes, from, end);
      }
      for (final m in handle(line)) {
        yield m;
      }
      from = end + 1;
    }
  }
  if (carry.isNotEmpty) {
    for (final m in handle(carry.takeBytes())) {
      yield m;
    }
  }
  if (started) {
    // A blank line at the very end belongs to the file too.
    yield finish();
  }
}

/// One `.eml` file as a message with CRLF line ends.
Uint8List emlMessage(List<int> bytes) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b == _lf && (i == 0 || bytes[i - 1] != _cr)) out.addByte(_cr);
    out.addByte(b);
  }
  return out.takeBytes();
}

/// What the header of an exported message says about where it belongs.
class ImportedHeaders {
  const ImportedHeaders({
    required this.labels,
    required this.isTakeout,
    this.messageIdHeader,
    this.date,
    this.seen = true,
    this.flagged = false,
  });

  /// Gmail labels (`X-Gmail-Labels`), empty for other exports.
  final List<String> labels;

  /// The file came from Google Takeout (it has `X-Gmail-Labels`).
  final bool isTakeout;
  final String? messageIdHeader;
  final DateTime? date;
  final bool seen;
  final bool flagged;
}

/// Reads the header section of [message] only.
ImportedHeaders headersOf(Uint8List message) {
  var end = _indexOf(message, const [_cr, _lf, _cr, _lf]);
  if (end < 0) end = message.length;
  final text = latin1.decode(Uint8List.sublistView(message, 0, end));
  final fields = <String, String>{};
  String? name;
  for (final line in text.split('\r\n')) {
    if (line.startsWith(' ') || line.startsWith('\t')) {
      if (name != null) fields[name] = '${fields[name]} ${line.trim()}';
      continue;
    }
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    name = line.substring(0, colon).trim().toLowerCase();
    // The first one counts, like mail clients do.
    if (fields.containsKey(name)) {
      name = null;
      continue;
    }
    fields[name] = line.substring(colon + 1).trim();
  }

  String decoded(String value) {
    // Header text is UTF-8 in practice; encoded words are decoded after.
    final utf = utf8.decode(latin1.encode(value), allowMalformed: true);
    try {
      return em.MailCodec.decodeHeader(utf) ?? utf;
    } catch (_) {
      return utf;
    }
  }

  final rawLabels = fields['x-gmail-labels'];
  final labels = rawLabels == null
      ? <String>[]
      : _splitLabels(decoded(rawLabels));
  final status = fields['status'] ?? '';
  final xStatus = fields['x-status'] ?? '';
  DateTime? date;
  try {
    date = em.DateCodec.decodeDate(fields['date']);
  } catch (_) {}
  return ImportedHeaders(
    labels: labels,
    isTakeout: rawLabels != null,
    messageIdHeader: messageIdOf(fields['message-id']),
    date: date,
    seen: rawLabels != null
        ? !labels.contains('Unread')
        : status.isEmpty || status.contains('R'),
    flagged: rawLabels != null
        ? labels.contains('Starred')
        : xStatus.contains('F'),
  );
}

/// Splits `Inbox,"Work, clients",Opened` on commas outside quotes.
List<String> _splitLabels(String value) {
  final out = <String>[];
  final current = StringBuffer();
  var quoted = false;
  for (final ch in value.split('')) {
    if (ch == '"') {
      quoted = !quoted;
    } else if (ch == ',' && !quoted) {
      out.add(current.toString().trim());
      current.clear();
    } else {
      current.write(ch);
    }
  }
  out.add(current.toString().trim());
  return [
    for (final l in out)
      if (l.isNotEmpty) l,
  ];
}

int _indexOf(Uint8List data, List<int> pattern) {
  outer:
  for (var i = 0; i + pattern.length <= data.length; i++) {
    for (var j = 0; j < pattern.length; j++) {
      if (data[i + j] != pattern[j]) continue outer;
    }
    return i;
  }
  return -1;
}

/// Gmail's own labels that are states, not folders.
const _stateLabels = {
  'Opened',
  'Unread',
  'Important',
  'Starred',
  'Archived',
  'Muted',
};

/// Where a Takeout message goes: a folder role, or a folder name for a
/// label of the user's own. Null leaves the message out (chats).
({FolderRole role, String? name})? placeOf(List<String> labels) {
  if (labels.contains('Chat')) return null;
  for (final (label, role) in const [
    ('Spam', FolderRole.junk),
    ('Trash', FolderRole.trash),
    ('Drafts', FolderRole.drafts),
    ('Sent', FolderRole.sent),
    ('Inbox', FolderRole.inbox),
  ]) {
    if (labels.contains(label)) return (role: role, name: null);
  }
  for (final l in labels) {
    if (_stateLabels.contains(l) ||
        l.startsWith('Category ') ||
        l.startsWith('IMAP_')) {
      continue;
    }
    return (role: FolderRole.other, name: l);
  }
  return (role: FolderRole.archive, name: null);
}

/// [headers] and [bytes] together, ready to copy.
RawMessage rawFromFile(Uint8List bytes, ImportedHeaders headers) => RawMessage(
  id: '',
  bytes: bytes,
  date: headers.date,
  messageIdHeader: headers.messageIdHeader,
  seen: headers.seen,
  flagged: headers.flagged,
);
