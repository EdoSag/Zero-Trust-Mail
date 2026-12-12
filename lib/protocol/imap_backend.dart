import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' as em;
import 'package:flutter/foundation.dart';

import '../accounts/mail_account.dart';
import '../html/safe_html.dart';
import '../protect/sender_check.dart';
import '../protect/unsubscribe.dart';
import 'mail_backend.dart';

/// What an IMAP folder looked like at the last sync: which UIDs were the
/// newest messages. Stored as the folder's opaque `state`.
///
/// IMAP has no cheap "what changed" call on every server, so each sync
/// fetches the headers of the newest messages again (a few KB) and compares
/// the UIDs with this window to find deleted ones.
@immutable
class ImapWindow {
  const ImapWindow(this.uidValidity, this.uids);

  /// Changes when the server renumbered the folder: every cached UID is
  /// then meaningless.
  final int uidValidity;
  final List<int> uids;

  static const _prefix = 'imap1';

  String encode() => '$_prefix:$uidValidity:${uids.join(',')}';

  /// Null when [state] is missing or from another format.
  static ImapWindow? decode(String? state) {
    if (state == null) return null;
    final parts = state.split(':');
    if (parts.length != 3 || parts[0] != _prefix) return null;
    final validity = int.tryParse(parts[1]);
    if (validity == null) return null;
    final uids = parts[2].isEmpty
        ? <int>[]
        : parts[2].split(',').map(int.tryParse).whereType<int>().toList();
    return ImapWindow(validity, uids);
  }

  /// UIDs this window had that [now] doesn't, within the range [now]
  /// covers. Older UIDs scrolled out of the window are not called removed,
  /// unless [now] holds the whole folder ([complete]).
  List<int> removedIn(ImapWindow now, {bool complete = false}) {
    if (now.uidValidity != uidValidity) return const [];
    final present = now.uids.toSet();
    final lowest = complete || now.uids.isEmpty
        ? null
        : now.uids.reduce((a, b) => a < b ? a : b);
    return [
      for (final uid in uids)
        if (!present.contains(uid) && (lowest == null || uid >= lowest)) uid,
    ];
  }

  /// Whether [now], a full window, starts above everything this one had:
  /// more mail arrived than one window holds, so the messages in between
  /// were never fetched and the cached list has a hole.
  bool leavesGapTo(ImapWindow now) {
    if (uids.isEmpty || now.uids.isEmpty) return false;
    final highest = uids.reduce((a, b) => a > b ? a : b);
    final lowest = now.uids.reduce((a, b) => a < b ? a : b);
    return lowest > highest;
  }
}

/// Maps the server's folder flags and well-known names to a [FolderRole].
FolderRole folderRoleOf({
  required String path,
  bool inbox = false,
  bool drafts = false,
  bool sent = false,
  bool archive = false,
  bool junk = false,
  bool trash = false,
  bool all = false,
}) {
  if (inbox || path.toUpperCase() == 'INBOX') return FolderRole.inbox;
  if (drafts) return FolderRole.drafts;
  if (sent) return FolderRole.sent;
  if (archive) return FolderRole.archive;
  if (junk) return FolderRole.junk;
  if (trash) return FolderRole.trash;
  if (all) return FolderRole.all;
  // Servers without special-use flags: go by the usual names.
  final name = path.split(RegExp(r'[./]')).last.toLowerCase();
  return switch (name) {
    'drafts' || 'draft' => FolderRole.drafts,
    'sent' || 'sent items' || 'sent mail' || 'sent messages' => FolderRole.sent,
    'archive' || 'archives' => FolderRole.archive,
    'junk' || 'spam' || 'junk e-mail' || 'bulk mail' => FolderRole.junk,
    'trash' ||
    'deleted items' ||
    'deleted messages' ||
    'bin' => FolderRole.trash,
    _ => FolderRole.other,
  };
}

/// The IMAP SEARCH for [text]: TEXT looks in the headers and the body.
/// Hebrew and other non-ASCII text goes as a UTF-8 literal, quotes are
/// escaped, so the text can never change the command.
String imapSearchCriteria(String text) => em.SearchQueryBuilder.from(
  text,
  em.SearchQueryType.allTextHeaders,
).toString();

