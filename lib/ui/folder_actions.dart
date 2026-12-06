import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'mailbox_page.dart';

/// Lets the user pick a folder of [accountId] other than [current].
/// Null when the sheet is closed without a choice.
Future<MailFolder?> pickFolder(
  BuildContext context,
  WidgetRef ref,
  String accountId, {
  required String current,
}) {
  final l = context.l10n;
  return showModalBottomSheet<MailFolder>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final folders = ref.watch(foldersProvider(accountId));
        final list = [
          for (final f in folders.value ?? const <MailFolder>[])
            // Drafts only hold the user's own unsent mail.
            if (f.id != current && f.role != FolderRole.drafts) f,
        ];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    l.moveToFolder,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                if (folders.isLoading && list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final f in list)
                        ListTile(
                          leading: Icon(folderIcon(f.role)),
                          title: Text(
                            folderLabel(l, f),
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.of(ctx).pop(f),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Asks for a folder and moves [messages] there. True when they moved.
Future<bool> moveToPickedFolder(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  List<MessageSummary> messages,
) async {
  final l = context.l10n;
  final target = await pickFolder(
    context,
    ref,
    folder.accountId,
    current: folder.folderId,
  );
  if (target == null || !context.mounted) return false;
  final label = folderLabel(l, target);
  final notifier = ref.read(folderProvider(folder).notifier);
  showSnack(context, l.movedTo(label));
  for (final m in messages) {
    await notifier.moveOrDelete(m, target.id);
  }
  return true;
}

/// The long-press menu of a message row: read, star, move. With a
/// conversation, [messages] holds all of it, newest first.
Future<void> showRowActions(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  List<MessageSummary> messages,
) async {
  final l = context.l10n;
  final notifier = ref.read(folderProvider(folder).notifier);
  final message = messages.first;
  final seen = messages.every((m) => m.seen);
  final flagged = messages.any((m) => m.flagged);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(
              seen
                  ? Icons.mark_email_unread_outlined
                  : Icons.mark_email_read_outlined,
            ),
            title: Text(seen ? l.markUnread : l.markRead),
            onTap: () => Navigator.of(ctx).pop('seen'),
          ),
          ListTile(
            leading: Icon(flagged ? Icons.star : Icons.star_border),
            title: Text(flagged ? l.unstar : l.star),
            onTap: () => Navigator.of(ctx).pop('star'),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_move_outlined),
            title: Text(l.moveToFolder),
            onTap: () => Navigator.of(ctx).pop('move'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'seen':
      // Unread again means the newest one, like opening it would read it.
      await notifier.setSeen(seen ? [message] : messages, !seen);
    case 'star':
      // The star goes on the newest message, and off every one.
      if (flagged) {
        for (final m in messages.where((m) => m.flagged)) {
          await notifier.setFlagged(m, false);
        }
      } else {
        await notifier.setFlagged(message, true);
      }
    case 'move':
      await moveToPickedFolder(context, ref, folder, messages);
  }
}
