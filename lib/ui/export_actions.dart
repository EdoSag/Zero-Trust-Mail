import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../attachments/attachment_files.dart';
import '../import/export.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';

/// Saves [folder] of [accountId] as mbox files the user picks a place
/// for, with a progress dialog. Big folders come in parts.
Future<void> exportFolderAsMbox(
  BuildContext context,
  WidgetRef ref, {
  required String accountId,
  required MailFolder folder,
  required String label,
}) async {
  final l = context.l10n;
  final progress = ValueNotifier<(int, int)>((0, 0));
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final files = ref.read(attachmentFilesProvider);
  var cancelled = false;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(l.exportingFolder(label)),
        content: ValueListenableBuilder(
          valueListenable: progress,
          builder: (context, p, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: p.$2 == 0 ? null : p.$1 / p.$2),
              const SizedBox(height: 12),
              Text(l.exportProgress(p.$1, p.$2)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.of(context).pop();
            },
            child: Text(l.cancel),
          ),
        ],
      ),
    ),
  );
  var saved = 0;
  try {
    final backend = await ref.read(mailBackendsProvider).of(accountId);
    final count = await exportFolder(
      backend,
      folder.id,
      onProgress: (done, total) => progress.value = (done, total),
      save: (bytes, part) async {
        if (cancelled) return false;
        final name = part == 1 ? '$label.mbox' : '$label ($part).mbox';
        final ok = await files.save(name, 'application/mbox', bytes);
        if (ok) saved++;
        return ok && !cancelled;
      },
    );
    if (!cancelled) {
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(saved > 0 ? l.exportDone(count) : l.exportNotSaved),
        ),
      );
    }
  } on Object {
    if (!cancelled) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(l.exportFailed)));
    }
  } finally {
    progress.dispose();
  }
}

/// Saves one message, exactly as the server keeps it, as an .eml file.
Future<void> saveMessageAsEml(
  BuildContext context,
  WidgetRef ref, {
  required String accountId,
  required MessageSummary message,
}) async {
  final l = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final backend = await ref.read(mailBackendsProvider).of(accountId);
    final raw = await backend.raw(message.folderId, [message.id]);
    if (raw.isEmpty) throw StateError('gone');
    final name = message.subject.trim().isEmpty
        ? 'message'
        : message.subject.trim();
    await ref
        .read(attachmentFilesProvider)
        .save('$name.eml', 'message/rfc822', raw.first.bytes);
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.exportFailed)));
  }
}
