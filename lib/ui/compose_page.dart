import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../accounts/mail_account.dart';
import '../compose/draft.dart';
import '../compose/file_pick.dart';
import '../compose/mail_sender.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import 'common.dart';

/// Writes a new message, a reply or a forward. Returns true once sent.
class ComposePage extends ConsumerStatefulWidget {
  const ComposePage({
    super.key,
    required this.accountId,
    this.mode = ComposeMode.newMessage,
    this.draft = const Draft(),
  });

  /// The account the message is sent from, until the user picks another.
  final String accountId;
  final ComposeMode mode;
  final Draft draft;

  @override
  ConsumerState<ComposePage> createState() => _ComposePageState();
}

class _ComposePageState extends ConsumerState<ComposePage> {
  late String _accountId = widget.accountId;
  late final _to = TextEditingController(
    text: formatAddresses(widget.draft.to),
  );
  late final _cc = TextEditingController(
    text: formatAddresses(widget.draft.cc),
  );
  late final _bcc = TextEditingController(
    text: formatAddresses(widget.draft.bcc),
  );
  late final _subject = TextEditingController(text: widget.draft.subject);
  late final _body = TextEditingController(text: widget.draft.text);
  late final _forwarded = [...widget.draft.forwarded];
  final _files = <OutgoingAttachment>[];
  late bool _showCc = widget.draft.cc.isNotEmpty || widget.draft.bcc.isNotEmpty;
  bool _sending = false;
  String? _toError;
  String? _ccError;
  String? _bccError;

