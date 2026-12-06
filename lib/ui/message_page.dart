import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:uuid/uuid.dart';

import '../accounts/accounts_store.dart';
import '../app/mail_prefs.dart';
import '../attachments/attachment_files.dart';
import '../compose/draft.dart';
import '../html/safe_html.dart';
import '../l10n/l10n.dart';
import '../outbox/outbox.dart';
import '../outbox/outbox_providers.dart';
import '../protect/sender_check.dart';
import '../protect/unsubscribe.dart';
import '../protocol/mail_backend.dart';
import '../rules/rules.dart';
import '../spam/spam_providers.dart';
import '../suite/invite.dart';
import '../suite/suite_host.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'compose_page.dart';
import 'export_actions.dart';
import 'folder_actions.dart';
import 'html_text.dart';
import 'html_view.dart';
import 'invite_card.dart';
import 'mailbox_page.dart';
import 'pgp_status.dart';
import 'rules_page.dart';

/// One message: who, when, the text and the attachment list. Opening it
/// marks it read.
class MessagePage extends ConsumerStatefulWidget {
  const MessagePage({
    super.key,
    required this.folder,
    required this.message,
    this.archiveTo,
    this.trashTo,
  });

  final FolderRef folder;
  final MessageSummary message;
  final String? archiveTo;
  final String? trashTo;

