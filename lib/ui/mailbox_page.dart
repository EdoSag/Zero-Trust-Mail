import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../widget/launch.dart';
import '../accounts/mail_account.dart';
import '../app/mail_prefs.dart';
import '../l10n/l10n.dart';
import '../outbox/outbox_providers.dart';
import '../protocol/mail_backend.dart';
import '../snooze/snooze.dart';
import '../sync/conversations.dart';
import '../sync/mail_service.dart';
import 'account_page.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'compose_page.dart';
import 'conversation_page.dart';
import 'export_actions.dart';
import 'folder_actions.dart';
import 'html_text.dart';
import '../compose/draft.dart';
import 'import_page.dart';
import '../import/importer.dart';
import 'message_page.dart';
import 'outbox_page.dart';
import 'search_page.dart';
import 'settings_page.dart';

/// Where Archive and Delete move a message from [current].
({String? archive, String? trash}) moveTargets(
  List<MailFolder> folders,
  String current,
) {
  final archive =
      folderWithRole(folders, FolderRole.archive) ??
      folderWithRole(folders, FolderRole.all);
  final trash = folderWithRole(folders, FolderRole.trash);
  return (
    archive: archive == null || archive.id == current ? null : archive.id,
    // In Trash itself (or with no Trash), Delete deletes for good.
    trash: trash == null || trash.id == current ? null : trash.id,
  );
}

String folderLabel(AppL10n l, MailFolder folder) => switch (folder.role) {
  FolderRole.inbox => l.inbox,
  FolderRole.drafts => l.drafts,
  FolderRole.sent => l.sent,
  FolderRole.archive => l.archive,
  FolderRole.all => l.allMail,
  FolderRole.junk => l.junk,
  FolderRole.trash => l.trash,
  FolderRole.other => folder.name,
};

IconData folderIcon(FolderRole role) => switch (role) {
  FolderRole.inbox => Icons.inbox_outlined,
  FolderRole.drafts => Icons.drafts_outlined,
  FolderRole.sent => Icons.send_outlined,
  FolderRole.archive => Icons.archive_outlined,
  FolderRole.all => Icons.all_inbox_outlined,
  FolderRole.junk => Icons.report_gmailerrorred_outlined,
  FolderRole.trash => Icons.delete_outline,
  FolderRole.other => Icons.folder_outlined,
};

/// Time today, "Yesterday", the day this year, or the full date.
String listDate(BuildContext context, DateTime date, {DateTime? now}) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final local = date.toLocal();
  final today = now ?? DateTime.now();
  final day = DateTime(local.year, local.month, local.day);
  final todayDay = DateTime(today.year, today.month, today.day);
  final days = todayDay.difference(day).inDays;
  if (days == 0) return DateFormat.Hm(locale).format(local);
  if (days == 1) return context.l10n.yesterday;
  if (local.year == today.year) return DateFormat.MMMd(locale).format(local);
  return DateFormat.yMMMd(locale).format(local);
}

/// The message list of one folder, with the folders and accounts in the
/// side menu.
class MailboxPage extends ConsumerStatefulWidget {
  const MailboxPage({super.key, required this.accounts});
  final List<MailAccount> accounts;

  @override
  ConsumerState<MailboxPage> createState() => _MailboxPageState();
}

class _MailboxPageState extends ConsumerState<MailboxPage> {
  String? _accountId;
  String? _folderId;

  /// Showing every account's inbox together.
  bool _all = false;

  MailAccount get _account => widget.accounts.firstWhere(
    (a) => a.id == _accountId,
    orElse: () => widget.accounts.first,
  );

  @override
  void initState() {
    super.initState();
    // A link or widget tap that came while the app was locked or starting.
    WidgetsBinding.instance.addPostFrameCallback((_) => _launched());
  }