/// Reads and changes mail on an IMAP server, and sends over SMTP.
///
/// One connection per account, opened on first use and opened again when
/// it drops. Calls run one at a time, because an IMAP connection has one
/// selected folder.
class ImapBackend implements MailBackend {
  ImapBackend({required this.account, required String secret})
    : _secret = secret;

  final MailAccount account;
  final String _secret;

  em.ImapClient? _client;
  String? _selectedPath;
  em.Mailbox? _selected;
  Future<void> _queue = Future.value();

  static const _timeout = Duration(seconds: 30);
  // References is not in the envelope; a draft or reply needs all of it.
  static const _listItems =
      '(UID FLAGS RFC822.SIZE ENVELOPE BODYSTRUCTURE '
      'BODY.PEEK[HEADER.FIELDS (REFERENCES)])';

  /// Runs [task] after the calls before it, mapping every failure to a
  /// [MailException]. A dropped connection is opened again once.
  Future<T> _run<T>(Future<T> Function(em.ImapClient client) task) {
    final done = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        done.complete(await _withRetry(task));
      } catch (e, s) {
        done.completeError(_map(e), s);
      }
    });
    return done.future;
  }

  Future<T> _withRetry<T>(Future<T> Function(em.ImapClient) task) async {
    try {
      return await task(await _connected());
    } on SocketException {
      await _drop();
      return task(await _connected());
    } on em.ImapException catch (e) {
      // A connection that closed while idle shows up as an IMAP error.
      if (_client?.isConnected ?? false) rethrow;
      await _drop();
      if (e.message?.contains('AUTHENTICATIONFAILED') ?? false) rethrow;
      return task(await _connected());
    }
  }

  Future<em.ImapClient> _connected() async {
    final existing = _client;
    if (existing != null && existing.isConnected && existing.isLoggedIn) {
      return existing;
    }
    final client = em.ImapClient(defaultResponseTimeout: _timeout);
    final server = account.incoming;
    try {
      await client.connectToServer(
        server.host,
        server.port,
        isSecure: server.security == MailSecurity.tls,
        timeout: _timeout,
      );
      if (server.security == MailSecurity.startTls) await client.startTls();
    } catch (e) {
      unawaited(client.disconnect().catchError((_) {}));
      rethrow;
    }
    try {
      await client.login(account.signInName, _secret);
    } on em.ImapException catch (e) {
      unawaited(client.disconnect().catchError((_) {}));
      throw MailException(MailFailure.signIn, e.message ?? '');
    }
    _client = client;
    _selectedPath = null;
    _selected = null;
    return client;
  }

  Future<void> _drop() async {
    final client = _client;
    _client = null;
    _selectedPath = null;
    _selected = null;
    if (client != null) {
      try {
        await client.disconnect();
      } catch (_) {}
    }
  }

  Future<em.Mailbox> _select(em.ImapClient client, String path) async {
    final selected = _selected;
    if (selected != null && _selectedPath == path) return selected;
    final box = await client.selectMailboxByPath(path);
    _selectedPath = path;
    _selected = box;
    return box;
  }

  /// Selects [path] again so the counts and UIDNEXT are current.
  Future<em.Mailbox> _reselect(em.ImapClient client, String path) async {
    _selectedPath = null;
    _selected = null;
    return _select(client, path);
  }

  static MailException _map(Object e) {
    if (e is MailException) return e;
    if (e is HandshakeException || e is TlsException) {
      return MailException(MailFailure.certificate, e.toString());
    }
    if (e is SocketException || e is TimeoutException) {
      return MailException(MailFailure.offline, e.toString());
    }
    if (e is em.ImapException) {
      final text = e.message ?? '';
      if (text.contains('AUTHENTICATIONFAILED')) {
        return MailException(MailFailure.signIn, text);
      }
      return MailException(MailFailure.server, text);
    }
    if (e is em.SmtpException) {
      final text = e.message ?? '';
      return MailException(
        text.startsWith('5') && text.contains('auth')
            ? MailFailure.signIn
            : MailFailure.server,
        text,
      );
    }
    return MailException(MailFailure.server, e.toString());
  }

  @override
  Future<void> connect() => _run((_) async {});

  @override
  Future<List<MailFolder>> folders() => _run((client) async {
    final boxes = await client.listMailboxes(recursive: true);
    final separator = client.serverInfo.pathSeparator ?? '/';
    final folders = <MailFolder>[];
    for (final box in boxes) {
      if (box.isNotSelectable) continue;
      final cut = box.path.lastIndexOf(separator);
      folders.add(
        MailFolder(
          id: box.path,
          name: box.name,
          parentId: cut > 0 ? box.path.substring(0, cut) : null,
          role: folderRoleOf(
            path: box.path,
            inbox: box.isInbox,
            drafts: box.isDrafts,
            sent: box.isSent,
            archive: box.isArchive,
            junk: box.isJunk,
            trash: box.isTrash,
            all: box.hasFlag(em.MailboxFlag.all),
          ),
        ),
      );
    }
    // Counts for the folders people look at; the rest load when opened.
    for (var i = 0; i < folders.length; i++) {
      final f = folders[i];
      if (f.role != FolderRole.inbox && f.role != FolderRole.junk) continue;
      try {
        final box = boxes.firstWhere((b) => b.path == f.id);
        final status = await client.statusMailbox(box, [
          em.StatusFlags.messages,
          em.StatusFlags.unseen,
        ]);
        folders[i] = MailFolder(
          id: f.id,
          name: f.name,
          role: f.role,
          parentId: f.parentId,
          total: status.messagesExists,
          unread: status.messagesUnseen,
        );
      } on em.ImapException {
        // Counts are a nicety; the folder list still works without them.
      }
    }
    return folders;
  });

  @override
  Future<FolderChanges> changes(
    String folderId, {
    String? sinceState,
    int limit = 50,
  }) => _run((client) async {
    final box = await _reselect(client, folderId);
    final before = ImapWindow.decode(sinceState);
    final validity = box.uidValidity ?? 0;
    final exists = box.messagesExists;
    var messages = <MessageSummary>[];
    if (exists > 0) {
      final first = exists - limit + 1 < 1 ? 1 : exists - limit + 1;
      final result = await client.fetchMessages(
        em.MessageSequence.fromRange(first, exists),
        _listItems,
      );
      messages = [
        for (final m in result.messages)
          if (m.uid != null) summaryOf(m, folderId),
      ];
    }
    final now = ImapWindow(validity, [
      for (final m in messages) int.parse(m.id),
    ]);
    // The window covers the whole folder.
    final complete = exists <= limit;
    final resync =
        before == null ||
        before.uidValidity != validity ||
        (!complete && before.leavesGapTo(now));
    return FolderChanges(
      state: now.encode(),
      upserted: messages,
      removedIds: resync
          ? const []
          : [
              for (final uid in before.removedIn(now, complete: complete))
                '$uid',
            ],
      resync: resync,
    );
  });

  @override
  Future<List<MessageSummary>> older(
    String folderId, {
    required String beforeId,
    int limit = 50,
  }) => _run((client) async {
    final before = int.tryParse(beforeId);
    if (before == null || before <= 1) return const <MessageSummary>[];
    await _select(client, folderId);
    final search = await client.uidSearchMessages(
      searchCriteria: 'UID 1:${before - 1}',
    );
    final uids = search.matchingSequence?.toList() ?? const <int>[];
    if (uids.isEmpty) return const <MessageSummary>[];
    uids.sort();
    final page = uids.length > limit ? uids.sublist(uids.length - limit) : uids;
    final result = await client.uidFetchMessages(
      em.MessageSequence.fromIds(page, isUid: true),
      _listItems,
    );
    return [
      for (final m in result.messages)
        if (m.uid != null) summaryOf(m, folderId),
    ];
  });

  @override
  Future<List<MessageSummary>> search(
    String folderId,
    String query, {
    int limit = 50,
  }) => _run((client) async {
    final text = query.trim();
    if (text.isEmpty) return const <MessageSummary>[];
    await _select(client, folderId);
    final search = await client.uidSearchMessages(
      searchCriteria: imapSearchCriteria(text),
    );
    final uids = search.matchingSequence?.toList() ?? <int>[];
    if (uids.isEmpty) return const <MessageSummary>[];
    uids.sort();
    final page = uids.length > limit ? uids.sublist(uids.length - limit) : uids;
    final result = await client.uidFetchMessages(
      em.MessageSequence.fromIds(page, isUid: true),
      _listItems,
    );
    return [
      for (final m in result.messages)
        if (m.uid != null) summaryOf(m, folderId),
    ]..sort((a, b) => b.date.compareTo(a.date));
  });

  @override
  Future<MessageBody> body(String folderId, String messageId) => _run((
    client,
  ) async {
    await _select(client, folderId);
    final result = await client.uidFetchMessage(_uid(messageId), 'BODY.PEEK[]');
    if (result.messages.isEmpty) {
      throw const MailException(MailFailure.server, 'Message not found');
    }
    return bodyOf(result.messages.first);
  });

  @override
  Future<Uint8List> attachment(
    String folderId,
    String messageId,
    String partId,
  ) => _run((client) async {
    await _select(client, folderId);
    final result = await client.uidFetchMessage(
      _uid(messageId),
      'BODY.PEEK[$partId]',
    );
    final message = result.messages.isEmpty ? null : result.messages.first;
    final bytes = message?.getPart(partId)?.decodeContentBinary();
    if (bytes == null) {
      throw const MailException(MailFailure.server, 'Attachment not found');
    }
    return bytes;
  });

  Future<void> _store(
    String folderId,
    List<String> ids,
    String flag,
    bool on,
  ) => _run((client) async {
    if (ids.isEmpty) return;
    await _select(client, folderId);
    await client.uidStore(
      _sequence(ids),
      [flag],
      action: on ? em.StoreAction.add : em.StoreAction.remove,
      silent: true,
    );
  });

  @override
  Future<void> setSeen(String folderId, List<String> ids, bool seen) =>
      _store(folderId, ids, em.MessageFlags.seen, seen);

  @override
  Future<void> setFlagged(String folderId, List<String> ids, bool flagged) =>
      _store(folderId, ids, em.MessageFlags.flagged, flagged);

  @override
  Future<void> move(String fromFolderId, List<String> ids, String toFolderId) =>
      _run((client) async {
        if (ids.isEmpty) return;
        await _select(client, fromFolderId);
        final sequence = _sequence(ids);
        if (client.serverInfo.supports('MOVE')) {
          await client.uidMove(sequence, targetMailboxPath: toFolderId);
        } else {
          await client.uidCopy(sequence, targetMailboxPath: toFolderId);
          await client.uidStore(sequence, [
            em.MessageFlags.deleted,
          ], action: em.StoreAction.add);
          await client.uidExpunge(sequence);
        }
      });

  @override
  Future<void> expunge(String folderId, List<String> ids) =>
      _run((client) async {
        if (ids.isEmpty) return;
        await _select(client, folderId);
        final sequence = _sequence(ids);
        await client.uidStore(sequence, [
          em.MessageFlags.deleted,
        ], action: em.StoreAction.add);
        await client.uidExpunge(sequence);
      });

  @override
  Future<void> send(OutgoingMessage message) async {
    final out = account.outgoing;
    if (out == null) {
      throw const MailException(MailFailure.server, 'No outgoing server');
    }
    final mime = mimeOf(message);
    final smtp = em.SmtpClient(account.email.split('@').last);
    try {
      await smtp.connectToServer(
        out.host,
        out.port,
        isSecure: out.security == MailSecurity.tls,
        timeout: _timeout,
      );
      await smtp.ehlo();
      if (out.security == MailSecurity.startTls) {
        await smtp.startTls();
        await smtp.ehlo();
      }
      try {
        await smtp.authenticate(account.signInName, _secret);
      } on em.SmtpException catch (e) {
        throw MailException(MailFailure.signIn, e.message ?? '');
      }
      await smtp.sendMessage(mime);
    } catch (e) {
      throw _map(e);
    } finally {
      try {
        await smtp.quit();
      } catch (_) {}
    }
    // Gmail and Outlook keep their own copy; other servers need one.
    if (!_serverStoresSent) {
      // The mail has gone: a missing Sent copy must not read as a failed
      // send, or the outbox would send it again.
      try {
        await _run((client) async {
          final boxes = await client.listMailboxes(recursive: true);
          final sent = boxes.where((b) => b.isSent).firstOrNull;
          if (sent != null) {
            await client.appendMessage(
              mime,
              targetMailbox: sent,
              flags: [em.MessageFlags.seen],
            );
          }
        });
      } on Object {
        // Kept without a Sent copy.
      }
    }
  }

  bool get _serverStoresSent {
    final host = account.outgoing?.host ?? '';
    return host.endsWith('gmail.com') ||
        host.endsWith('office365.com') ||
        host.endsWith('outlook.com');
  }

  /// The Drafts folder: the one the server marks, one with a usual name,
  /// or a new "Drafts".
  Future<String> _draftsPath(em.ImapClient client) async {
    final boxes = await client.listMailboxes(recursive: true);
    for (final b in boxes) {
      if (b.isDrafts) return b.path;
    }
    for (final b in boxes) {
      if (folderRoleOf(path: b.path) == FolderRole.drafts) return b.path;
    }
    await client.createMailbox('Drafts');
    return 'Drafts';
  }

  Future<List<int>> _draftUids(
    em.ImapClient client,
    String path,
    String messageId,
  ) async {
    await _reselect(client, path);
    final quoted = messageId.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    final search = await client.uidSearchMessages(
      searchCriteria: 'HEADER Message-ID "$quoted"',
    );
    return search.matchingSequence?.toList() ?? const <int>[];
  }

  @override
  Future<void> saveDraft(OutgoingMessage message) => _run((client) async {
    final path = await _draftsPath(client);
    final id = message.messageIdHeader;
    final older = id == null
        ? const <int>[]
        : await _draftUids(client, path, id);
    final bytes = Uint8List.fromList(
      utf8.encode(mimeOf(message).renderMessage()),
    );
    await client.appendMessageBytes(
      bytes,
      targetMailboxPath: path,
      flags: [em.MessageFlags.draft, em.MessageFlags.seen],
    );
    // Only once the new version is stored: a failed save loses nothing.
    if (older.isNotEmpty) {
      await _select(client, path);
      final sequence = em.MessageSequence.fromIds(older, isUid: true);
      await client.uidStore(sequence, [
        em.MessageFlags.deleted,
      ], action: em.StoreAction.add);
      await client.uidExpunge(sequence);
    }
    _selectedPath = null;
    _selected = null;
  });

  @override
  Future<void> deleteDraft(String messageIdHeader) => _run((client) async {
    final path = await _draftsPath(client);
    final uids = await _draftUids(client, path, messageIdHeader);
    if (uids.isEmpty) return;
    final sequence = em.MessageSequence.fromIds(uids, isUid: true);
    await client.uidStore(sequence, [
      em.MessageFlags.deleted,
    ], action: em.StoreAction.add);
    await client.uidExpunge(sequence);
  });

  @override
  Future<FolderIds> allIds(String folderId) => _run((client) async {
    final box = await _reselect(client, folderId);
    if (box.messagesExists == 0) {
      return (generation: box.uidValidity ?? 0, ids: const <String>[]);
    }
    final search = await client.uidSearchMessages(searchCriteria: 'ALL');
    final uids = search.matchingSequence?.toList() ?? <int>[];
    uids.sort();
    return (
      generation: box.uidValidity ?? 0,
      ids: [for (final u in uids) '$u'],
    );
  });

  @override
  Future<Map<String, String>> messageIdHeaders(String folderId) =>
      _run((client) async {
        final box = await _reselect(client, folderId);
        final exists = box.messagesExists;
        final ids = <String, String>{};
        // In slices, so a folder of 100,000 messages never comes as one reply.
        const slice = 2000;
        for (var start = 1; start <= exists; start += slice) {
          final end = start + slice - 1 < exists ? start + slice - 1 : exists;
          final result = await client.fetchMessagesByCriteria(
            '$start:$end (UID BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])',
            responseTimeout: const Duration(minutes: 2),
          );
          for (final m in result.messages) {
            final id = messageIdOf(m.getHeaderValue('message-id'));
            if (id != null && m.uid != null) ids['${m.uid}'] = id;
          }
        }
        return ids;
      });

  @override
  Future<List<RawMessage>> raw(String folderId, List<String> ids) =>
      _run((client) async {
        if (ids.isEmpty) return const <RawMessage>[];
        await _select(client, folderId);
        final result = await client.uidFetchMessages(
          _sequence(ids),
          '(UID FLAGS INTERNALDATE BODY.PEEK[])',
          responseTimeout: const Duration(minutes: 3),
        );
        return [
          for (final m in result.messages)
            if (m.uid != null) rawOf(m),
        ];
      });

  @override
  Future<void> appendRaw(String folderId, RawMessage message) =>
      _run((client) async {
        await client.appendMessageBytes(
          message.bytes,
          targetMailboxPath: folderId,
          flags: [
            if (message.seen) em.MessageFlags.seen,
            if (message.flagged) em.MessageFlags.flagged,
            if (message.answered) em.MessageFlags.answered,
          ],
          internalDate: message.date,
          responseTimeout: const Duration(minutes: 3),
        );
        // The selected folder's counts are stale after an append into it.
        if (_selectedPath == folderId) {
          _selectedPath = null;
          _selected = null;
        }
      });

  @override
  Future<MailFolder> createFolder(String name, {String? parentId}) =>
      _run((client) async {
        final boxes = await client.listMailboxes(recursive: true);
        final separator = client.serverInfo.pathSeparator ?? '/';
        final path = parentId == null ? name : '$parentId$separator$name';
        final existing = boxes.where((b) => b.path == path).firstOrNull;
        if (existing == null) await client.createMailbox(path);
        return MailFolder(id: path, name: name, parentId: parentId);
      });

  @override
  Future<void> close() async {
    await _queue;
    final client = _client;
    _client = null;
    if (client != null) {
      try {
        await client.logout();
      } catch (_) {}
      await _drop();
    }
  }

  static int _uid(String id) {
    final uid = int.tryParse(id);
    if (uid == null) {
      throw MailException(MailFailure.server, 'Not an IMAP id: $id');
    }
    return uid;
  }

  static em.MessageSequence _sequence(List<String> ids) =>
      em.MessageSequence.fromIds(ids.map(_uid).toList(), isUid: true);
}

