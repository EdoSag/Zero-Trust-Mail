import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'folder_actions.dart';
import 'mailbox_page.dart';
import 'message_page.dart';

/// The folders a search asks the server about: the one open now, and the
/// account's "All mail" folder (Gmail) when it has one.
List<String> searchFolders(List<MailFolder> folders, String current) {
  final all = folderWithRole(folders, FolderRole.all)?.id;
  return [current, if (all != null && all != current) all];
}

/// One row per message: the same message in two folders (Inbox and Gmail's
/// All mail) is shown once, from the first folder it was found in.
List<MessageSummary> mergeResults(Iterable<MessageSummary> found) {
  final seen = <String>{};
  final rows = <MessageSummary>[];
  for (final m in found) {
    final key = m.messageIdHeader ?? '${m.folderId}\u0000${m.id}';
    if (seen.add(key)) rows.add(m);
  }
  rows.sort((a, b) => b.date.compareTo(a.date));
  return rows;
}

/// Searches one account: mail saved on the phone at once (works offline),
/// then the server, which also looks inside the text.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({
    super.key,
    required this.accountId,
    required this.folderId,
  });

  final String accountId;

  /// The folder open when the search started; the server searches it.
  final String folderId;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _text = TextEditingController();
  List<MessageSummary> _rows = const [];
  bool _searching = false;
  bool _serverFailed = false;
  bool _done = false;

  /// Bumped by each search, so a slow answer to an older one is dropped.
  int _run = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final run = ++_run;
    final q = query.trim();
    if (q.isEmpty) {
      setState(() {
        _rows = const [];
        _done = false;
        _searching = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _serverFailed = false;
    });
    final local = await ref.read(mailCacheProvider).search(widget.accountId, q);
    if (!mounted || run != _run) return;
    setState(() => _rows = mergeResults(local));
    final server = <MessageSummary>[];
    var failed = false;
    try {
      final backend = await ref.read(mailBackendsProvider).of(widget.accountId);
      final folders =
          ref.read(foldersProvider(widget.accountId)).value ?? const [];
      // The open folder first: a message in both it and All mail keeps
      // its copy here, so Archive and the rest still apply to it.
      for (final f in searchFolders(folders, widget.folderId)) {
        server.addAll(await backend.search(f, q));
      }
    } catch (_) {
      failed = true;
    }
    final found = [...server, ...local];
    if (!mounted || run != _run) return;
    setState(() {
      // Server rows first: their folder and flags are the newest.
      _rows = mergeResults(found);
      _serverFailed = failed;
      _searching = false;
      _done = true;
    });
  }

  /// Searches again after the user changed something from a result.
  void _again() {
    if (mounted && _done) _search(_text.text);
  }

  Future<void> _openRow(MessageSummary m) async {
    final folder = FolderRef(widget.accountId, m.folderId);
    final folders =
        ref.read(foldersProvider(widget.accountId)).value ?? const [];
    final role = folders.where((f) => f.id == m.folderId).firstOrNull?.role;
    if (role == FolderRole.drafts) {
      await openDraft(context, ref, folder, m);
      _again();
      return;
    }
    final targets = moveTargets(folders, m.folderId);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MessagePage(
          folder: folder,
          message: m,
          archiveTo: targets.archive,
          trashTo: targets.trash,
        ),
      ),
    );
    _again();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final folders =
        ref.watch(foldersProvider(widget.accountId)).value ?? const [];
    String? folderName(String id) {
      final f = folders.where((f) => f.id == id).firstOrNull;
      return f == null ? null : folderLabel(l, f);
    }

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _text,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l.searchHint,
            border: InputBorder.none,
          ),
          onSubmitted: _search,
        ),
        actions: [
          IconButton(
            tooltip: l.search,
            icon: const Icon(Icons.search),
            onPressed: () => _search(_text.text),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (_searching)
            const LinearProgressIndicator(minHeight: 2)
          else
            const SizedBox(height: 2),
          if (_serverFailed)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.searchSavedOnly, style: theme.textTheme.bodySmall),
            ),
          if (_done && _rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(48),
              child: Text(l.searchNoResults, textAlign: TextAlign.center),
            ),
          for (final m in _rows)
            MessageTile(
              key: ValueKey('${m.folderId}\u0000${m.id}'),
              message: m,
              note: folderName(m.folderId),
              onTap: () => _openRow(m),
              onLongPress: () async {
                await showRowActions(
                  context,
                  ref,
                  FolderRef(widget.accountId, m.folderId),
                  [m],
                );
                _again();
              },
            ),
        ],
      ),
    );
  }
}
