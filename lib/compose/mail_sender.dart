import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  /// Sends [message] from [accountId], with [forwarded] fetched from the
  /// server first. Throws [MailException] when anything fails; nothing is
  /// sent in that case.
  Future<void> send(
    String accountId,
    OutgoingMessage message, {
    List<ForwardedAttachment> forwarded = const [],
  }) async {
    final backends = _ref.read(mailBackendsProvider);
    final carried = <OutgoingAttachment>[];
    for (final f in forwarded) {
      final source = await backends.of(f.accountId);
      final bytes = await source.attachment(
        f.folderId,
        f.messageId,
        f.info.partId,
      );
      carried.add(
        OutgoingAttachment(
          fileName: f.info.fileName,
          mimeType: f.info.mimeType,
          bytes: bytes,
        ),
      );
    }
    final backend = await backends.of(accountId);
    await backend.send(
      carried.isEmpty
          ? message
          : OutgoingMessage(
              from: message.from,
              to: message.to,
              cc: message.cc,
              bcc: message.bcc,
              subject: message.subject,
              text: message.text,
              html: message.html,
              inReplyTo: message.inReplyTo,
              references: message.references,
              attachments: [...carried, ...message.attachments],
            ),
    );
    // The Sent folder shows the new message next time it is opened.
    final folders = _ref.read(foldersProvider(accountId)).value ?? const [];
    for (final f in folders) {
      if (f.role == FolderRole.sent) {
        _ref.invalidate(folderProvider(FolderRef(accountId, f.id)));
      }
    }
  }
}