  /// Does what Android opened the app for: a mailto: link starts a new
  /// message from the account shown, a widget row shows that inbox.
  Future<void> _launched() async {
    if (!mounted) return;
    final request = ref.read(launchRequestsProvider.notifier).take();
    switch (request) {
      case null:
        return;
      case InboxRequest(:final accountId):
        Navigator.of(context).popUntil((r) => r.isFirst);
        if (accountId != null &&
            widget.accounts.any((a) => a.id == accountId)) {
          _open(accountId, null);
        }
      case ComposeRequest(:final draft):
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ComposePage(accountId: _account.id, draft: draft),
          ),
        );
    }
  }

  void _open(String accountId, String? folderId) {
    setState(() {
      _all = false;
      _accountId = accountId;
      _folderId = folderId;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(launchRequestsProvider, (_, next) {
      if (next != null) _launched();
    });
    final l = context.l10n;
    final account = _account;
    final folders = ref.watch(foldersProvider(account.id)).value ?? const [];
    final inboxId = folderWithRole(folders, FolderRole.inbox)?.id ?? 'INBOX';
    final folderId = _accountId == account.id && _folderId != null
        ? _folderId!
        : inboxId;
    final folder =
        folders.where((f) => f.id == folderId).firstOrNull ??
        MailFolder(id: folderId, name: folderId, role: FolderRole.inbox);
    final targets = moveTargets(folders, folderId);
    final all = _all && widget.accounts.length > 1;
    return Scaffold(
      appBar: AppBar(
        title: all
            ? Text(l.allInboxes)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(folderLabel(l, folder)),
                  if (widget.accounts.length > 1)
                    Text(
                      account.label,
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
        actions: [
          if (!all)
            IconButton(
              tooltip: l.search,
              icon: const Icon(Icons.search),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      SearchPage(accountId: account.id, folderId: folderId),
                ),
              ),
            ),
          if (!all)
            PopupMenuButton<String>(
              key: const Key('mailbox-menu'),
              onSelected: (choice) {
                if (choice == 'export') {
                  exportFolderAsMbox(
                    context,
                    ref,
                    accountId: account.id,
                    folder: folder,
                    label: folderLabel(l, folder),
                  );
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: 'export', child: Text(l.exportFolder)),
              ],
            ),
        ],
      ),
      drawer: _MailDrawer(
        accounts: widget.accounts,
        current: FolderRef(account.id, folderId),
        allSelected: all,
        onOpenAll: () {
          Navigator.of(context).pop();
          setState(() => _all = true);
        },
        onOpen: (accountId, folderId) {
          Navigator.of(context).pop();
          _open(accountId, folderId);
        },
      ),
      body: all
          ? _UnifiedInbox(accounts: widget.accounts)
          : _MessageList(
              key: ValueKey('${account.id}\u0000$folderId'),
              account: account,
              folder: FolderRef(account.id, folderId),
              archiveTo: targets.archive,
              trashTo: targets.trash,
              isDrafts: folder.role == FolderRole.drafts,
            ),
      floatingActionButton: FloatingActionButton(
        tooltip: l.newMessage,
        onPressed: () async {
          // Compose tells about the send itself (with Undo).
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ComposePage(accountId: account.id),
            ),
          );
        },
        child: const Icon(Icons.edit_outlined),
      ),
    );
  }
}

class _MailDrawer extends ConsumerWidget {
  const _MailDrawer({
    required this.accounts,
    required this.current,
    required this.onOpen,
    required this.onOpenAll,
    this.allSelected = false,
  });

