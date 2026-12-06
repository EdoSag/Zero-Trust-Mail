import '../protocol/mail_backend.dart';

/// How a new message relates to the one it starts from.
enum ComposeMode { newMessage, reply, replyAll, forward }

/// An attachment of the original message that a forward carries along. Its
/// bytes are fetched from the server only when the forward is sent.
class ForwardedAttachment {
  const ForwardedAttachment({
    required this.accountId,
    required this.folderId,
    required this.messageId,
    required this.info,
  });

  final String accountId;
  final String folderId;
  final String messageId;
  final AttachmentInfo info;
}

/// What the compose screen starts with.
class Draft {
  const Draft({
    this.to = const [],
    this.cc = const [],
    this.bcc = const [],
    this.subject = '',
    this.text = '',
    this.inReplyTo,
    this.references = const [],
    this.forwarded = const [],
    this.files = const [],
    this.draftId,
    this.inDrafts = true,
  });

  final List<MailAddress> to;
  final List<MailAddress> cc;
  final List<MailAddress> bcc;
  final String subject;
  final String text;
  final String? inReplyTo;
  final List<String> references;
  final List<ForwardedAttachment> forwarded;

  /// Files already in hand (a message taken back from the outbox).
  final List<OutgoingAttachment> files;

  /// The Message-ID of the saved draft this was opened from; null for a
  /// message that was never saved.
  final String? draftId;

  /// Whether a copy under [draftId] is in the Drafts folder. False for a
  /// message taken back from the outbox: it keeps its Message-ID, but its
  /// draft was deleted when it was queued.
  final bool inDrafts;
}

/// A message taken back from the outbox, to write on.
Draft draftOfQueued(OutgoingMessage m) => Draft(
  to: m.to,
  cc: m.cc,
  bcc: m.bcc,
  subject: m.subject,
  text: m.text,
  inReplyTo: m.inReplyTo,
  references: m.references,
  files: m.attachments,
  draftId: m.messageIdHeader,
  inDrafts: false,
);

/// A saved draft (from the Drafts folder) opened again to keep writing.
Draft draftOfSaved({
  required String accountId,
  required MessageSummary message,
  required String bodyText,
  List<AttachmentInfo> attachments = const [],
}) => Draft(
  to: message.to,
  cc: message.cc,
  bcc: message.bcc,
  subject: message.subject,
  text: bodyText,
  inReplyTo: message.references.lastOrNull,
  references: message.references,
  draftId: message.messageIdHeader,
  forwarded: [
    for (final a in attachments)
      if (!a.inline)
        ForwardedAttachment(
          accountId: accountId,
          folderId: message.folderId,
          messageId: message.id,
          info: a,
        ),
  ],
);

final _email = RegExp(
  r'^[^\s@<>(),;:"\[\]]+@[^\s@<>(),;:"\[\]]+\.[^\s@<>(),;:"\[\]]+$',
);

bool isEmailAddress(String s) => _email.hasMatch(s);

/// Splits what was typed into a recipient field on commas, semicolons and
/// new lines, except inside quotes or angle brackets. Each part is
/// `name <email>`, `"name" <email>` or a bare address.
({List<MailAddress> valid, List<String> invalid}) parseAddresses(String input) {
  final parts = <String>[];
  final current = StringBuffer();
  var quoted = false;
  var angle = false;
  var escaped = false;
  for (final ch in input.split('')) {
    // Inside quotes, a backslash makes the next character plain text.
    if (escaped) {
      escaped = false;
      current.write(ch);
      continue;
    }
    if (ch == r'\' && quoted) {
      escaped = true;
      current.write(ch);
      continue;
    }
    if (ch == '"' && !angle) quoted = !quoted;
    if (ch == '<' && !quoted) angle = true;
    if (ch == '>' && !quoted) angle = false;
    if (!quoted && !angle && (ch == ',' || ch == ';' || ch == '\n')) {
      parts.add(current.toString());
      current.clear();
    } else {
      current.write(ch);
    }
  }
  parts.add(current.toString());

  final valid = <MailAddress>[];
  final invalid = <String>[];
  final seen = <String>{};
  for (final raw in parts) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final open = part.lastIndexOf('<');
    final close = part.lastIndexOf('>');
    String email;
    var name = '';
    if (open >= 0 && close > open && close != part.length - 1) {
      // Text after the closing bracket, like a second address typed
      // without a comma: never send to just the first one.
      email = '';
    } else if (open >= 0 && close > open) {
      email = part.substring(open + 1, close).trim();
      name = part.substring(0, open).trim();
      if (name.length >= 2 && name.startsWith('"') && name.endsWith('"')) {
        name = name
            .substring(1, name.length - 1)
            .replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
      }
    } else {
      email = part;
    }
    if (!isEmailAddress(email)) {
      invalid.add(part);
    } else if (seen.add(email.toLowerCase())) {
      valid.add(MailAddress(email, name.trim()));
    }
  }
  return (valid: valid, invalid: invalid);
}