  @override
  ConsumerState<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends ConsumerState<MessagePage> {
  FolderNotifier get _folder =>
      ref.read(folderProvider(widget.folder).notifier);

  /// Attachments being downloaded now, by part id.
  final _busy = <String>{};

  /// Formatted or plain text, when the user switched for this message;
  /// null follows the setting.
  bool? _formatted;

  /// The user let this message load its pictures from the internet.
  bool _showImages = false;

  bool _isFormatted(MessageBody body) =>
      body.html != null &&
      (_formatted ??
          (ref.watch(mailPrefsProvider).value ?? const MailPrefs()).formatted);

  /// Downloads [a] and hands it to [use]; says so when it fails.
  Future<void> _withFile(
    AttachmentInfo a,
    Future<void> Function(Uint8List bytes) use,
  ) async {
    // From an encrypted mail, the file is already open on the phone.
    if (a.data case final data?) return use(data);
    if (_busy.contains(a.partId)) return;
    final l = context.l10n;
    setState(() => _busy.add(a.partId));
    Uint8List? bytes;
    try {
      final backend = await ref
          .read(mailBackendsProvider)
          .of(widget.folder.accountId);
      bytes = await backend.attachment(
        widget.folder.folderId,
        widget.message.id,
        a.partId,
      );
    } catch (_) {
      if (mounted) showSnack(context, l.attachmentDownloadFailed);
    } finally {
      if (mounted) setState(() => _busy.remove(a.partId));
    }
    if (bytes != null && mounted) await use(bytes);
  }

  Future<void> _open(AttachmentInfo a) => _withFile(a, (bytes) async {
    final l = context.l10n;
    final outcome = await ref
        .read(attachmentFilesProvider)
        .open(a.fileName, a.mimeType, bytes);
    if (!mounted) return;
    switch (outcome) {
      case OpenOutcome.opened:
        break;
      case OpenOutcome.noApp:
        showSnack(context, l.attachmentNoApp);
      case OpenOutcome.failed:
        showSnack(context, l.attachmentOpenFailed);
    }
  });

  Future<void> _save(AttachmentInfo a) => _withFile(a, (bytes) async {
    final l = context.l10n;
    try {
      final saved = await ref
          .read(attachmentFilesProvider)
          .save(a.fileName, a.mimeType, bytes);
      if (saved && mounted) showSnack(context, l.attachmentSaved);
    } catch (_) {
      if (mounted) showSnack(context, l.saveFailed);
    }
  });

  @override
  void initState() {
    super.initState();
    if (!widget.message.seen) {
      Future.microtask(() => _folder.setSeen([widget.message], true));
    }
  }

  /// Flag changes made here, for a message the loaded list does not hold
  /// (a search result from further back).
  MessageSummary? _latest;

  /// The message as the list has it now (flags change while it is open).
  MessageSummary _current() {
    final view = ref.watch(folderProvider(widget.folder));
    for (final m in view.messages) {
      if (m.id == widget.message.id) return m;
    }
    return _latest ?? widget.message;
  }

  void _star(MessageSummary message) {
    final flagged = !message.flagged;
    setState(() => _latest = message.copyWith(flagged: flagged));
    unawaited(_folder.setFlagged(message, flagged));
  }

  /// Leaves the mailing list: the one-click request when the list takes
  /// one, else a mail to its address, else its page in the browser.
  Future<void> _unsubscribe(Unsubscribe u) async {
    final l = context.l10n;
    final sender = widget.message.from.name.isEmpty
        ? widget.message.from.email
        : widget.message.from.name;
    final ok = await confirm(
      context,
      title: l.unsubscribeTitle(sender),
      body: l.unsubscribeBody,
      action: l.unsubscribeAction,
    );
    if (!ok || !mounted) return;
    final web = u.web;
    if (u.oneClick && web != null) {
      if (await ref.read(oneClickUnsubscribeProvider)(web)) {
        if (mounted) showSnack(context, l.unsubscribed);
        return;
      }
    }
    final mail = u.mail;
    final accounts = ref.read(accountsProvider).value ?? const [];
    final account = accounts
        .where((a) => a.id == widget.folder.accountId)
        .firstOrNull;
    if (mail != null && account != null) {
      final now = clock.now();
      await ref
          .read(outboxProvider.notifier)
          .queue(
            OutboxEntry(
              id: const Uuid().v4(),
              account: account,
              message: OutgoingMessage(
                from: MailAddress(account.email, account.displayName),
                to: [MailAddress(mail.path)],
                subject: mail.queryParameters['subject'] ?? 'unsubscribe',
                text: mail.queryParameters['body'] ?? 'unsubscribe',
              ),
              sendAt: now,
              queuedAt: now,
            ),
          );
      if (mounted) showSnack(context, l.unsubscribeSent);
      return;
    }
    if (web != null) await ref.read(linkOpenerProvider)(web);
  }

  void _moveAndClose(String? to, String done) {
    unawaited(_folder.moveOrDelete(widget.message, to));
    showSnack(context, done);
    Navigator.of(context).pop();
  }

  Future<void> _write(
    ComposeMode mode,
    MessageSummary message,
    MessageBody? body,
  ) => writeMessage(
    context,
    ref,
    accountId: widget.folder.accountId,
    mode: mode,
    message: message,
    body: body,
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final message = _current();
    final ref_ = MessageRef(
      widget.folder.accountId,
      widget.folder.folderId,
      message.id,
    );
    final body = ref.watch(messageBodyProvider(ref_));
    final locale = Localizations.localeOf(context).toLanguageTag();

    final loaded = body.value;
    // Reply all only when it reaches more people than Reply.
    final own = <String>{
      for (final a in ref.watch(accountsProvider).value ?? const []) a.email,
    };
    int reach(ComposeMode mode) {
      final d = draftFrom(
        mode: mode,
        message: message,
        accountId: widget.folder.accountId,
        ownEmails: own,
        bodyText: '',
        quoteHeader: '',
        forwardHeader: '',
      );
      return d.to.length + d.cc.length;
    }

    final replyAllAdds = reach(ComposeMode.replyAll) > reach(ComposeMode.reply);
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.reply),
                label: Text(l.replyAction),
                onPressed: () => _write(ComposeMode.reply, message, loaded),
              ),
              if (replyAllAdds)
                TextButton.icon(
                  icon: const Icon(Icons.reply_all),
                  label: Text(l.replyAllAction),
                  onPressed: () =>
                      _write(ComposeMode.replyAll, message, loaded),
                ),
              TextButton.icon(
                icon: const Icon(Icons.forward),
                label: Text(l.forwardAction),
                // A forward carries the text and files, so it waits for them.
                onPressed: loaded == null
                    ? null
                    : () => _write(ComposeMode.forward, message, loaded),
              ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: message.flagged ? l.unstar : l.star,
            icon: Icon(message.flagged ? Icons.star : Icons.star_border),
            onPressed: () {
              if (!message.flagged) {
                unawaited(ref.read(spamProvider.notifier).learnWanted(message));
              }
              _star(message);
            },
          ),
          if (widget.archiveTo != null)
            IconButton(
              tooltip: l.archiveAction,
              icon: const Icon(Icons.archive_outlined),
              onPressed: () => _moveAndClose(widget.archiveTo, l.archived),
            ),
          IconButton(
            tooltip: widget.trashTo == null ? l.deleteForever : l.deleteAction,
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (widget.trashTo == null) {
                final ok = await confirm(
                  context,
                  title: l.deleteForever,
                  body: message.subject.isEmpty ? l.noSubject : message.subject,
                  action: l.deleteAction,
                  destructive: true,
                );
                if (!ok || !context.mounted) return;
                _moveAndClose(null, l.deletedForever);
              } else {
                _moveAndClose(widget.trashTo, l.movedToTrash);
              }
            },
          ),
          IconButton(
            tooltip: l.markUnread,
            icon: const Icon(Icons.mark_email_unread_outlined),
            onPressed: () {
              unawaited(_folder.setSeen([message], false));
              Navigator.of(context).pop();
            },
          ),
          PopupMenuButton<String>(
            onSelected: (choice) async {
              final navigator = Navigator.of(context);
              switch (choice) {
                case 'spam':
                  final moved = await reportSpam(context, ref, widget.folder, [
                    message,
                  ]);
                  if (moved) navigator.pop();
                  return;
                case 'notSpam':
                  await markNotSpam(context, ref, widget.folder, [message]);
                  navigator.pop();
                  return;
                case 'block':
                  final who = message.from.email.toLowerCase();
                  await ref.read(spamProvider.notifier).block(who);
                  if (context.mounted) showSnack(context, l.blockedSender(who));
                  return;
                case 'move':
                  final target = await pickFolder(
                    context,
                    ref,
                    widget.folder.accountId,
                    current: widget.folder.folderId,
                  );
                  if (target == null || !context.mounted) return;
                  unawaited(_folder.moveOrDelete(widget.message, target.id));
                  showSnack(context, l.movedTo(folderLabel(l, target)));
                  navigator.pop();
                case 'snooze':
                  final ok = await snoozeMessages(context, ref, widget.folder, [
                    message,
                  ]);
                  if (ok) navigator.pop();
                  return;
                case 'unsnooze':
                  await _folder.unsnooze([message]);
                  if (context.mounted) showSnack(context, l.unsnoozed);
                  navigator.pop();
                  return;
                case 'task':
                  final task = taskFromMessage(
                    message,
                    body: loaded == null ? null : _readable(loaded),
                    noSubject: l.noSubject,
                  );
                  final ok = await ref
                      .read(suiteHostProvider)
                      .shareText(ztTasksPackage, task.title, task.text);
                  if (!ok && context.mounted) showSnack(context, l.noTasksApp);
                  return;
                case 'rule':
                  await navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => RuleEditorPage(
                        rule: MailRule.create(
                          accountId: widget.folder.accountId,
                          from: message.from.email.toLowerCase(),
                        ),
                        isNew: true,
                      ),
                    ),
                  );
                  return;
                case 'eml':
                  await saveMessageAsEml(
                    context,
                    ref,
                    accountId: widget.folder.accountId,
                    message: message,
                  );
              }
            },
            itemBuilder: (_) => [
              if (isSnoozedFolder(ref, widget.folder))
                PopupMenuItem(value: 'unsnooze', child: Text(l.unsnooze))
              else if (message.messageIdHeader != null)
                PopupMenuItem(value: 'snooze', child: Text(l.snooze)),
              PopupMenuItem(value: 'move', child: Text(l.moveToFolder)),
              if (isJunkFolder(ref, widget.folder))
                PopupMenuItem(value: 'notSpam', child: Text(l.notSpam))
              else ...[
                PopupMenuItem(value: 'spam', child: Text(l.reportSpam)),
                PopupMenuItem(value: 'block', child: Text(l.blockSender)),
              ],
              PopupMenuItem(value: 'task', child: Text(l.turnIntoTask)),
              PopupMenuItem(value: 'rule', child: Text(l.makeRule)),
              PopupMenuItem(value: 'eml', child: Text(l.saveAsEml)),
            ],
          ),
        ],
      ),
      body: _layout(context, [
        SelectableText(
          message.subject.isEmpty ? l.noSubject : message.subject,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        Text(
          message.from.label.isEmpty ? l.unknownSender : message.from.label,
          style: theme.textTheme.titleSmall,
        ),
        if (message.from.name.isNotEmpty)
          SelectableText(message.from.email, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        if (message.to.isNotEmpty)
          Text(
            '${l.toLabel}: ${message.to.map((a) => a.label).join(', ')}',
            style: theme.textTheme.bodySmall,
          ),
        if (message.cc.isNotEmpty)
          Text(
            '${l.ccLabel}: ${message.cc.map((a) => a.label).join(', ')}',
            style: theme.textTheme.bodySmall,
          ),
        Text(
          DateFormat.yMMMEd(locale).add_Hm().format(message.date.toLocal()),
          style: theme.textTheme.bodySmall,
        ),
        const Divider(height: 32),
        ...switch (body) {
          AsyncData(:final value) => _bodyParts(context, value),
          AsyncError() => [
            Text(l.bodyFailed),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => ref.invalidate(messageBodyProvider(ref_)),
                child: Text(l.tryAgain),
              ),
            ),
          ],
          _ => [
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
        },
      ], body.value),
    );
  }

  /// The page: everything in one list, or with a formatted mail, the
  /// header above a web view that fills the screen once scrolled to.
  Widget _layout(BuildContext context, List<Widget> top, MessageBody? loaded) {
    final html = loaded?.html;
    final prefs = ref.watch(mailPrefsProvider).value ?? const MailPrefs();
    if (loaded == null || html == null || !_isFormatted(loaded)) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: top,
      );
    }
    final sender = widget.message.from.email;
    final remote = _showImages || prefs.showsImagesFrom(sender);
    final safe = ref.watch(safeHtmlProvider((html: html, remote: remote)));
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverList.list(
            children: [
              ...top,
              if (safe.value case final page?)
                _PrivacyNote(
                  page: page,
                  sender: sender,
                  onShowOnce: () => setState(() => _showImages = true),
                  onAlways: () => ref
                      .read(mailPrefsProvider.notifier)
                      .change(
                        (p) => p.copyWith(
                          imageSenders: {
                            ...p.imageSenders,
                            sender.trim().toLowerCase(),
                          },
                        ),
                      ),
                ),
            ],
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: true,
          child: switch (safe) {
            AsyncData(:final value) => ref.watch(htmlViewBuilderProvider)(
              value.html,
              (link) =>
                  openMailLink(context, ref, widget.folder.accountId, link),
            ),
            AsyncError() => Center(child: Text(context.l10n.bodyFailed)),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ],
    );
  }

  List<Widget> _bodyParts(BuildContext context, MessageBody body) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final files = [
      for (final a in body.attachments)
        if (!a.inline) a,
    ];
    final html = body.html;
    final text = _readable(body);
    return [
      SenderCheckCard(message: widget.message, auth: body.auth),
      PgpStatusLine(body: body),
      if (body.invite case final raw?)
        if (Invite.parse(raw) case final invite?)
          InviteCard(
            invite: invite,
            accountId: widget.folder.accountId,
            message: widget.message,
          ),
      if (body.unsubscribe case final u?)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              const Icon(Icons.campaign_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(l.mailingList, style: theme.textTheme.bodySmall),
              ),
              TextButton(
                onPressed: () => _unsubscribe(u),
                child: Text(l.unsubscribeAction),
              ),
            ],
          ),
        ),
      if (files.isNotEmpty) ...[
        Text(l.attachments(files.length), style: theme.textTheme.titleSmall),
        for (final a in files)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.attach_file),
            title: Text(a.fileName, overflow: TextOverflow.ellipsis),
            subtitle: a.size > 0 ? Text(fileSize(a.size)) : null,
            onTap: () => _open(a),
            trailing: _busy.contains(a.partId)
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    icon: const Icon(Icons.download_outlined),
                    tooltip: l.saveAttachment,
                    onPressed: () => _save(a),
                  ),
          ),
        const Divider(height: 24),
      ],
      if (_isFormatted(body))
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            icon: const Icon(Icons.notes),
            label: Text(l.showPlainText),
            onPressed: () => setState(() => _formatted = false),
          ),
        )
      else ...[
        SelectableText(text, style: theme.textTheme.bodyLarge),
        if (html != null) ...[
          const SizedBox(height: 24),
          Text(l.plainTextNote, style: theme.textTheme.bodySmall),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.web_outlined),
              label: Text(l.showFormatted),
              onPressed: () => setState(() => _formatted = true),
            ),
          ),
        ],
      ],
    ];
  }
}