  final List<MailAccount> accounts;
  final FolderRef current;
  final void Function(String accountId, String? folderId) onOpen;
  final VoidCallback onOpenAll;
  final bool allSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            if (accounts.length > 1) ...[
              ListTile(
                leading: const Icon(Icons.all_inbox_outlined),
                title: Text(l.allInboxes),
                selected: allSelected,
                onTap: onOpenAll,
              ),
              const Divider(),
            ],
            for (final account in accounts) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  account.label,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (account.id == current.accountId)
                ..._folderTiles(context, ref, account)
              else
                ListTile(
                  leading: const Icon(Icons.inbox_outlined),
                  title: Text(l.inbox),
                  onTap: () => onOpen(account.id, null),
                ),
              const Divider(),
            ],
            if (ref.watch(outboxProvider).value case final waiting?
                when waiting.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.outbox_outlined),
                title: Text(l.outbox),
                trailing: Text('${waiting.length}'),
                onTap: () {
                  Navigator.of(context)
                    ..pop()
                    ..push(
                      MaterialPageRoute<void>(
                        builder: (_) => const OutboxPage(),
                      ),
                    );
                },
              ),
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: Text(l.accounts),
              onTap: () {
                Navigator.of(context)
                  ..pop()
                  ..push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AccountsPage(),
                    ),
                  );
              },
            ),
            _ImportTile(),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: Text(l.settings),
              onTap: () {
                Navigator.of(context)
                  ..pop()
                  ..push(
                    MaterialPageRoute<void>(
                      builder: (_) => const MailSettingsPage(),
                    ),
                  );
              },
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _folderTiles(
    BuildContext context,
    WidgetRef ref,
    MailAccount account,
  ) {
    final l = context.l10n;
    final folders = ref.watch(foldersProvider(account.id));
    final list = folders.value;
    if (list == null) {
      return [
        if (folders.isLoading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: LinearProgressIndicator(),
          )
        else
          ListTile(
            leading: const Icon(Icons.inbox_outlined),
            title: Text(l.inbox),
            selected: true,
            onTap: () => onOpen(account.id, null),
          ),
      ];
    }
    return [
      for (final f in list)
        ListTile(
          leading: Icon(folderIcon(f.role)),
          title: Text(folderLabel(l, f), overflow: TextOverflow.ellipsis),
          trailing: f.unread > 0 ? Text('${f.unread}') : null,
          selected: !allSelected && f.id == current.folderId,
          onTap: () => onOpen(account.id, f.id),
        ),
    ];
  }
}

class _MessageList extends ConsumerWidget {
  const _MessageList({
    super.key,
    required this.account,
    required this.folder,
    required this.archiveTo,
    required this.trashTo,
    this.isDrafts = false,
  });

  final MailAccount account;
  final FolderRef folder;
  final String? archiveTo;
  final String? trashTo;

  /// Drafts open in the compose screen, to keep writing.
  final bool isDrafts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final view = ref.watch(folderProvider(folder));
    final notifier = ref.read(folderProvider(folder).notifier);
    final pinned = view.back;
    final pinnedIds = {for (final m in pinned) m.id};
    final messages = [
      for (final m in view.messages)
        if (!pinnedIds.contains(m.id)) m,
    ];

    Widget? banner;
    if (view.failure case final failure?) {
      banner = _FailureBanner(
        failure: failure,
        onTap: failure == MailFailure.signIn
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AccountPage(account: account),
                ),
              )
            : null,
      );
    }

    if (messages.isEmpty && pinned.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ?banner,
            if (view.loading && !view.loaded)
              Padding(
                padding: const EdgeInsets.all(48),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(l.loadingMail, textAlign: TextAlign.center),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(48),
                child: Text(l.noMessages, textAlign: TextAlign.center),
              ),
          ],
        ),
      );
    }

    final grouped = ref.watch(mailPrefsProvider).value?.conversations ?? true;
    final rows = grouped && !isDrafts
        ? groupConversations(messages)
        : [
            for (final m in messages) Conversation(conversationKey(m), [m]),
          ];
    final showOlder = view.mayHaveOlder && !view.noOlder;
    // In the Snoozed folder, each row says until when.
    final snoozes = isSnoozedFolder(ref, folder)
        ? {
            for (final s
                in ref.watch(snoozesProvider).value ?? const <Snooze>[])
              if (s.accountId == folder.accountId && s.back == null)
                s.messageIdHeader: s.until,
          }
        : const <String, DateTime>{};
    final locale = Localizations.localeOf(context).toLanguageTag();
    final untilFormat = DateFormat.MMMEd(locale).add_Hm();
    String? noteOf(Conversation c) {
      final until = snoozes[c.latest.messageIdHeader];
      return until == null ? null : l.snoozedNote(untilFormat.format(until));
    }

    final top = pinned.isEmpty ? 0 : pinned.length + 2;
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView.builder(
        // Pull to refresh works even when the rows fit on the screen.
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: top + rows.length + 1 + (showOlder ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == 0) {
            return banner ??
                (view.loading
                    ? const LinearProgressIndicator(minHeight: 2)
                    : const SizedBox(height: 2));
          }
          if (i <= top) {
            if (i == 1 || i == top) {
              return i == 1
                  ? Padding(
                      key: const Key('back-from-snooze'),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        l.backFromSnooze,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    )
                  : const Divider(height: 16);
            }
            final m = pinned[i - 2];
            return conversationRow(
              context,
              ref,
              folder: folder,
              conversation: Conversation('b:${m.id}', [m]),
              archiveTo: archiveTo,
              trashTo: trashTo,
              generation: view.restored,
            );
          }
          final index = i - 1 - top;
          if (index == rows.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: view.loadingOlder
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: notifier.loadOlder,
                        child: Text(l.loadOlder),
                      ),
              ),
            );
          }
          return conversationRow(
            context,
            ref,
            folder: folder,
            conversation: rows[index],
            archiveTo: archiveTo,
            trashTo: trashTo,
            generation: view.restored,
            isDrafts: isDrafts,
            note: noteOf(rows[index]),
          );
        },
      ),
    );
  }
}