MailAddress _address(em.MailAddress a) =>
    MailAddress(a.email, a.personalName ?? '');

List<String> _messageIds(String? header) =>
    RegExp(r'<[^<>\s]+>').allMatches(header ?? '').map((m) => m[0]!).toList();

/// The list entry for [m], from its envelope and body structure.
@visibleForTesting
MessageSummary summaryOf(em.MimeMessage m, String folderId) {
  final envelope = m.envelope;
  final from = envelope?.from ?? m.from ?? const <em.MailAddress>[];
  final inReplyTo = envelope?.inReplyTo ?? m.getHeaderValue('in-reply-to');
  // The whole thread line, oldest first, ending with the one answered.
  final references = _messageIds(m.getHeaderValue('references'));
  for (final id in _messageIds(inReplyTo)) {
    if (!references.contains(id)) references.add(id);
  }
  return MessageSummary(
    id: '${m.uid}',
    folderId: folderId,
    from: from.isEmpty ? const MailAddress('') : _address(from.first),
    to: [...?(envelope?.to ?? m.to)?.map(_address)],
    cc: [...?(envelope?.cc ?? m.cc)?.map(_address)],
    replyTo: [...?(envelope?.replyTo ?? m.replyTo)?.map(_address)],
    bcc: [...?(envelope?.bcc ?? m.bcc)?.map(_address)],
    subject: (envelope?.subject ?? m.decodeSubject() ?? '').trim(),
    date:
        envelope?.date ??
        m.decodeDate() ??
        DateTime.fromMillisecondsSinceEpoch(0),
    messageIdHeader:
        envelope?.messageId ?? m.getHeaderValue('message-id')?.trim(),
    references: references,
    seen: m.isSeen,
    flagged: m.isFlagged,
    answered: m.isAnswered,
    hasAttachments: m.body != null && m.hasAttachments(),
    size: m.size ?? 0,
  );
}

