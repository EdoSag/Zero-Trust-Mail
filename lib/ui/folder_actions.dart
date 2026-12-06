import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../snooze/snooze.dart';
import '../spam/spam_providers.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'compose_page.dart';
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
  final junk = isJunkFolder(ref, folder);
  final snoozed = isSnoozedFolder(ref, folder);
  final canSnooze = messages.any((m) => m.messageIdHeader != null);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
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
            if (snoozed)
              ListTile(
                leading: const Icon(Icons.alarm_off_outlined),
                title: Text(l.unsnooze),
                onTap: () => Navigator.of(ctx).pop('unsnooze'),
              )
            else if (canSnooze)
              ListTile(
                leading: const Icon(Icons.snooze_outlined),
                title: Text(l.snooze),
                onTap: () => Navigator.of(ctx).pop('snooze'),
              ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: Text(l.moveToFolder),
              onTap: () => Navigator.of(ctx).pop('move'),
            ),
            if (junk)
              ListTile(
                leading: const Icon(Icons.move_to_inbox_outlined),
                title: Text(l.notSpam),
                onTap: () => Navigator.of(ctx).pop('notSpam'),
              )
            else
              ListTile(
                leading: const Icon(Icons.report_gmailerrorred_outlined),
                title: Text(l.reportSpam),
                onTap: () => Navigator.of(ctx).pop('spam'),
              ),
          ],
        ),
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
    case 'snooze':
      await snoozeMessages(context, ref, folder, messages);
    case 'unsnooze':
      await notifier.unsnooze(messages);
      if (context.mounted) showSnack(context, l.unsnoozed);
    case 'move':
      await moveToPickedFolder(context, ref, folder, messages);
    case 'spam':
      await reportSpam(context, ref, folder, messages);
    case 'notSpam':
      await markNotSpam(context, ref, folder, messages);
  }
}

/// Asks until when, then snoozes [messages]. True when they went.
Future<bool> snoozeMessages(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  List<MessageSummary> messages,
) async {
  final l = context.l10n;
  final until = await pickSnoozeTime(context);
  if (until == null || !context.mounted) return false;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final when = DateFormat.MMMEd(locale).add_Hm().format(until);
  final ok = await ref
      .read(folderProvider(folder).notifier)
      .snooze(messages, until);
  if (context.mounted) {
    showSnack(context, ok ? l.snoozedUntil(when) : l.snoozeFailed);
  }
  return ok;
}

/// Whether [folder] is the folder snoozed mail waits in.
bool isSnoozedFolder(WidgetRef ref, FolderRef folder) =>
    (ref.read(foldersProvider(folder.accountId)).value ?? const []).any(
      (f) =>
          f.id == folder.folderId &&
          f.role == FolderRole.other &&
          f.name == snoozedFolderName,
    );

/// Whether [folder] is its account's Junk folder.
bool isJunkFolder(WidgetRef ref, FolderRef folder) =>
    (ref.read(foldersProvider(folder.accountId)).value ?? const []).any(
      (f) => f.id == folder.folderId && f.role == FolderRole.junk,
    );

/// Asks, then reports [messages] as spam (to Junk, and learned from),
/// blocking the sender too when the user ticks it. True when reported.
Future<bool> reportSpam(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  List<MessageSummary> messages,
) async {
  final l = context.l10n;
  final senders = {for (final m in messages) m.from.email.toLowerCase()};
  var block = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(l.reportSpamTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.reportSpamBody),
            if (senders.length == 1)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: block,
                onChanged: (v) => setState(() => block = v ?? false),
                title: Text(
                  l.blockSenderCheck(senders.single),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.reportSpam),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  final spam = ref.read(spamProvider.notifier);
  final hasJunk = spam.junkOf(folder.accountId) != null;
  showSnack(context, hasJunk ? l.reportedSpam : l.reportedSpamNoJunk);
  await spam.reportSpam(folder, messages, block: block);
  return hasJunk;
}

/// Moves [messages] out of Junk to the inbox and learns from them.
Future<void> markNotSpam(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  List<MessageSummary> messages,
) async {
  showSnack(context, context.l10n.markedNotSpam);
  await ref.read(spamProvider.notifier).notSpam(folder, messages);
}
