import 'package:flutter/foundation.dart';

import '../protect/sender_check.dart';
import '../protect/unsubscribe.dart';

/// What a folder is for, so the app can show Inbox, Sent and the rest in
/// the same places whatever the server calls them.
enum FolderRole { inbox, drafts, sent, archive, junk, trash, all, other }

/// The first folder with [role], if the account has one.
MailFolder? folderWithRole(List<MailFolder> folders, FolderRole role) {
  for (final f in folders) {
    if (f.role == role) return f;
  }
  return null;
}

@immutable
class MailFolder {
  const MailFolder({
    required this.id,
    required this.name,
    this.role = FolderRole.other,
    this.parentId,
    this.unread = 0,
    this.total = 0,
  });

  /// The server's id: the IMAP path, or the JMAP mailbox id.
  final String id;
  final String name;
  final FolderRole role;
  final String? parentId;
  final int unread;
  final int total;
}

@immutable
class MailAddress {
  const MailAddress(this.email, [this.name = '']);
  final String email;
  final String name;

  String get label => name.isEmpty ? email : name;

  @override
  bool operator ==(Object other) =>
      other is MailAddress && other.email == email && other.name == name;

  @override
  int get hashCode => Object.hash(email, name);
}

/// A message as it appears in a list: headers only, no body.
@immutable
class MessageSummary {
  const MessageSummary({
    required this.id,
    required this.folderId,
    required this.from,
    required this.subject,
    required this.date,
    this.to = const [],
    this.cc = const [],
    this.replyTo = const [],
    this.bcc = const [],
    this.preview = '',
    this.threadId,
    this.messageIdHeader,
    this.references = const [],
    this.seen = false,
    this.flagged = false,
    this.answered = false,
    this.hasAttachments = false,
    this.size = 0,
  });

  /// The server's id inside [folderId]: the IMAP UID, or the JMAP email id.
  final String id;
  final String folderId;
  final MailAddress from;
  final List<MailAddress> to;
  final List<MailAddress> cc;

  /// Where replies go, when the sender asked for another address.
  final List<MailAddress> replyTo;

  /// Only known for the user's own mail (drafts and Sent).
  final List<MailAddress> bcc;
  final String subject;
  final DateTime date;

  /// First words of the body, when the server gives them.
  final String preview;

  /// The server's conversation id (JMAP). IMAP conversations are built on
  /// the phone from [messageIdHeader] and [references].
  final String? threadId;
  final String? messageIdHeader;
  final List<String> references;
  final bool seen;
  final bool flagged;
  final bool answered;
  final bool hasAttachments;
  final int size;

  MessageSummary copyWith({bool? seen, bool? flagged, String? folderId}) =>
      MessageSummary(
        id: id,
        folderId: folderId ?? this.folderId,
        from: from,
        to: to,
        cc: cc,
        replyTo: replyTo,
        bcc: bcc,
        subject: subject,
        date: date,
        preview: preview,
        threadId: threadId,
        messageIdHeader: messageIdHeader,
        references: references,
        seen: seen ?? this.seen,
        flagged: flagged ?? this.flagged,
        answered: answered,
        hasAttachments: hasAttachments,
        size: size,
      );
}

@immutable
class AttachmentInfo {
  const AttachmentInfo({
    required this.partId,
    required this.fileName,
    required this.mimeType,
    required this.size,
    this.inline = false,
    this.data,
  });

  final String partId;
  final String fileName;
  final String mimeType;
  final int size;

  /// Shown inside the message (an embedded picture), not as a file.
  final bool inline;

  /// The bytes, when the message brought them along (one that was
  /// encrypted is opened whole); otherwise fetched from the server.
  final Uint8List? data;
}

/// What the signature of an opened encrypted mail says.
enum PgpSignature {
  /// Signed by a key this phone knows for the sender, and it checks out.
  verified,

  /// Signed, but by a key this phone doesn't know.
  unknownKey,

  /// Signed, and the signature does not match: changed on the way.
  bad,