/// One row of a message list: a message, or a conversation of several,
/// with swipes, long press and opening.
Widget conversationRow(
  BuildContext context,
  WidgetRef ref, {
  required FolderRef folder,
  required Conversation conversation,
  required String? archiveTo,
  required String? trashTo,
  required int generation,
  bool isDrafts = false,
  String? note,
}) {
  final c = conversation;
  final m = c.latest;
  return _SwipeToMove(
    key: ValueKey(
      '${folder.accountId}\u0000${folder.folderId}\u0000${m.id}\u0000$generation',
    ),
    messages: c.messages,
    folder: folder,
    archiveTo: archiveTo,
    trashTo: trashTo,
    generation: generation,
    child: MessageTile(
      message: c.row,
      count: c.count,
      note: note,
      onLongPress: () => showRowActions(context, ref, folder, c.messages),
      onTap: isDrafts
          ? () => openDraft(context, ref, folder, m)
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    // A lone message that was answered, or answers another,
                    // may have its other half in Sent.
                    c.count == 1 && !m.answered && m.references.isEmpty
                    ? MessagePage(
                        folder: folder,
                        message: m,
                        archiveTo: archiveTo,
                        trashTo: trashTo,
                      )
                    : ConversationPage(
                        folder: folder,
                        conversationKey: c.key,
                        archiveTo: archiveTo,
                        trashTo: trashTo,
                      ),
              ),
            ),
    ),
  );
}

class _UnifiedInbox extends ConsumerWidget {
  const _UnifiedInbox({required this.accounts});
  final List<MailAccount> accounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final rows =
        <
          ({
            MailAccount account,
            FolderRef folder,
            Conversation conversation,
            ({String? archive, String? trash}) targets,
            int generation,
          })
        >[];
    final inboxes = <FolderRef>[];
    final grouped = ref.watch(mailPrefsProvider).value?.conversations ?? true;
    var loading = false;
    var loaded = false;
    var older = false;
    var loadingOlder = false;
    ({MailAccount account, MailFailure failure})? failed;
    for (final account in accounts) {
      final folders = ref.watch(foldersProvider(account.id)).value ?? const [];
      final inbox = folderWithRole(folders, FolderRole.inbox)?.id ?? 'INBOX';
      final folder = FolderRef(account.id, inbox);
      inboxes.add(folder);
      final view = ref.watch(folderProvider(folder));
      final targets = moveTargets(folders, inbox);
      loading |= view.loading;
      loaded |= view.loaded;
      older |= view.mayHaveOlder && !view.noOlder;
      loadingOlder |= view.loadingOlder;
      if (view.failure case final f? when failed == null) {
        failed = (account: account, failure: f);
      }
      final conversations = grouped
          ? groupConversations(view.messages)
          : [
              for (final m in view.messages)
                Conversation(conversationKey(m), [m]),
            ];
      for (final c in conversations) {
        rows.add((
          account: account,
          folder: folder,
          conversation: c,
          targets: targets,
          generation: view.restored,
        ));
      }
    }
    rows.sort(
      (a, b) =>
          b.conversation.latest.date.compareTo(a.conversation.latest.date),
    );

