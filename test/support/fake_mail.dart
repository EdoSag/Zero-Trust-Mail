import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/protect/sender_check.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';

/// A mail server in memory: folders, messages and bodies, plus a switch
/// that makes every call fail.
class FakeMailServer {
  final folders = <MailFolder>[
    const MailFolder(id: 'INBOX', name: 'INBOX', role: FolderRole.inbox),
    const MailFolder(id: 'Archive', name: 'Archive', role: FolderRole.archive),
    const MailFolder(id: 'Trash', name: 'Trash', role: FolderRole.trash),
    const MailFolder(id: 'Receipts', name: 'Receipts'),
  ];

  /// Folder id -> messages, any order.
  final messages = <String, List<MessageSummary>>{};
  final bodies = <String, MessageBody>{};

  /// Every call throws this, when set.
  MailFailure? failWith;

  /// The secrets the server saw, to check the right password was used.
  final secretsUsed = <String>[];

  /// Calls in order, like `setSeen INBOX 1 true`.
  final calls = <String>[];

  /// Messages sent, in order.
  final sent = <OutgoingMessage>[];

  /// Messages copied in (import), in order, with their folder.
  final appended = <(String, RawMessage)>[];

  /// Message-IDs the server refuses to take in.
  final refuse = <String>{};

  /// UIDVALIDITY of every folder.
  int generation = 1;

  int _nextUid = 100;

  MessageSummary add(
    String folderId, {
    required String from,
    String fromName = '',
    List<MailAddress> to = const [MailAddress('dana@example.com', 'Dana Levi')],
    List<MailAddress> cc = const [],
    List<MailAddress> replyTo = const [],
    String? messageIdHeader,
    List<String> references = const [],
    String subject = 'Hello',
    DateTime? date,
    bool seen = false,
    bool flagged = false,
    String? text,
    String? html,
    bool answered = false,
    List<AttachmentInfo> attachments = const [],
    MailAuth? auth,
    String? invite,
  }) {
    final id = '${_nextUid++}';
    final m = MessageSummary(
      id: id,
      folderId: folderId,
      from: MailAddress(from, fromName),
      to: to,
      cc: cc,
      replyTo: replyTo,
      messageIdHeader: messageIdHeader,
      references: references,
      subject: subject,
      date: date ?? DateTime(2026, 11, 30, 9, 15),
      seen: seen,
      flagged: flagged,
      answered: answered,
      hasAttachments: attachments.isNotEmpty,
    );
    messages.putIfAbsent(folderId, () => []).add(m);
    bodies['$folderId/$id'] = MessageBody(
      text: text,
      html: html,
      attachments: attachments,
      auth: auth,
      invite: invite,
    );
    return m;
  }

  List<MessageSummary> inFolder(String id) => messages[id] ?? const [];
}

class FakeBackend implements MailBackend {
  FakeBackend(this.server, this.account, String secret) {
    server.secretsUsed.add(secret);
  }

  final FakeMailServer server;
  final MailAccount account;

  void _check() {
    if (server.failWith case final f?) throw MailException(f, 'fake');
  }

  @override
  Future<void> connect() async => _check();

  @override
  Future<List<MailFolder>> folders() async {
    _check();
    return [
      for (final f in server.folders)
        MailFolder(
          id: f.id,
          name: f.name,
          role: f.role,
          unread: server.inFolder(f.id).where((m) => !m.seen).length,
        ),
    ];
  }

  @override
  Future<FolderChanges> changes(
    String folderId, {
    String? sinceState,
    int limit = 50,
  }) async {
    _check();
    final all = [...server.inFolder(folderId)]
      ..sort((a, b) => b.date.compareTo(a.date));
    return FolderChanges(
      state: 's${all.length}',
      upserted: all.take(limit).toList(),
      resync: true,
    );
  }

  @override
  Future<List<MessageSummary>> older(
    String folderId, {
    required String beforeId,
    int limit = 50,
  }) async {
    _check();
    server.calls.add('older $folderId $beforeId');
    return const [];
  }

  @override
  Future<List<MessageSummary>> search(
    String folderId,
    String query, {
    int limit = 50,
  }) async {
    _check();
    server.calls.add('search $folderId $query');
    final q = query.toLowerCase();
    final found = [
      for (final m in server.inFolder(folderId))
        if ([
          m.from.email,
          m.from.name,
          m.subject,
          server.bodies['$folderId/${m.id}']?.text ?? '',
        ].join(' ').toLowerCase().contains(q))
          m,
    ]..sort((a, b) => b.date.compareTo(a.date));
    return found.take(limit).toList();
  }

  @override
  Future<MessageBody> body(String folderId, String messageId) async {
    _check();
    server.calls.add('body $folderId $messageId');
    return server.bodies['$folderId/$messageId']!;
  }

  @override
  Future<Uint8List> attachment(
    String folderId,
    String messageId,
    String partId,
  ) async {
    _check();
    server.calls.add('attachment $folderId $messageId $partId');
    return Uint8List.fromList(utf8.encode('file $partId'));
  }

  void _update(
    String folderId,
    List<String> ids,
    MessageSummary Function(MessageSummary) f,
  ) {
    final list = server.messages[folderId] ?? [];
    for (var i = 0; i < list.length; i++) {
      if (ids.contains(list[i].id)) list[i] = f(list[i]);
    }
  }

  @override
  Future<void> setSeen(String folderId, List<String> ids, bool seen) async {
    _check();
    server.calls.add('setSeen $folderId ${ids.join(',')} $seen');
    _update(folderId, ids, (m) => m.copyWith(seen: seen));
  }