  /// Not signed.
  none,
}

/// The readable parts of a message. Attachments are fetched one by one.
@immutable
class MessageBody {
  const MessageBody({
    this.text,
    this.html,
    this.attachments = const [],
    this.auth,
    this.pgp,
    this.autocrypt,
    this.signature,
    this.sender,
    this.unsubscribe,
    this.invite,
  });
  final String? text;
  final String? html;
  final List<AttachmentInfo> attachments;

  /// What the user's server found checking the sender; null when it
  /// didn't say.
  final MailAuth? auth;

  /// The armored OpenPGP message, when the mail is encrypted; it is
  /// opened on the phone (see `openPgpBody`).
  final String? pgp;

  /// The sender's Autocrypt header: their public key.
  final String? autocrypt;

  /// Set once an encrypted mail was opened: what its signature says.
  final PgpSignature? signature;

  /// The From address, lower case: whose key signs it, and whose
  /// Autocrypt key it carries.
  final String? sender;

  /// How to leave the mailing list it came from.
  final Unsubscribe? unsubscribe;

  /// A calendar invite it carries (the iCalendar text).
  final String? invite;

  /// It came encrypted and was opened on this phone.
  bool get decrypted => signature != null;
}

/// What changed in a folder since the app last looked.
@immutable
class FolderChanges {
  const FolderChanges({
    required this.state,
    this.upserted = const [],
    this.removedIds = const [],
    this.resync = false,
  });

  /// Opaque marker to pass to the next `changes` call.
  final String state;

  /// New messages and messages whose flags changed.
  final List<MessageSummary> upserted;
  final List<String> removedIds;

  /// The server can't say what changed (the marker is too old): drop the
  /// folder's cache and take [upserted] as its whole content.
  final bool resync;
}

@immutable
class OutgoingMessage {
  const OutgoingMessage({
    required this.from,
    required this.to,
    required this.subject,
    this.cc = const [],
    this.bcc = const [],
    this.text = '',
    this.html,
    this.inReplyTo,
    this.references = const [],
    this.attachments = const [],
    this.messageIdHeader,
    this.pgp,
    this.autocrypt,
  });

  final MailAddress from;
  final List<MailAddress> to;
  final List<MailAddress> cc;
  final List<MailAddress> bcc;
  final String subject;
  final String text;
  final String? html;
  final String? inReplyTo;
  final List<String> references;
  final List<OutgoingAttachment> attachments;

  /// Its own Message-ID, `<…@…>`. A draft keeps the same one through every
  /// save, so the newer version replaces the older one. Null makes one up.
  final String? messageIdHeader;

  /// The whole message (headers, text, files) encrypted, armored: what
  /// goes out instead of them (PGP/MIME, RFC 3156).
  final String? pgp;

  /// Value of the Autocrypt header that offers the sender's key.
  final String? autocrypt;

  OutgoingMessage withPgp({String? pgp, String? autocrypt}) => OutgoingMessage(
    from: from,
    to: to,
    cc: cc,
    bcc: bcc,
    subject: subject,
    text: text,
    html: html,
    inReplyTo: inReplyTo,
    references: references,
    attachments: attachments,
    messageIdHeader: messageIdHeader,
    pgp: pgp ?? this.pgp,
    autocrypt: autocrypt ?? this.autocrypt,
  );

  OutgoingMessage withAttachments(List<OutgoingAttachment> more) =>
      OutgoingMessage(
        from: from,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        text: text,
        html: html,
        inReplyTo: inReplyTo,
        references: references,
        attachments: [...more, ...attachments],
        messageIdHeader: messageIdHeader,
        pgp: pgp,
        autocrypt: autocrypt,
      );
}

@immutable
class OutgoingAttachment {
  const OutgoingAttachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });
  final String fileName;
  final String mimeType;
  final Uint8List bytes;
}