/// The `<id@host>` in a Message-ID header, or null.
String? messageIdOf(String? header) {
  final ids = _messageIds(header);
  return ids.isEmpty ? null : ids.first;
}

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

/// An IMAP INTERNALDATE, like `17-Jul-1996 02:44:25 -0700`.
@visibleForTesting
DateTime? internalDateOf(String? text) {
  final m = RegExp(
    r'^\s*(\d{1,2})-([A-Za-z]{3})-(\d{4}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2})',
  ).firstMatch(text ?? '');
  if (m == null) return null;
  final month = _months.indexOf(m[2]!.toLowerCase()) + 1;
  if (month == 0) return null;
  final local = DateTime.utc(
    int.parse(m[3]!),
    month,
    int.parse(m[1]!),
    int.parse(m[4]!),
    int.parse(m[5]!),
    int.parse(m[6]!),
  );
  final offset = Duration(hours: int.parse(m[8]!), minutes: int.parse(m[9]!));
  return m[7] == '+' ? local.subtract(offset) : local.add(offset);
}

/// A fetched full message, as it is stored, for copying.
@visibleForTesting
RawMessage rawOf(em.MimeMessage m) {
  final data = m.mimeData;
  final bytes = data is em.BinaryMimeData
      ? data.data
      : Uint8List.fromList(utf8.encode(m.renderMessage()));
  return RawMessage(
    id: '${m.uid}',
    bytes: bytes,
    date: internalDateOf(m.internalDate) ?? m.decodeDate(),
    messageIdHeader: messageIdOf(m.getHeaderValue('message-id')),
    seen: m.isSeen,
    flagged: m.isFlagged,
    answered: m.isAnswered,
  );
}