  @override
  Future<void> setFlagged(
    String folderId,
    List<String> ids,
    bool flagged,
  ) async {
    _check();
    server.calls.add('setFlagged $folderId ${ids.join(',')} $flagged');
    _update(folderId, ids, (m) => m.copyWith(flagged: flagged));
  }

  @override
  Future<void> move(
    String fromFolderId,
    List<String> ids,
    String toFolderId,
  ) async {
    _check();
    server.calls.add('move $fromFolderId ${ids.join(',')} $toFolderId');
    final from = server.messages[fromFolderId] ?? [];
    final moving = from.where((m) => ids.contains(m.id)).toList();
    from.removeWhere((m) => ids.contains(m.id));
    server.messages
        .putIfAbsent(toFolderId, () => [])
        .addAll(moving.map((m) => m.copyWith(folderId: toFolderId)));
  }

  @override
  Future<void> expunge(String folderId, List<String> ids) async {
    _check();
    server.calls.add('expunge $folderId ${ids.join(',')}');
    server.messages[folderId]?.removeWhere((m) => ids.contains(m.id));
  }

  @override
  Future<void> send(OutgoingMessage message) async {
    _check();
    server.calls.add('send');
    server.sent.add(message);
  }

  String _drafts() {
    for (final f in server.folders) {
      if (f.role == FolderRole.drafts) return f.id;
    }
    server.folders.add(
      const MailFolder(id: 'Drafts', name: 'Drafts', role: FolderRole.drafts),
    );
    return 'Drafts';
  }

  @override
  Future<void> saveDraft(OutgoingMessage message) async {
    _check();
    final id = message.messageIdHeader!;
    server.calls.add('saveDraft $id');
    final folder = _drafts();
    server.messages[folder]?.removeWhere((m) => m.messageIdHeader == id);
    final uid = '${server._nextUid++}';
    server.messages
        .putIfAbsent(folder, () => [])
        .add(
          MessageSummary(
            id: uid,
            folderId: folder,
            from: message.from,
            to: message.to,
            cc: message.cc,
            bcc: message.bcc,
            subject: message.subject,
            date: DateTime(2026, 12, 2, 9),
            messageIdHeader: id,
            references: message.references,
            seen: true,
            hasAttachments: message.attachments.isNotEmpty,
          ),
        );
    server.bodies['$folder/$uid'] = MessageBody(
      text: message.text,
      attachments: [
        for (final (i, a) in message.attachments.indexed)
          AttachmentInfo(
            partId: '${i + 2}',
            fileName: a.fileName,
            mimeType: a.mimeType,
            size: a.bytes.length,
          ),
      ],
    );
  }

  @override
  Future<void> deleteDraft(String messageIdHeader) async {
    _check();
    server.calls.add('deleteDraft $messageIdHeader');
    server.messages[_drafts()]?.removeWhere(
      (m) => m.messageIdHeader == messageIdHeader,
    );
  }

  @override
  Future<FolderIds> allIds(String folderId) async {
    _check();
    final ids = server.inFolder(folderId).map((m) => int.parse(m.id)).toList()
      ..sort();
    return (generation: server.generation, ids: [for (final i in ids) '$i']);
  }

  @override
  Future<Map<String, String>> messageIdHeaders(String folderId) async {
    _check();
    return {
      for (final m in server.inFolder(folderId))
        if (m.messageIdHeader != null) m.id: m.messageIdHeader!,
    };
  }

  @override
  Future<List<RawMessage>> raw(String folderId, List<String> ids) async {
    _check();
    server.calls.add('raw $folderId ${ids.join(',')}');
    return [
      for (final m in server.inFolder(folderId))
        if (ids.contains(m.id))
          RawMessage(
            id: m.id,
            bytes: Uint8List.fromList(
              utf8.encode(
                '${m.messageIdHeader == null ? '' : 'Message-ID: ${m.messageIdHeader}\r\n'}'
                'Subject: ${m.subject}\r\n\r\nbody\r\n',
              ),
            ),
            date: m.date,
            messageIdHeader: m.messageIdHeader,
            seen: m.seen,
            flagged: m.flagged,
            answered: m.answered,
          ),
    ];
  }

  @override
  Future<void> appendRaw(String folderId, RawMessage message) async {
    _check();
    if (server.refuse.contains(message.messageIdHeader)) {
      throw const MailException(MailFailure.server, 'message too big');
    }
    server.appended.add((folderId, message));
    final text = utf8.decode(message.bytes, allowMalformed: true);
    final subject = RegExp(
      r'^Subject: (.*)\r$',
      multiLine: true,
    ).firstMatch(text)?[1];
    final id = '${server._nextUid++}';
    server.messages
        .putIfAbsent(folderId, () => [])
        .add(
          MessageSummary(
            id: id,
            folderId: folderId,
            from: const MailAddress('someone@example.com'),
            subject: subject ?? '',
            date: message.date ?? DateTime(2026),
            messageIdHeader: message.messageIdHeader,
            seen: message.seen,
            flagged: message.flagged,
          ),
        );
  }

  @override
  Future<MailFolder> createFolder(String name, {String? parentId}) async {
    _check();
    final path = parentId == null ? name : '$parentId/$name';
    final existing = server.folders.where((f) => f.id == path).firstOrNull;
    if (existing != null) return existing;
    server.calls.add('create $path');
    final folder = MailFolder(id: path, name: name, parentId: parentId);
    server.folders.add(folder);
    return folder;
  }

  @override
  Future<void> close() async {}
}