/// A whole message as the server stores it, for copying it elsewhere.
class RawMessage {
  const RawMessage({
    required this.id,
    required this.bytes,
    this.date,
    this.messageIdHeader,
    this.seen = false,
    this.flagged = false,
    this.answered = false,
  });

  /// The id in the folder it came from; empty for mail from a file.
  final String id;

  /// The full message source (RFC 5322), never re-encoded.
  final Uint8List bytes;

  /// When it arrived; the copy keeps this date.
  final DateTime? date;
  final String? messageIdHeader;
  final bool seen;
  final bool flagged;
  final bool answered;
}

/// Every message id in a folder, oldest first, with the folder's numbering
/// generation (IMAP UIDVALIDITY): ids only compare within one generation.
typedef FolderIds = ({int generation, List<String> ids});

/// Why a mail server call failed, in terms the app can act on.
enum MailFailure {
  /// No connection, or the server didn't answer. Try again later.
  offline,

  /// The server refused the name or password. Ask for it again.
  signIn,

  /// The server's certificate can't be trusted. Never continue.
  certificate,

  /// The server answered with something else.
  server,
}

class MailException implements Exception {
  const MailException(this.failure, [this.detail = '']);
  final MailFailure failure;

  /// The server's own words, for the "details" line. Never a password.
  final String detail;

  @override
  String toString() => 'MailException(${failure.name}: $detail)';
}

/// One account's server, the same for IMAP + SMTP and for JMAP. The app's
/// screens, cache and sync only ever see this interface.
///
/// Every method throws [MailException] on failure.
abstract interface class MailBackend {
  /// Signs in and checks the server is usable. Called when an account is
  /// added and before the first sync.
  Future<void> connect();

  Future<List<MailFolder>> folders();

  /// What changed in [folderId] since [sinceState] (null for a first
  /// look, which returns the newest [limit] messages).
  Future<FolderChanges> changes(
    String folderId, {
    String? sinceState,
    int limit = 50,
  });

  /// Older messages than [beforeId], for scrolling back.
  Future<List<MessageSummary>> older(
    String folderId, {
    required String beforeId,
    int limit = 50,
  });

  /// Messages in [folderId] whose sender, recipients, subject or text
  /// contain [query], newest first, at most [limit].
  Future<List<MessageSummary>> search(
    String folderId,
    String query, {
    int limit = 50,
  });

  Future<MessageBody> body(String folderId, String messageId);

  Future<Uint8List> attachment(
    String folderId,
    String messageId,
    String partId,
  );

  Future<void> setSeen(String folderId, List<String> ids, bool seen);
  Future<void> setFlagged(String folderId, List<String> ids, bool flagged);

  Future<void> move(String fromFolderId, List<String> ids, String toFolderId);

  /// Deletes for good. Moving to Trash is [move].
  Future<void> expunge(String folderId, List<String> ids);

  /// Sends [message] and stores a copy in the Sent folder when the server
  /// doesn't do that itself.
  Future<void> send(OutgoingMessage message);

  /// Stores [message] in the Drafts folder (made when missing), replacing
  /// the earlier version with the same [OutgoingMessage.messageIdHeader].
  Future<void> saveDraft(OutgoingMessage message);

  /// Removes every version of the draft with [messageIdHeader].
  Future<void> deleteDraft(String messageIdHeader);

  // Copying mail between accounts and from files (import).

  /// Every message in [folderId].
  Future<FolderIds> allIds(String folderId);

  /// The Message-ID header of each message in [folderId], by id: to skip
  /// mail already copied, before downloading it.
  Future<Map<String, String>> messageIdHeaders(String folderId);

  /// The full source of [ids] in [folderId].
  Future<List<RawMessage>> raw(String folderId, List<String> ids);

  /// Adds [message] to [folderId] with its date and flags.
  Future<void> appendRaw(String folderId, RawMessage message);

  /// Creates a folder called [name] (under [parentId], when given), or
  /// returns the one that already has that name.
  Future<MailFolder> createFolder(String name, {String? parentId});

  Future<void> close();
}