/// The message's text as shown: its plain part, or its HTML as text.
String _readable(MessageBody body) {
  final plain = body.text?.trim() ?? '';
  if (plain.isNotEmpty) return plain;
  final html = body.html;
  return html == null ? '' : htmlToText(html);
}

/// Opens the compose screen to reply to, reply to all of, or forward
/// [message] from [accountId], quoting [body] when it is loaded.
Future<void> writeMessage(
  BuildContext context,
  WidgetRef ref, {
  required String accountId,
  required ComposeMode mode,
  required MessageSummary message,
  MessageBody? body,
}) async {
  final l = context.l10n;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final accounts = ref.read(accountsProvider).value ?? const [];
  // Answering someone says their mail is wanted.
  if (mode != ComposeMode.forward) {
    unawaited(ref.read(spamProvider.notifier).learnWanted(message));
  }
  final date = DateFormat.yMMMEd(
    locale,
  ).add_Hm().format(message.date.toLocal());
  final sender = formatAddresses([message.from]);
  final draft = draftFrom(
    mode: mode,
    message: message,
    accountId: accountId,
    ownEmails: {for (final a in accounts) a.email},
    bodyText: body == null ? '' : _readable(body),
    attachments: body?.attachments ?? const [],
    quoteHeader: l.quoteHeader(date, sender),
    forwardHeader: [
      '---------- ${l.forwardedMessage} ----------',
      '${l.fromLabel}: $sender',
      '${l.dateLabel}: $date',
      '${l.subjectLabel}: ${message.subject}',
      if (message.to.isNotEmpty) '${l.toLabel}: ${formatAddresses(message.to)}',
      if (message.cc.isNotEmpty) '${l.ccLabel}: ${formatAddresses(message.cc)}',
    ].join('\n'),
  );
  await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) =>
          ComposePage(accountId: accountId, mode: mode, draft: draft),
    ),
  );
}