/// The armored OpenPGP message [m] carries: the encrypted part of a
/// PGP/MIME mail (RFC 3156), or a block pasted into the text.
String? pgpPayloadOf(em.MimeMessage m) {
  if (m.mediaType.sub == em.MediaSubtype.multipartEncrypted) {
    for (final part in m.parts ?? const <em.MimePart>[]) {
      final type = part.mediaType.text;
      if (type == 'application/octet-stream' || type == 'text/plain') {
        final text = part.decodeContentText();
        if (text != null && text.contains('-----BEGIN PGP MESSAGE-----')) {
          return text;
        }
      }
    }
    return null;
  }
  final text = m.decodeTextPlainPart();
  if (text == null) return null;
  final block = RegExp(
    r'-----BEGIN PGP MESSAGE-----[\s\S]*?-----END PGP MESSAGE-----',
  ).firstMatch(text);
  return block?[0];
}

/// The calendar invite [m] carries: its first text/calendar part.
String? calendarOf(em.MimePart m) {
  final type = m.mediaType.text.toLowerCase();
  if (type == 'text/calendar' || type == 'application/ics') {
    final text = m.decodeContentText();
    if (text != null &&
        text.length < 512 * 1024 &&
        text.contains('BEGIN:VEVENT')) {
      return text;
    }
  }
  for (final part in m.parts ?? const <em.MimePart>[]) {
    if (calendarOf(part) case final found?) return found;
  }
  return null;
}