  @override
  void dispose() {
    for (final c in [_to, _cc, _bcc, _subject, _body]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _changed =>
      _to.text != formatAddresses(widget.draft.to) ||
      _cc.text != formatAddresses(widget.draft.cc) ||
      _bcc.text != formatAddresses(widget.draft.bcc) ||
      _subject.text != widget.draft.subject ||
      _body.text != widget.draft.text ||
      _files.isNotEmpty ||
      _forwarded.length != widget.draft.forwarded.length;

  int get _attachedBytes =>
      _files.fold(0, (sum, f) => sum + f.bytes.length) +
      _forwarded.fold(0, (sum, f) => sum + f.info.size);

  Future<void> _attach() async {
    final l = context.l10n;
    try {
      final picked = await ref.read(attachmentPickerProvider)(
        maxAttachmentBytes - _attachedBytes,
      );
      if (!mounted) return;
      setState(() => _files.addAll(picked.files));
      if (picked.tooBig.isNotEmpty) {
        showSnack(context, l.filesTooBig(picked.tooBig.join(', ')));
      }
    } catch (_) {
      if (mounted) showSnack(context, l.attachFailed);
    }
  }

  Future<void> _send(MailAccount from) async {
    final l = context.l10n;
    final to = parseAddresses(_to.text);
    final cc = parseAddresses(_showCc ? _cc.text : '');
    final bcc = parseAddresses(_showCc ? _bcc.text : '');
    String? bad(List<String> invalid) =>
        invalid.isEmpty ? null : l.badAddresses(invalid.join(', '));
    setState(() {
      _toError = bad(to.invalid);
      _ccError = bad(cc.invalid);
      _bccError = bad(bcc.invalid);
      if (_toError == null &&
          to.valid.isEmpty &&
          cc.valid.isEmpty &&
          bcc.valid.isEmpty) {
        _toError = l.noRecipients;
      }
    });
    if (_toError != null || _ccError != null || _bccError != null) return;
    if (_attachedBytes > maxAttachmentBytes) {
      showSnack(context, l.attachmentsTooBig);
      return;
    }
    if (_subject.text.trim().isEmpty) {
      final ok = await confirm(
        context,
        title: l.noSubjectTitle,
        body: l.noSubjectBody,
        action: l.sendAction,
      );
      if (!ok || !mounted) return;
    }

    setState(() => _sending = true);
    final message = OutgoingMessage(
      from: MailAddress(from.email, from.displayName),
      to: to.valid,
      cc: cc.valid,
      bcc: bcc.valid,
      subject: _subject.text.trim(),
      text: _body.text,
      inReplyTo: widget.draft.inReplyTo,
      references: widget.draft.references,
      attachments: [..._files],
    );
    try {
      await ref
          .read(mailSenderProvider)
          .send(from.id, message, forwarded: [..._forwarded]);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on MailException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, switch (e.failure) {
        MailFailure.offline => l.sendFailedOffline,
        MailFailure.signIn => l.sendFailedSignIn,
        MailFailure.certificate => l.sendFailedCertificate,
        MailFailure.server => l.sendFailedServer(e.detail),
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, l.sendFailedServer(''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final from =
        accounts.where((a) => a.id == _accountId).firstOrNull ??
        accounts.firstOrNull;
    final title = switch (widget.mode) {
      ComposeMode.newMessage => l.newMessage,
      ComposeMode.reply => l.replyAction,
      ComposeMode.replyAll => l.replyAllAction,
      ComposeMode.forward => l.forwardAction,
    };

    return PopScope(
      // Back asks first when something was written; never while sending.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _sending) return;
        final leave =
            !_changed ||
            await confirm(
              context,
              title: l.discardTitle,
              body: l.discardBody,
              action: l.discardAction,
              destructive: true,
            );
        if (leave && context.mounted) Navigator.of(context).pop(false);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            IconButton(
              tooltip: l.attachAction,
              icon: const Icon(Icons.attach_file),
              onPressed: _sending ? null : _attach,
            ),
            IconButton(
              tooltip: l.sendAction,
              icon: const Icon(Icons.send),
              onPressed: _sending || from == null ? null : () => _send(from),
            ),
          ],
          bottom: _sending
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(4),
                  child: LinearProgressIndicator(),
                )
              : null,
        ),
        body: AbsorbPointer(
          absorbing: _sending,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (accounts.length > 1 && from != null)
                DropdownButtonFormField<String>(
                  initialValue: from.id,
                  decoration: InputDecoration(labelText: l.fromLabel),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text(a.email, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (id) => setState(() => _accountId = id!),
                )
              else if (from != null)
                InputDecorator(
                  decoration: InputDecoration(labelText: l.fromLabel),
                  child: Text(from.email),
                ),
              TextField(
                key: const Key('compose-to'),
                controller: _to,
                keyboardType: TextInputType.emailAddress,
                autofocus: widget.draft.to.isEmpty,
                decoration: InputDecoration(
                  labelText: l.toLabel,
                  errorText: _toError,
                  errorMaxLines: 3,
                  suffixIcon: _showCc
                      ? null
                      : IconButton(
                          tooltip: l.showCcBcc,
                          icon: const Icon(Icons.expand_more),
                          onPressed: () => setState(() => _showCc = true),
                        ),
                ),
                onChanged: (_) {
                  if (_toError != null) setState(() => _toError = null);
                },
              ),
              if (_showCc) ...[
                TextField(
                  key: const Key('compose-cc'),
                  controller: _cc,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: l.ccLabel,
                    errorText: _ccError,
                    errorMaxLines: 3,
                  ),
                ),
                TextField(
                  key: const Key('compose-bcc'),
                  controller: _bcc,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: l.bccLabel,
                    errorText: _bccError,
                    errorMaxLines: 3,
                  ),
                ),
              ],
              TextField(
                key: const Key('compose-subject'),
                controller: _subject,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: l.subjectLabel),
              ),
              if (_forwarded.isNotEmpty || _files.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in _forwarded)
                      InputChip(
                        avatar: const Icon(Icons.attach_file, size: 18),
                        label: Text(f.info.fileName),
                        deleteButtonTooltipMessage: l.removeAttachment(
                          f.info.fileName,
                        ),
                        onDeleted: () => setState(() => _forwarded.remove(f)),
                      ),
                    for (final f in _files)
                      InputChip(
                        avatar: const Icon(Icons.attach_file, size: 18),
                        label: Text(
                          '${f.fileName} (${fileSize(f.bytes.length)})',
                        ),
                        deleteButtonTooltipMessage: l.removeAttachment(
                          f.fileName,
                        ),
                        onDeleted: () => setState(() => _files.remove(f)),
                      ),
                  ],
                ),
              ],
              TextField(
                key: const Key('compose-body'),
                controller: _body,
                autofocus: widget.draft.to.isNotEmpty,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                minLines: 8,
                maxLines: null,
                decoration: InputDecoration(
                  hintText: l.bodyHint,
                  border: InputBorder.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