    Future<void> refreshAll() => Future.wait([
      for (final f in inboxes) ref.read(folderProvider(f).notifier).refresh(),
    ]);

    Widget? banner;
    if (failed case final f?) {
      banner = _FailureBanner(
        failure: f.failure,
        account: f.account.label,
        onTap: f.failure == MailFailure.signIn
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AccountPage(account: f.account),
                ),
              )
            : null,
      );
    }

    if (rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ?banner,
            Padding(
              padding: const EdgeInsets.all(48),
              child: loading && !loaded
                  ? const Center(child: CircularProgressIndicator())
                  : Text(l.noMessages, textAlign: TextAlign.center),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: refreshAll,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: rows.length + 1 + (older ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == 0) {
            return banner ??
                (loading
                    ? const LinearProgressIndicator(minHeight: 2)
                    : const SizedBox(height: 2));
          }
          final index = i - 1;
          if (index == rows.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: loadingOlder
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: () {
                          for (final f in inboxes) {
                            ref.read(folderProvider(f).notifier).loadOlder();
                          }
                        },
                        child: Text(l.loadOlder),
                      ),
              ),
            );
          }
          final r = rows[index];
          return conversationRow(
            context,
            ref,
            folder: r.folder,
            conversation: r.conversation,
            archiveTo: r.targets.archive,
            trashTo: r.targets.trash,
            generation: r.generation,
            note: r.account.label,
          );
        },
      ),
    );
  }
}

class _FailureBanner extends StatelessWidget {
  const _FailureBanner({required this.failure, this.onTap, this.account});
  final MailFailure failure;
  final VoidCallback? onTap;

  /// Which account failed, in the list of all inboxes.
  final String? account;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final (icon, text) = switch (failure) {
      MailFailure.offline => (Icons.cloud_off_outlined, l.failureOffline),
      MailFailure.signIn => (Icons.key_off_outlined, l.failureSignIn),
      MailFailure.certificate => (Icons.gpp_bad_outlined, l.failureCertificate),
      MailFailure.server => (Icons.error_outline, l.failureServer),
    };
    final serious = failure != MailFailure.offline;
    return Material(
      color: serious ? scheme.errorContainer : scheme.surfaceContainerHighest,
      child: ListTile(
        leading: Icon(
          icon,
          color: serious ? scheme.onErrorContainer : scheme.onSurfaceVariant,
        ),
        title: Text(
          text,
          style: TextStyle(
            color: serious ? scheme.onErrorContainer : scheme.onSurfaceVariant,
          ),
        ),
        subtitle: account == null
            ? null
            : Text(
                account!,
                style: TextStyle(
                  color: serious
                      ? scheme.onErrorContainer
                      : scheme.onSurfaceVariant,
                ),
              ),
        onTap: onTap,
      ),
    );
  }
}

/// Swipe toward the end to archive, toward the start to delete.
class _SwipeToMove extends ConsumerWidget {
  const _SwipeToMove({
    super.key,
    required this.messages,
    required this.folder,
    required this.archiveTo,
    required this.trashTo,
    required this.generation,
    required this.child,
  });

  /// The row's messages: one, or a whole conversation.
  final List<MessageSummary> messages;
  final FolderRef folder;
  final String? archiveTo;
  final String? trashTo;
  final int generation;
  final Widget child;

