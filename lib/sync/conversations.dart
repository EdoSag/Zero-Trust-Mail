import 'package:flutter/foundation.dart';

import '../protocol/mail_backend.dart';

String _norm(String id) => id.trim().toLowerCase();

/// Which conversation [m] belongs to. JMAP servers give it; for IMAP it is
/// the first Message-ID in References (the message that started it), or
/// the message's own Message-ID when it started one. Mail with neither
/// stands alone.
String conversationKey(MessageSummary m) {
  if (m.threadId case final t? when t.isNotEmpty) return 't:$t';
  if (m.references.isNotEmpty) return 'm:${_norm(m.references.first)}';
  if (m.messageIdHeader case final id? when id.isNotEmpty) {
    return 'm:${_norm(id)}';
  }
  return 'u:${m.folderId}\u0000${m.id}';
}

/// The messages of one conversation in one folder, newest first.
@immutable
class Conversation {
  const Conversation(this.key, this.messages);
  final String key;
  final List<MessageSummary> messages;

  MessageSummary get latest => messages.first;
  int get count => messages.length;
  bool get unread => messages.any((m) => !m.seen);
  bool get flagged => messages.any((m) => m.flagged);
  bool get hasAttachments => messages.any((m) => m.hasAttachments);

  /// The latest message, showing what the whole conversation has: bold
  /// while any is unread, the star when any has one, the clip when any
  /// carries a file.
  MessageSummary get row {
    final l = latest;
    return MessageSummary(
      id: l.id,
      folderId: l.folderId,
      from: l.from,
      to: l.to,
      cc: l.cc,
      replyTo: l.replyTo,
      bcc: l.bcc,
      subject: l.subject,
      date: l.date,
      preview: l.preview,
      threadId: l.threadId,
      messageIdHeader: l.messageIdHeader,
      references: l.references,
      seen: !unread,
      flagged: flagged,
      answered: l.answered,
      hasAttachments: hasAttachments,
      size: l.size,
    );
  }
}

/// [newestFirst] grouped by conversation, each placed where its newest
/// message is.
List<Conversation> groupConversations(List<MessageSummary> newestFirst) {
  final byKey = <String, List<MessageSummary>>{};
  for (final m in newestFirst) {
    byKey.putIfAbsent(conversationKey(m), () => []).add(m);
  }
  return [for (final e in byKey.entries) Conversation(e.key, e.value)];
}

/// The whole conversation of [inFolder] for reading: those messages plus
/// the user's own replies kept elsewhere ([others], usually Sent), each
/// message once, oldest first.
List<MessageSummary> conversationThread(
  List<MessageSummary> inFolder,
  Iterable<MessageSummary> others,
) {
  final keys = {for (final m in inFolder) conversationKey(m)};
  final seen = <String>{};
  final all = <MessageSummary>[];
  for (final m in [...inFolder, ...others]) {
    if (!keys.contains(conversationKey(m))) continue;
    final id = m.messageIdHeader == null
        ? '${m.folderId}\u0000${m.id}'
        : _norm(m.messageIdHeader!);
    if (seen.add(id)) all.add(m);
  }
  all.sort((a, b) => a.date.compareTo(b.date));
  return all;
}