/// The readable parts and attachment list of a full message.
@visibleForTesting
MessageBody bodyOf(em.MimeMessage m) {
  final autocrypt = m.getHeaderValue('autocrypt');
  final auth = MailAuth.parse(m.getHeaderValue('authentication-results'));
  final from = m.from;
  final sender = from == null || from.isEmpty
      ? null
      : from.first.email.toLowerCase();
  if (pgpPayloadOf(m) case final pgp?) {
    // Opened on the phone, with the user's key.
    return MessageBody(
      pgp: pgp,
      autocrypt: autocrypt,
      auth: auth,
      sender: sender,
    );
  }
  final attachments = <AttachmentInfo>[
    for (final info in m.findContentInfo())
      AttachmentInfo(
        partId: info.fetchId,
        fileName: info.fileName ?? 'attachment',
        mimeType: info.mediaType?.text ?? 'application/octet-stream',
        size: info.size ?? 0,
        inline:
            info.contentDisposition?.disposition ==
            em.ContentDisposition.inline,
      ),
  ];
  final html = m.decodeTextHtmlPart();
  return MessageBody(
    text: m.decodeTextPlainPart(),
    // Pictures sent inside the mail show without another fetch.
    html: html == null
        ? null
        : embedInlineImages(html, (cid) {
            final part = m.getPartWithContentId(cid);
            final bytes = part?.decodeContentBinary();
            if (part == null || bytes == null) return null;
            return (mimeType: part.mediaType.text, bytes: bytes);
          }),
    attachments: attachments,
    auth: auth,
    autocrypt: autocrypt,
    sender: sender,
    unsubscribe: Unsubscribe.parse(
      m.getHeaderValue('list-unsubscribe'),
      m.getHeaderValue('list-unsubscribe-post'),
    ),
    invite: calendarOf(m),
  );
}