  Future<void> _moveAll(FolderNotifier notifier, String? to) async {
    for (final m in messages) {
      await notifier.moveOrDelete(m, to);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final canArchive = archiveTo != null;
    Widget background(IconData icon, String label, Color color, bool start) =>
        ColoredBox(
          color: color,
          child: Align(
            alignment: start
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: scheme.onPrimary),
                  const SizedBox(width: 8),
                  Text(label, style: TextStyle(color: scheme.onPrimary)),
                ],
              ),
            ),
          ),
        );
    return Dismissible(
      key: ValueKey(
        'swipe\u0000${folder.folderId}\u0000${messages.first.id}\u0000$generation',
      ),
      direction: canArchive
          ? DismissDirection.horizontal
          : DismissDirection.endToStart,
      background: canArchive
          ? background(
              Icons.archive_outlined,
              l.archiveAction,
              scheme.primary,
              true,
            )
          : const SizedBox.shrink(),
      secondaryBackground: background(
        Icons.delete_outline,
        trashTo == null ? l.deleteForever : l.deleteAction,
        scheme.error,
        false,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.endToStart && trashTo == null) {
          return confirm(
            context,
            title: l.deleteForever,
            body: messages.first.subject.isEmpty
                ? l.noSubject
                : messages.first.subject,
            action: l.deleteAction,
            destructive: true,
          );
        }
        return true;
      },
      onDismissed: (direction) {
        final notifier = ref.read(folderProvider(folder).notifier);
        if (direction == DismissDirection.startToEnd) {
          _moveAll(notifier, archiveTo);
          showSnack(context, l.archived);
        } else {
          _moveAll(notifier, trashTo);
          showSnack(
            context,
            trashTo == null ? l.deletedForever : l.movedToTrash,
          );
        }
      },
      child: child,
    );
  }
}

class MessageTile extends StatelessWidget {
  const MessageTile({
    super.key,
    required this.message,
    required this.onTap,
    this.onLongPress,
    this.note,
    this.count = 1,
  });
  final MessageSummary message;

  /// Messages in the row's conversation; shown after the sender when more
  /// than one.
  final int count;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// A small line under the subject: the account or folder of the row.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final unread = !message.seen;
    final weight = unread ? FontWeight.bold : FontWeight.normal;
    final sender = message.from.label.isEmpty
        ? l.unknownSender
        : message.from.label;
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CircleAvatar(
        child: Text(
          sender.characters.first.toUpperCase(),
          style: TextStyle(fontWeight: weight),
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              count > 1 ? '$sender ($count)' : sender,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: weight),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            listDate(context, message.date),
            style: theme.textTheme.bodySmall?.copyWith(fontWeight: weight),
          ),
        ],
      ),
      subtitle: _withNote(
        theme,
        Row(
          children: [
            Expanded(
              child: Text(
                message.subject.isEmpty ? l.noSubject : message.subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: weight),
              ),
            ),
            if (message.hasAttachments)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 4),
                child: Icon(Icons.attach_file, size: 16),
              ),
            if (message.flagged)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Icon(
                  Icons.star,
                  size: 16,
                  color: theme.colorScheme.tertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _withNote(ThemeData theme, Widget subject) {
    final note = this.note;
    if (note == null) return subject;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        subject,
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// "Import mail", with the progress while an import runs.
class _ImportTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final status = ref.watch(importProvider);
    final fraction = status?.fraction;
    return ListTile(
      leading: const Icon(Icons.move_to_inbox_outlined),
      title: Text(l.importMail),
      subtitle: status != null && status.running
          ? Text(
              fraction == null
                  ? l.importRunning
                  : '${l.importRunning} ${(fraction * 100).floor()}%',
            )
          : null,
      onTap: () {
        Navigator.of(context)
          ..pop()
          ..push(MaterialPageRoute<void>(builder: (_) => const ImportPage()));
      },
    );
  }
}

/// Opens the saved draft [m] in the compose screen.
Future<void> openDraft(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
  MessageSummary m,
) async {
  final l = context.l10n;
  MessageBody body;
  try {
    final cache = ref.read(mailCacheProvider);
    final cached = await cache.body(folder.accountId, folder.folderId, m.id);
    if (cached != null) {
      body = cached;
    } else {
      body = await (await ref.read(mailBackendsProvider).of(folder.accountId))
          .body(folder.folderId, m.id);
      // Kept, so the draft opens offline next time too.
      await cache.putBody(folder.accountId, folder.folderId, m.id, body);
    }
  } catch (_) {
    if (context.mounted) showSnack(context, l.bodyFailed);
    return;
  }
  if (!context.mounted) return;
  final plain = body.text ?? '';
  await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ComposePage(
        accountId: folder.accountId,
        draft: draftOfSaved(
          accountId: folder.accountId,
          message: m,
          bodyText: plain.trim().isNotEmpty || body.html == null
              ? plain
              : htmlToText(body.html!),
          attachments: body.attachments,
        ),
      ),
    ),
  );
}