/// The text a recipient field shows for [addresses]; [parseAddresses]
/// reads it back to the same list.
String formatAddresses(List<MailAddress> addresses) => addresses
    .map((a) {
      if (a.name.isEmpty) return a.email;
      final plain = RegExp(r'^[\p{L}\p{N} .\x27-]+$', unicode: true);
      final name = plain.hasMatch(a.name)
          ? a.name
          : '"${a.name.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
      return '$name <${a.email}>';
    })
    .join(', ');

final _replyPrefix = RegExp(
  r'^\s*(re|aw|sv|תגובה|השב)\s*:',
  caseSensitive: false,
);
final _forwardPrefix = RegExp(
  r'^\s*(fwd?|fw|wg|tr|העבר|הועבר)\s*:',
  caseSensitive: false,
);

String replySubject(String subject) =>
    _replyPrefix.hasMatch(subject) ? subject.trim() : 'Re: ${subject.trim()}';

String forwardSubject(String subject) => _forwardPrefix.hasMatch(subject)
    ? subject.trim()
    : 'Fwd: ${subject.trim()}';

/// [text] with every line marked as quoted.
String quote(String text) => text
    .trimRight()
    .split(RegExp(r'\r?\n'))
    .map((line) => line.isEmpty || line.startsWith('>') ? '>$line' : '> $line')
    .join('\n');

/// The draft that answers or passes on [message].
///
/// [ownEmails] are the user's addresses, never answered to. [quoteHeader]
/// is the line above the quote ("On …, … wrote:"), [forwardHeader] the
/// block above a forwarded message, both already in the app's language.
Draft draftFrom({
  required ComposeMode mode,
  required MessageSummary message,
  required String accountId,
  required Set<String> ownEmails,
  required String bodyText,
  required String quoteHeader,
  required String forwardHeader,
  List<AttachmentInfo> attachments = const [],
}) {
  final own = {for (final e in ownEmails) e.toLowerCase()};
  bool mine(MailAddress a) => own.contains(a.email.toLowerCase());
  final threading = (
    inReplyTo: message.messageIdHeader,
    references: [
      ...message.references,
      if (message.messageIdHeader case final id?)
        if (!message.references.contains(id)) id,
    ],
  );
  final body = bodyText.trim();

  switch (mode) {
    case ComposeMode.newMessage:
      return const Draft();
    case ComposeMode.forward:
      return Draft(
        subject: forwardSubject(message.subject),
        text: '\n\n$forwardHeader\n\n$body\n',
        forwarded: [
          for (final a in attachments)
            if (!a.inline)
              ForwardedAttachment(
                accountId: accountId,
                folderId: message.folderId,
                messageId: message.id,
                info: a,
              ),
        ],
      );
    case ComposeMode.reply:
    case ComposeMode.replyAll:
      // Answering your own message (from Sent) goes to its recipients.
      final fromMe = mine(message.from);
      final primary = fromMe
          ? message.to
          : message.replyTo.isNotEmpty
          ? message.replyTo
          : [message.from];
      final seen = <String>{};
      List<MailAddress> keep(Iterable<MailAddress> list) => [
        for (final a in list)
          if (a.email.isNotEmpty && !mine(a) && seen.add(a.email.toLowerCase()))
            a,
      ];
      final to = keep(primary);
      final cc = mode == ComposeMode.replyAll
          ? keep([if (!fromMe) ...message.to, ...message.cc])
          : const <MailAddress>[];
      return Draft(
        to: to,
        cc: cc,
        subject: replySubject(message.subject),
        text: body.isEmpty ? '' : '\n\n$quoteHeader\n${quote(body)}\n',
        inReplyTo: threading.inReplyTo,
        references: threading.references,
      );
  }
}