/// [content], the decrypted inside of an encrypted mail (itself a whole
/// MIME message), as a body whose files are already at hand.
MessageBody openedBodyOf(
  String content, {
  required PgpSignature signature,
  MailAuth? auth,
  String? autocrypt,
  String? sender,
}) {
  final inner = em.MimeMessage.parseFromText(content);
  final body = bodyOf(inner);
  return MessageBody(
    text: body.text,
    html: body.html,
    attachments: [
      for (final a in body.attachments)
        AttachmentInfo(
          partId: a.partId,
          fileName: a.fileName,
          mimeType: a.mimeType,
          size: a.size,
          inline: a.inline,
          data: inner.getPart(a.partId)?.decodeContentBinary(),
        ),
    ],
    auth: auth,
    autocrypt: autocrypt,
    signature: signature,
    sender: sender,
    invite: calendarOf(inner),
  );
}

/// What gets encrypted: the whole message with its headers (so the real
/// subject travels inside), but without Bcc.
String pgpInnerMime(OutgoingMessage message) => mimeOf(
  OutgoingMessage(
    from: message.from,
    to: message.to,
    cc: message.cc,
    subject: message.subject,
    text: message.text,
    html: message.html,
    inReplyTo: message.inReplyTo,
    references: message.references,
    attachments: message.attachments,
    messageIdHeader: message.messageIdHeader,
  ),
).renderMessage();

