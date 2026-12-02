import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../accounts/mail_account.dart';
import '../import/import_files.dart';
import '../import/importer.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'mailbox_page.dart' show folderLabel;

/// Folders copied unless the user unticks them: everything people keep.
/// "All mail" stays in: Gmail's archived mail is only there (the import
/// takes just what no other folder had). Spam and trash aren't worth it.
bool importedByDefault(MailFolder f) =>
    f.role != FolderRole.junk && f.role != FolderRole.trash;

/// Moves mail in: from another account (Gmail and others) or from files
/// (Google Takeout `.mbox`, `.eml`).
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  String? _targetId;
  String? _sourceId;
  Set<String>? _picked;

  MailAccount? _pick(List<MailAccount> list, String? id) =>
      list.where((a) => a.id == id).firstOrNull ?? list.firstOrNull;

  /// The encrypted @ztmail.me mailbox, when there is one: where mail is
  /// usually moved to.
  MailAccount? _defaultTarget(List<MailAccount> accounts) =>
      accounts
          .where((a) => a.email.toLowerCase().endsWith('@ztmail.me'))
          .firstOrNull ??
      accounts.firstOrNull;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final status = ref.watch(importProvider);
    final busy = status?.running ?? false;
    final target = _pick(accounts, _targetId ?? _defaultTarget(accounts)?.id);
    final sources = [
      for (final a in accounts)
        if (a.id != target?.id) a,
    ];
    final source = _pick(sources, _sourceId);

    return Scaffold(
      appBar: AppBar(title: Text(l.importMail)),
      body: Column(
        children: [
          // Stays in view while the options below scroll.
          if (status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _StatusCard(status: status),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (target != null)
                  DropdownButtonFormField<String>(
                    key: const Key('import-target'),
                    initialValue: target.id,
                    decoration: InputDecoration(labelText: l.importInto),
                    items: [
                      for (final a in accounts)
                        DropdownMenuItem(
                          value: a.id,
                          child: Text(a.email, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (id) => setState(() {
                            _targetId = id;
                            _sourceId = null;
                            _picked = null;
                          }),
                  ),
                const SizedBox(height: 24),
                Text(l.importFromAccount, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (source == null || target == null)
                  Text(l.importNeedTwo)
                else ...[
                  DropdownButtonFormField<String>(
                    key: const Key('import-source'),
                    initialValue: source.id,
                    decoration: InputDecoration(labelText: l.fromLabel),
                    items: [
                      for (final a in sources)
                        DropdownMenuItem(
                          value: a.id,
                          child: Text(a.email, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (id) => setState(() {
                            _sourceId = id;
                            _picked = null;
                          }),
                  ),
                  const SizedBox(height: 8),
                  ..._folders(context, source, target, busy),
                ],
                const SizedBox(height: 8),
                Text(l.importOutlook, style: theme.textTheme.bodySmall),
                const Divider(height: 40),
                Text(l.importFromFile, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(l.importFileHint(l.importedFolder)),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.upload_file),
                    label: Text(l.importChooseFiles),
                    onPressed: busy || target == null
                        ? null
                        : () => _importFiles(target),
                  ),
                ),
                const SizedBox(height: 24),
                Text(l.importKeepOpen, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _folders(
    BuildContext context,
    MailAccount source,
    MailAccount target,
    bool busy,
  ) {
    final l = context.l10n;
    final folders = ref.watch(foldersProvider(source.id));
    return switch (folders) {
      AsyncData(:final value) => () {
        final picked = _picked ??= {
          for (final f in value)
            if (importedByDefault(f)) f.id,
        };
        return [
          for (final f in value)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: picked.contains(f.id),
              title: Text(folderLabel(l, f), overflow: TextOverflow.ellipsis),
              onChanged: busy
                  ? null
                  : (on) => setState(() {
                      on! ? picked.add(f.id) : picked.remove(f.id);
                    }),
            ),
          Text(
            l.importFoldersHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              icon: const Icon(Icons.move_to_inbox_outlined),
              label: Text(l.importStart),
              onPressed: busy
                  ? null
                  : () {
                      final chosen = [
                        for (final f in value)
                          if (picked.contains(f.id)) f,
                      ];
                      if (chosen.isEmpty) {
                        showSnack(context, l.importNoFolders);
                        return;
                      }
                      ref
                          .read(importProvider.notifier)
                          .start(AccountImport(source.id, chosen), target.id);
                    },
            ),
          ),
        ];
      }(),
      AsyncError() => [
        Text(l.failureServer),
        TextButton(
          onPressed: () => ref.invalidate(foldersProvider(source.id)),
          child: Text(l.tryAgain),
        ),
      ],
      _ => [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    };
  }

  Future<void> _importFiles(MailAccount target) async {
    final l = context.l10n;
    List<ImportFile> files;
    try {
      files = await ref.read(importFilePickerProvider)();
    } catch (_) {
      if (mounted) showSnack(context, l.attachFailed);
      return;
    }
    if (files.isEmpty || !mounted) return;
    await ref
        .read(importProvider.notifier)
        .start(FileImport(files, folderName: l.importedFolder), target.id);
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.status});
  final ImportStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final title = switch (status.phase) {
      ImportPhase.preparing => l.importPreparing,
      ImportPhase.copying => l.importRunning,
      ImportPhase.paused => l.importPaused,
      ImportPhase.done => l.importDone,
      ImportPhase.failed => l.importFailed,
    };
    final reason = status.phase != ImportPhase.failed
        ? null
        : switch (status.failure) {
            MailFailure.offline => l.importFailOffline,
            MailFailure.signIn => l.importFailSignIn,
            MailFailure.certificate => l.importFailCertificate,
            _ => l.importFailServer(status.detail),
          };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            if (status.running && status.current.isNotEmpty)
              Text(status.current, overflow: TextOverflow.ellipsis),
            if (reason != null) Text(reason),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: status.phase == ImportPhase.done
                  ? 1
                  : status.running && status.phase == ImportPhase.preparing
                  ? null
                  : status.fraction ?? 0,
            ),
            const SizedBox(height: 8),
            Text(
              l.importCounts(
                '${status.copied}',
                '${status.skipped}',
                '${status.failed}',
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: status.running
                  ? TextButton(
                      onPressed: () =>
                          ref.read(importProvider.notifier).pause(),
                      child: Text(l.importPause),
                    )
                  : TextButton(
                      onPressed: () =>
                          ref.read(importProvider.notifier).clear(),
                      child: Text(l.importClose),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
