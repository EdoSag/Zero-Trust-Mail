import '../protect/sender_check.dart';
import '../protect/unsubscribe.dart';
import '../protocol/mail_backend.dart';

/// JSON for what the on-phone cache keeps. Short keys: a mailbox holds many
/// thousands of these. Unknown or missing fields fall back to defaults, so
/// a cache written by another version still reads.

Map<String, Object?> addressToJson(MailAddress a) => {
  'e': a.email,
  if (a.name.isNotEmpty) 'n': a.name,
};

MailAddress addressFromJson(Object? json) {
  final m = json as Map<String, Object?>;
  return MailAddress(m['e'] as String? ?? '', m['n'] as String? ?? '');
}

List<Object?> _addresses(List<MailAddress> list) => [
  for (final a in list) addressToJson(a),
];

List<MailAddress> _readAddresses(Object? json) => [
  for (final a in (json as List<Object?>?) ?? const []) addressFromJson(a),
];

FolderRole _role(Object? name) => FolderRole.values.firstWhere(
  (r) => r.name == name,
  orElse: () => FolderRole.other,
);

Map<String, Object?> folderToJson(MailFolder f) => {
  'id': f.id,
  'n': f.name,
  'r': f.role.name,
  if (f.parentId != null) 'p': f.parentId,
  'u': f.unread,
  't': f.total,
};

MailFolder folderFromJson(Object? json) {
  final m = json as Map<String, Object?>;
  return MailFolder(
    id: m['id'] as String,
    name: m['n'] as String? ?? '',
    role: _role(m['r']),
    parentId: m['p'] as String?,
    unread: m['u'] as int? ?? 0,
    total: m['t'] as int? ?? 0,
  );
}

Map<String, Object?> summaryToJson(MessageSummary s) => {
  'id': s.id,
  'f': s.folderId,
  'fr': addressToJson(s.from),
  if (s.to.isNotEmpty) 'to': _addresses(s.to),
  if (s.cc.isNotEmpty) 'cc': _addresses(s.cc),
  if (s.replyTo.isNotEmpty) 'rt': _addresses(s.replyTo),
  if (s.bcc.isNotEmpty) 'bcc': _addresses(s.bcc),
  's': s.subject,
  'd': s.date.toUtc().millisecondsSinceEpoch,
  if (s.preview.isNotEmpty) 'pv': s.preview,
  if (s.threadId != null) 'th': s.threadId,
  if (s.messageIdHeader != null) 'mid': s.messageIdHeader,
  if (s.references.isNotEmpty) 'ref': s.references,
  if (s.seen) 'se': true,
  if (s.flagged) 'fl': true,
  if (s.answered) 'an': true,
  if (s.hasAttachments) 'at': true,
  if (s.size != 0) 'sz': s.size,
};

MessageSummary summaryFromJson(Object? json) {
  final m = json as Map<String, Object?>;
  return MessageSummary(
    id: m['id'] as String,
    folderId: m['f'] as String,
    from: addressFromJson(m['fr']),
    to: _readAddresses(m['to']),
    cc: _readAddresses(m['cc']),
    replyTo: _readAddresses(m['rt']),
    bcc: _readAddresses(m['bcc']),
    subject: m['s'] as String? ?? '',
    date: DateTime.fromMillisecondsSinceEpoch(m['d'] as int? ?? 0, isUtc: true),
    preview: m['pv'] as String? ?? '',
    threadId: m['th'] as String?,
    messageIdHeader: m['mid'] as String?,
    references: [
      for (final r in (m['ref'] as List<Object?>?) ?? const []) r as String,
    ],
    seen: m['se'] == true,
    flagged: m['fl'] == true,
    answered: m['an'] == true,
    hasAttachments: m['at'] == true,
    size: m['sz'] as int? ?? 0,
  );
}

Map<String, Object?> bodyToJson(MessageBody b) => {
  if (b.auth case final auth?) 'au': auth.toJson(),
  if (b.pgp != null) 'pg': b.pgp,
  if (b.autocrypt != null) 'ac': b.autocrypt,
  if (b.sender != null) 'fr': b.sender,
  if (b.unsubscribe case final u?) 'un': u.toJson(),
  if (b.invite != null) 'iv': b.invite,
  if (b.text != null) 'tx': b.text,
  if (b.html != null) 'h': b.html,
  if (b.attachments.isNotEmpty)
    'a': [
      for (final a in b.attachments)
        {
          'p': a.partId,
          'n': a.fileName,
          'm': a.mimeType,
          'sz': a.size,
          if (a.inline) 'i': true,
        },
    ],
};

MessageBody bodyFromJson(Object? json) {
  final m = json as Map<String, Object?>;
  return MessageBody(
    text: m['tx'] as String?,
    html: m['h'] as String?,
    auth: MailAuth.fromJson(m['au']),
    pgp: m['pg'] as String?,
    autocrypt: m['ac'] as String?,
    sender: m['fr'] as String?,
    unsubscribe: Unsubscribe.fromJson(m['un']),
    invite: m['iv'] as String?,
    attachments: [
      for (final a in (m['a'] as List<Object?>?) ?? const [])
        if (a case final Map<String, Object?> a)
          AttachmentInfo(
            partId: a['p'] as String,
            fileName: a['n'] as String? ?? '',
            mimeType: a['m'] as String? ?? 'application/octet-stream',
            size: a['sz'] as int? ?? 0,
            inline: a['i'] == true,
          ),
    ],
  );
}
