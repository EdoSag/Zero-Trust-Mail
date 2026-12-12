import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../accounts/accounts_store.dart';
import '../compose/draft.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../sync/conversations.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'html_text.dart';
import 'mailbox_page.dart';
import 'message_page.dart';
import 'pgp_status.dart';

/// Every message of one conversation, oldest first: the ones in [folder]
/// and the user's own replies from Sent. The newest and the unread ones are
/// open; the rest show one line until tapped.
class ConversationPage extends ConsumerStatefulWidget {
  const ConversationPage({
    super.key,
    required this.folder,
    required this.conversationKey,
    this.archiveTo,
    this.trashTo,
  });

  final FolderRef folder;
  final String conversationKey;
  final String? archiveTo;
  final String? trashTo;

  @override
  ConsumerState<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends ConsumerState<ConversationPage> {
  List<MessageSummary> _sent = const [];

  /// Cards the user opened or closed, by message; the rest follow the rule.
  final _toggled = <String, bool>{};

  FolderNotifier get _folder =>
      ref.read(folderProvider(widget.folder).notifier);

  List<MessageSummary> _inFolder() => [
    for (final m in ref.read(folderProvider(widget.folder)).messages)
      if (conversationKey(m) == widget.conversationKey) m,
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final unread = [
        for (final m in _inFolder())
          if (!m.seen) m,
      ];
      // What was unread stays open while the page is shown.
      for (final m in unread) {
        _toggled[_cardId(m)] = true;
      }
      if (unread.isNotEmpty) await _folder.setSeen(unread, true);
      await _loadSent();
    });
  }

  Future<void> _loadSent() async {
    final folders =
        ref.read(foldersProvider(widget.folder.accountId)).value ?? const [];
    final sent = folderWithRole(folders, FolderRole.sent)?.id;
    if (sent == null || sent == widget.folder.folderId) return;
    final kept = await ref
        .read(mailCacheProvider)
        .messages(widget.folder.accountId, sent, limit: 500);
    if (mounted) setState(() => _sent = kept);
  }

  static String _cardId(MessageSummary m) => '${m.folderId}\u0000${m.id}';

  void _moveAll(String? to, String done) {
    final all = _inFolder();
    // Read once: the page (and its ref) is gone before the moves finish.
    final folder = _folder;
    unawaited(() async {
      for (final m in all) {
        await folder.moveOrDelete(m, to);
      }
    }());
    showSnack(context, done);
    Navigator.of(context).pop();
  }

  /// The message a reply answers: the newest one someone else sent.
  MessageSummary _replyTarget(List<MessageSummary> thread) {
    final own = {
      for (final a in ref.read(accountsProvider).value ?? const []) a.email,
    };
    for (final m in thread.reversed) {
      if (!own.contains(m.from.email)) return m;
    }
    return thread.last;
  }

  Future<void> _write(ComposeMode mode, MessageSummary m) async {
    MessageBody? body;
    try {
      body = await ref.read(
        messageBodyProvider(
          MessageRef(widget.folder.accountId, m.folderId, m.id),
        ).future,
      );
    } catch (_) {
      // Replies can go without the quote; a forward needs the text.
      if (mode == ComposeMode.forward) {
        if (mounted) showSnack(context, context.l10n.bodyFailed);
        return;
      }
    }
    if (!mounted) return;
    await writeMessage(
      context,
      ref,
      accountId: widget.folder.accountId,
      mode: mode,
      message: m,
      body: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final inFolder = [
      for (final m in ref.watch(folderProvider(widget.folder)).messages)
        if (conversationKey(m) == widget.conversationKey) m,
    ];
    final thread = conversationThread(inFolder, _sent);
    if (thread.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l.noMessages)),
      );
    }
    final target = _replyTarget(thread);
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (widget.archiveTo != null)
            IconButton(
              tooltip: l.archiveAction,
              icon: const Icon(Icons.archive_outlined),
              onPressed: () => _moveAll(widget.archiveTo, l.archived),
            ),
          IconButton(
            tooltip: widget.trashTo == null ? l.deleteForever : l.deleteAction,
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (widget.trashTo == null) {
                final ok = await confirm(
                  context,
                  title: l.deleteForever,
                  body: thread.last.subject.isEmpty
                      ? l.noSubject
                      : thread.last.subject,
                  action: l.deleteAction,
                  destructive: true,
                );
                if (!ok || !context.mounted) return;
                _moveAll(null, l.deletedForever);
              } else {
                _moveAll(widget.trashTo, l.movedToTrash);
              }
            },
          ),
          IconButton(
            tooltip: l.markUnread,
            icon: const Icon(Icons.mark_email_unread_outlined),
            onPressed: () {
              if (inFolder.isNotEmpty) {
                unawaited(_folder.setSeen([inFolder.first], false));
              }
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.reply),
                label: Text(l.replyAction),
                onPressed: () => _write(ComposeMode.reply, target),
              ),
              TextButton.icon(
                icon: const Icon(Icons.reply_all),
                label: Text(l.replyAllAction),
                onPressed: () => _write(ComposeMode.replyAll, target),
              ),
              TextButton.icon(
                icon: const Icon(Icons.forward),
                label: Text(l.forwardAction),
                onPressed: () => _write(ComposeMode.forward, thread.last),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: SelectableText(
              thread.last.subject.isEmpty ? l.noSubject : thread.last.subject,
              style: theme.textTheme.titleLarge,
            ),
          ),
          for (final m in thread)
            _MessageCard(
              key: ValueKey(_cardId(m)),
              accountId: widget.folder.accountId,
              message: m,
              open: _toggled[_cardId(m)] ?? identical(m, thread.last),
              onToggle: () => setState(
                () => _toggled[_cardId(m)] =
                    !(_toggled[_cardId(m)] ?? identical(m, thread.last)),
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageCard extends ConsumerWidget {
  const _MessageCard({
    super.key,
    required this.accountId,
    required this.message,
    required this.open,
    required this.onToggle,
  });

  final String accountId;
  final MessageSummary message;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final sender = message.from.label.isEmpty
        ? l.unknownSender
        : message.from.label;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            onTap: onToggle,
            leading: CircleAvatar(
              child: Text(sender.characters.first.toUpperCase()),
            ),
            title: Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              open
                  ? DateFormat.yMMMEd(
                      locale,
                    ).add_Hm().format(message.date.toLocal())
                  : (message.preview.isNotEmpty
                        ? message.preview
                        : listDate(context, message.date)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: message.hasAttachments
                ? const Icon(Icons.attach_file, size: 18)
                : null,
          ),
          if (open) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: _CardBody(accountId: accountId, message: message),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: TextButton(
                  onPressed: () {
                    final folders =
                        ref.read(foldersProvider(accountId)).value ?? const [];
                    final targets = moveTargets(folders, message.folderId);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MessagePage(
                          folder: FolderRef(accountId, message.folderId),
                          message: message,
                          archiveTo: targets.archive,
                          trashTo: targets.trash,
                        ),
                      ),
                    );
                  },
                  child: Text(l.openMessage),
                ),
              ),
            ),
          ],
          if (!open) Divider(height: 1, color: theme.dividerColor),
        ],
      ),
    );
  }
}

class _CardBody extends ConsumerWidget {
  const _CardBody({required this.accountId, required this.message});
  final String accountId;
  final MessageSummary message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final mref = MessageRef(accountId, message.folderId, message.id);
    final body = ref.watch(messageBodyProvider(mref));
    return switch (body) {
      AsyncData(:final value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The same sender warnings as a message on its own.
          SenderCheckCard(message: message, auth: value.auth),
          PgpStatusLine(body: value),
          SelectableText(
            readableText(value),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (value.attachments.where((a) => !a.inline).length case final n
              when n > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l.attachments(n),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
      AsyncError() => Row(
        children: [
          Expanded(child: Text(l.bodyFailed)),
          TextButton(
            onPressed: () => ref.invalidate(messageBodyProvider(mref)),
            child: Text(l.tryAgain),
          ),
        ],
      ),
      _ => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

/// The text of [body] as shown: its plain part, or its HTML as text.
String readableText(MessageBody body) {
  final plain = body.text?.trim() ?? '';
  if (plain.isNotEmpty) return plain;
  final html = body.html;
  return html == null ? '' : htmlToText(html);
}