/// [message] as a MIME message ready for SMTP.
@visibleForTesting
em.MimeMessage mimeOf(OutgoingMessage message) {
  em.MailAddress convert(MailAddress a) =>
      em.MailAddress(a.name.isEmpty ? null : a.name, a.email);
  final builder = em.MessageBuilder()
    ..from = [convert(message.from)]
    ..to = message.to.map(convert).toList()
    ..cc = message.cc.map(convert).toList()
    ..bcc = message.bcc.map(convert).toList()
    ..subject = message.subject;
  if (message.messageIdHeader case final id?) builder.messageId = id;
  if (message.inReplyTo != null) {
    builder.setHeader('In-Reply-To', message.inReplyTo);
  }
  if (message.references.isNotEmpty) {
    builder.setHeader('References', message.references.join(' '));
  }
  if (message.autocrypt case final autocrypt?) {
    builder.setHeader('Autocrypt', autocrypt);
  }
  if (message.pgp case final armored?) {
    // The real subject is inside; the server sees only this.
    builder
      ..subject = '...'
      ..setContentType(
        em.MediaType.fromSubtype(em.MediaSubtype.multipartEncrypted),
        parameters: {'protocol': 'application/pgp-encrypted'},
      )
      ..addText(
        'Version: 1',
        mediaType: em.MediaType.fromSubtype(
          em.MediaSubtype.applicationPgpEncrypted,
        ),
        transferEncoding: em.TransferEncoding.sevenBit,
      )
      ..addText(
        armored,
        mediaType: em.MediaType.fromText('application/octet-stream'),
        transferEncoding: em.TransferEncoding.sevenBit,
        disposition: em.ContentDispositionHeader.from(
          em.ContentDisposition.inline,
          filename: 'encrypted.asc',
        ),
      );
    return builder.buildMimeMessage();
  }
  final html = message.html;
  if (html == null) {
    builder.addTextPlain(message.text);
  } else {
    builder
      ..setContentType(
        em.MediaType.fromSubtype(em.MediaSubtype.multipartAlternative),
      )
      ..addTextPlain(message.text)
      ..addTextHtml(html);
  }
  for (final a in message.attachments) {
    builder.addBinary(
      a.bytes,
      em.MediaType.fromText(a.mimeType),
      filename: a.fileName,
    );
  }
  return builder.buildMimeMessage();
}
