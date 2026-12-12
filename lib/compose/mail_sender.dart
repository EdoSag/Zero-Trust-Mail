import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'draft.dart';

/// Most servers refuse a message over about 25 MB; attachments grow by a
/// third when encoded, so the limit on the files themselves is lower.
const maxAttachmentBytes = 18 * 1024 * 1024;

final mailSenderProvider = Provider<MailSender>((ref) => MailSender(ref));

class MailSender {
  MailSender(this._ref);
  final Ref _ref;

  /// A new Message-ID for a message from [email].
  static String newMessageId(String email) {
    final at = email.lastIndexOf('@');
    final host = at < 0 ? 'zerotrust.bz' : email.substring(at + 1);
    return '<${const Uuid().v4()}@$host>';
  }

  Future<OutgoingMessage> withForwarded(
    OutgoingMessage message,
    List<ForwardedAttachment> forwarded,
  ) async {
    if (forwarded.isEmpty) return message;
    final backends = _ref.read(mailBackendsProvider);
    final carried = <OutgoingAttachment>[];
    for (final f in forwarded) {
      // From an encrypted mail, the file is already open on the phone.
      final bytes =
          f.info.data ??
          await (await backends.of(
            f.accountId,
          )).attachment(f.folderId, f.messageId, f.info.partId);
      carried.add(
        OutgoingAttachment(
          fileName: f.info.fileName,
          mimeType: f.info.mimeType,
          bytes: bytes,
        ),
      );
    }
    return message.withAttachments(carried);
  }

  /// Sends [message] from [accountId], with [forwarded] fetched from the
  /// server first. Throws [MailException] when anything fails; nothing is
  /// sent in that case.
  Future<void> send(
    String accountId,
    OutgoingMessage message, {
    List<ForwardedAttachment> forwarded = const [],
  }) async {
    final backend = await _ref.read(mailBackendsProvider).of(accountId);
    await backend.send(await withForwarded(message, forwarded));
    _refresh(accountId, {FolderRole.sent});
  }

  /// Saves [message] to the Drafts folder of [accountId], replacing the
  /// earlier version with the same Message-ID.
  Future<void> saveDraft(String accountId, OutgoingMessage message) async {
    final backend = await _ref.read(mailBackendsProvider).of(accountId);
    await backend.saveDraft(message);
    _refresh(accountId, {FolderRole.drafts});
  }

  Future<void> deleteDraft(String accountId, String draftId) async {
    final backend = await _ref.read(mailBackendsProvider).of(accountId);
    await backend.deleteDraft(draftId);
    _refresh(accountId, {FolderRole.drafts});
  }

  /// Sent of [accountId] shows a message sent from the outbox.
  void sentFrom(String accountId) => _refresh(accountId, {FolderRole.sent});

  /// Those folders show the change next time they are opened.
  void _refresh(String accountId, Set<FolderRole> roles) {
    final folders = _ref.read(foldersProvider(accountId)).value ?? const [];
    for (final f in folders) {
      if (roles.contains(f.role)) {
        _ref.invalidate(folderProvider(FolderRef(accountId, f.id)));
      }
    }
    // A Drafts folder made by the first save appears in the menu.
    if (roles.contains(FolderRole.drafts) &&
        !folders.any((f) => f.role == FolderRole.drafts)) {
      _ref.invalidate(foldersProvider(accountId));
    }
  }
}