/// Above a formatted mail: what was kept out of it, and the way to let
/// its pictures in.
class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({
    required this.page,
    required this.sender,
    required this.onShowOnce,
    required this.onAlways,
  });

  final SafeHtml page;
  final String sender;
  final VoidCallback onShowOnce;
  final VoidCallback onAlways;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    if (page.blockedImages == 0 && page.trackers == 0) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (page.blockedImages > 0)
              Text(l.imagesBlocked, style: theme.textTheme.bodyMedium),
            if (page.trackers > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(l.trackersRemoved(page.trackers), style: small),
              ),
            if (page.blockedImages > 0)
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(onPressed: onShowOnce, child: Text(l.showImages)),
                  TextButton(
                    onPressed: onAlways,
                    child: Text(
                      l.alwaysShowImages(sender),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A link tapped in a formatted mail: a mail address opens a new message;
/// anything else is shown in full first, then opened outside the app.
Future<void> openMailLink(
  BuildContext context,
  WidgetRef ref,
  String accountId,
  Uri link,
) async {
  final l = context.l10n;
  if (link.isScheme('mailto')) {
    final to = parseAddresses(Uri.decodeComponent(link.path)).valid;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ComposePage(
          accountId: accountId,
          draft: Draft(to: to, subject: link.queryParameters['subject'] ?? ''),
        ),
      ),
    );
    return;
  }
  final clean = cleanLink(link.toString()) ?? link.toString();
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.openLinkTitle, style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              Uri.tryParse(clean)?.host ?? '',
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
            // The whole address, left to right even in Hebrew.
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                clean,
                maxLines: 4,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop('copy'),
                  child: Text(l.copyLink),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop('open'),
                  child: Text(l.openLinkAction),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'copy':
      await Clipboard.setData(ClipboardData(text: clean));
      if (context.mounted) showSnack(context, l.linkCopied);
    case 'open':
      final ok = await ref.read(linkOpenerProvider)(Uri.parse(clean));
      if (!ok && context.mounted) showSnack(context, l.linkOpenFailed);
  }
}

/// Whether the sender is who they say: a warning with the reasons, or a
/// quiet line when their domain confirmed it.
class SenderCheckCard extends StatelessWidget {
  const SenderCheckCard({super.key, required this.message, this.auth});
  final MessageSummary message;
  final MailAuth? auth;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final domain = domainOf(message.from.email);
    final warnings = senderWarnings(message, auth);
    if (warnings.isEmpty) {
      if (!(auth?.verified ?? false)) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(
              Icons.verified_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                l.senderVerified(domain),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    final replyDomain = message.replyTo.isEmpty
        ? ''
        : domainOf(message.replyTo.first.email);
    return Card(
      color: theme.colorScheme.errorContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.gpp_maybe_outlined,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.warnTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            for (final w in warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  switch (w) {
                    SenderWarning.authFailed => l.warnAuthFailed(domain),
                    SenderWarning.nameHasOtherAddress => l.warnNameAddress,
                    SenderWarning.lookAlikeDomain => l.warnLookAlike(
                      domain,
                      imitatedDomain(domain) ?? domain,
                    ),
                    SenderWarning.replyToElsewhere => l.warnReplyTo(
                      replyDomain,
                    ),
                  },
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
