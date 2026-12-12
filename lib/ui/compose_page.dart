import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../accounts/accounts_store.dart';
import '../accounts/mail_account.dart';
import '../compose/draft.dart';
import '../compose/file_pick.dart';
import '../compose/mail_sender.dart';
import '../crypto/pgp_keys.dart';
import '../l10n/l10n.dart';
import '../app/mail_prefs.dart';
import '../outbox/outbox.dart';
import '../outbox/outbox_providers.dart';
import '../protocol/mail_backend.dart';
import '../snooze/snooze.dart';
import '../templates/templates.dart';
import 'address_suggestions.dart';
import 'common.dart';

/// Writes a new message, a reply or a forward. Returns true once it is in
/// the outbox, on its way.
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
  late final _files = <OutgoingAttachment>[...widget.draft.files];
  late bool _showCc = widget.draft.cc.isNotEmpty || widget.draft.bcc.isNotEmpty;
  bool _sending = false;

  /// The account whose Drafts folder holds this message, once saved.
  late String? _savedIn = widget.draft.draftId == null || !widget.draft.inDrafts
      ? null
      : widget.accountId;
  String? _messageId;
  String? _toError;
  String? _ccError;
  String? _bccError;

  /// Every recipient has a key, so the mail can go end-to-end encrypted.
  bool _canEncrypt = false;

  /// The user's choice; null encrypts whenever it can.
  bool? _encryptChoice;
  Timer? _keyCheck;
  int _keyRun = 0;

  bool get _encrypt => _canEncrypt && (_encryptChoice ?? true);

  final _toFocus = FocusNode();
  final _ccFocus = FocusNode();
  final _bccFocus = FocusNode();

  /// The recipient field being typed in, which gets address suggestions.
  TextEditingController? _typingIn;

  void _focusChanged() {
    final now = _toFocus.hasFocus
        ? _to
        : _ccFocus.hasFocus
        ? _cc
        : _bccFocus.hasFocus
        ? _bcc
        : null;
    if (now != _typingIn) setState(() => _typingIn = now);
  }

  @override
  void initState() {
    super.initState();
    for (final c in [_to, _cc, _bcc]) {
      c.addListener(_recipientsChanged);
    }
    for (final f in [_toFocus, _ccFocus, _bccFocus]) {
      f.addListener(_focusChanged);
    }
    _checkKeys();
  }

  String _lastRecipients = '';

  void _recipientsChanged() {
    final now = '${_to.text}\u0000${_cc.text}\u0000${_bcc.text}';
    if (now == _lastRecipients) return;
    _lastRecipients = now;
    _keyCheck?.cancel();
    _keyCheck = Timer(const Duration(milliseconds: 700), _checkKeys);
  }

  List<MailAddress> _recipients() => [
    ...parseAddresses(_to.text).valid,
    if (_showCc) ...parseAddresses(_cc.text).valid,
    if (_showCc) ...parseAddresses(_bcc.text).valid,
  ];

  /// The public key of every recipient, or null when one has none.
  Future<List<String>?> _recipientKeys(List<MailAddress> recipients) async {
    if (recipients.isEmpty) return null;
    final keys = ref.read(pgpKeysProvider);
    final found = await Future.wait([
      for (final r in recipients) keys.keyFor(r.email),
    ]);
    if (found.contains(null)) return null;
    return found.whereType<String>().toList();
  }

  Future<void> _checkKeys() async {
    final run = ++_keyRun;
    List<String>? keys;
    try {
      keys = await _recipientKeys(_recipients());
    } on Object {
      keys = null;
    }
    if (!mounted || run != _keyRun) return;
    setState(() => _canEncrypt = keys != null);
  }

  Widget suggestions(TextEditingController field) => AddressSuggestions(
    key: ValueKey(field),
    controller: field,
    accountId: _accountId,
    skip: {
      for (final a in ref.read(accountsProvider).value ?? const <MailAccount>[])
        a.email.toLowerCase(),
    },
  );

  @override
  void dispose() {
    _keyCheck?.cancel();
    for (final c in [_to, _cc, _bcc, _subject, _body]) {
      c.dispose();
    }
    for (final f in [_toFocus, _ccFocus, _bccFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _changed =>
      _to.text != formatAddresses(widget.draft.to) ||
      _cc.text != formatAddresses(widget.draft.cc) ||
      _bcc.text != formatAddresses(widget.draft.bcc) ||
      _subject.text != widget.draft.subject ||
      _body.text != widget.draft.text ||
      _files.length != widget.draft.files.length ||
      // Taken back from the outbox: kept in Drafts unless thrown away.
      (widget.draft.draftId != null && !widget.draft.inDrafts) ||
      _forwarded.length != widget.draft.forwarded.length ||
      // A saved draft moved to another sending account.
      (_savedIn != null && _accountId != _savedIn);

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

  String _idFor(MailAccount from) => _messageId ??=
      widget.draft.draftId ?? MailSender.newMessageId(from.email);

  OutgoingMessage _message(
    MailAccount from, {
    required List<MailAddress> to,
    required List<MailAddress> cc,
    required List<MailAddress> bcc,
  }) => OutgoingMessage(
    from: MailAddress(from.email, from.displayName),
    to: to,
    cc: cc,
    bcc: bcc,
    subject: _subject.text.trim(),
    text: _body.text,
    inReplyTo: widget.draft.inReplyTo,
    references: widget.draft.references,
    attachments: [..._files],
    messageIdHeader: _idFor(from),
  );

  String _failureText(AppL10n l, Object e) => e is MailException
      ? switch (e.failure) {
          MailFailure.offline => l.sendFailedOffline,
          MailFailure.signIn => l.sendFailedSignIn,
          MailFailure.certificate => l.sendFailedCertificate,
          MailFailure.server => l.sendFailedServer(e.detail),
        }
      : e is PgpMissingKeys
      ? l.encryptNeedsKeys
      : l.sendFailedServer('');

  /// Back: unchanged leaves; anything written is saved to Drafts first.
  Future<void> _leave(MailAccount? from) async {
    final l = context.l10n;
    if (!_changed || from == null) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() => _sending = true);
    try {
      final sender = ref.read(mailSenderProvider);
      // Files of a forward or of an opened draft come along as bytes: the
      // message they were in may be gone after this save.
      final carried = await sender.withForwarded(
        _message(from, to: const [], cc: const [], bcc: const []),
        _forwarded,
      );
      _files
        ..clear()
        ..addAll(carried.attachments);
      _forwarded.clear();
      await sender.saveDraft(
        from.id,
        _message(
          from,
          to: parseAddresses(_to.text).valid,
          cc: parseAddresses(_cc.text).valid,
          bcc: parseAddresses(_bcc.text).valid,
        ),
      );
      // Saved under another account before: that copy goes.
      final before = _savedIn;
      if (before != null && before != from.id) {
        unawaited(sender.deleteDraft(before, _idFor(from)).catchError((_) {}));
      }
      _savedIn = from.id;
      if (!mounted) return;
      showSnack(context, l.draftSaved);
      Navigator.of(context).pop(false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      final discard = await confirm(
        context,
        title: l.draftNotSaved,
        body: _failureText(l, e),
        action: l.discardAction,
        destructive: true,
      );
      if (discard && mounted) Navigator.of(context).pop(false);
    }
  }

  /// Throws the message away, and its saved draft with it.
  Future<void> _discard(MailAccount? from) async {
    final l = context.l10n;
    if (_changed || _savedIn != null) {
      final ok = await confirm(
        context,
        title: l.discardTitle,
        body: l.discardBody,
        action: l.discardAction,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    final savedIn = _savedIn;
    if (savedIn != null && from != null) {
      unawaited(
        ref
            .read(mailSenderProvider)
            .deleteDraft(savedIn, _idFor(from))
            .catchError((_) {}),
      );
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  Future<void> _insertTemplate() async {
    final l = context.l10n;
    final templates = sortedTemplates(
      await ref.read(templateListProvider).all(),
    );
    if (!mounted) return;
    if (templates.isEmpty) {
      showSnack(context, l.noTemplates);
      return;
    }
    final picked = await showModalBottomSheet<MailTemplate>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final t in templates)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(t.name),
                subtitle: t.subject.isEmpty
                    ? null
                    : Text(t.subject, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.of(context).pop(t),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (_subject.text.trim().isEmpty) _subject.text = picked.subject;
      // At the cursor, or at the top (above a quote).
      final text = _body.text;
      final at = _body.selection.isValid ? _body.selection.start : 0;
      _body.value = TextEditingValue(
        text: text.replaceRange(at, at, picked.text),
        selection: TextSelection.collapsed(offset: at + picked.text.length),
      );
    });
  }

  Future<void> _saveTemplate() async {
    final l = context.l10n;
    final name = await askText(
      context,
      title: l.saveAsTemplate,
      label: l.templateName,
      initial: _subject.text.trim(),
      action: l.save,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await ref
        .read(templateListProvider)
        .save(
          MailTemplate.create(
            name: name.trim(),
            subject: _subject.text,
            text: _body.text,
          ),
        );
    if (mounted) showSnack(context, l.templateSaved(name.trim()));
  }

  /// [message] with the sender's key offered (Autocrypt) and, when
  /// [_encrypt], encrypted to every recipient.
  Future<OutgoingMessage> _protect(
    MailAccount from,
    OutgoingMessage message,
  ) async {
    final keys = ref.read(pgpKeysProvider);
    final encrypt = _encrypt;
    final own = await keys.ensureOwn(from);
    var out = message.withPgp(autocrypt: PgpKeys.autocryptOf(own));
    if (!encrypt) return out;
    final recipientKeys = await _recipientKeys([
      ...message.to,
      ...message.cc,
      ...message.bcc,
    ]);
    if (recipientKeys == null) throw const PgpMissingKeys();
    out = await keys.encrypt(out, recipients: recipientKeys, sender: own);
    return out;
  }

  Future<void> _send(MailAccount from, {DateTime? at}) async {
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
    final sender = ref.read(mailSenderProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final undoLabel = l.undoAction;
    final text = at != null
        ? l.sendLaterQueued(
            DateFormat.MMMEd(
              Localizations.localeOf(context).toLanguageTag(),
            ).add_Hm().format(at),
          )
        : l.sending;
    final OutgoingMessage message;
    final int undo;
    try {
      // Files of a forward are fetched now: the outbox sends without the
      // original message.
      message = await _protect(
        from,
        await sender.withForwarded(
          _message(from, to: to.valid, cc: cc.valid, bcc: bcc.valid),
          _forwarded,
        ),
      );
      undo = (await ref.read(mailPrefsProvider.future)).undoSeconds;
      final now = clock.now();
      final entry = OutboxEntry(
        id: const Uuid().v4(),
        account: from,
        message: message,
        sendAt: at ?? now.add(Duration(seconds: undo)),
        queuedAt: now,
        later: at != null,
      );
      final outbox = ref.read(outboxProvider.notifier);
      await outbox.queue(entry);
      // Queued: the saved draft goes. If that fails, it can be deleted by
      // hand.
      final savedIn = _savedIn;
      if (savedIn != null) {
        unawaited(
          sender
              .deleteDraft(savedIn, message.messageIdHeader!)
              .catchError((_) {}),
        );
      }
      if (!mounted) return;
      navigator.pop(true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            duration: Duration(seconds: at == null && undo > 0 ? undo : 4),
            persist: false,
            action: at == null && undo > 0
                ? SnackBarAction(
                    label: undoLabel,
                    onPressed: () async {
                      final back = await outbox.takeBack(entry.id);
                      if (back == null) return;
                      await navigator.push<bool>(
                        MaterialPageRoute(
                          builder: (_) => ComposePage(
                            accountId: back.account.id,
                            mode: widget.mode,
                            draft: draftOfQueued(back.message),
                          ),
                        ),
                      );
                    },
                  )
                : null,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, _failureText(l, e));
    }
  }

  /// Asks when, then queues the message for that time.
  Future<void> _sendLater(MailAccount from) async {
    final at = await pickSendTime(context);
    if (at == null || !mounted) return;
    await _send(from, at: at);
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
      // Back saves what was written to Drafts; never while sending.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _sending) return;
        _leave(from);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            IconButton(
              tooltip: l.discardAction,
              icon: const Icon(Icons.delete_outline),
              onPressed: _sending ? null : () => _discard(from),
            ),
            IconButton(
              tooltip: l.attachAction,
              icon: const Icon(Icons.attach_file),
              onPressed: _sending ? null : _attach,
            ),
            IconButton(
              tooltip: l.sendLater,
              icon: const Icon(Icons.schedule_send_outlined),
              onPressed: _sending || from == null
                  ? null
                  : () => _sendLater(from),
            ),
            IconButton(
              tooltip: l.sendAction,
              icon: const Icon(Icons.send),
              onPressed: _sending || from == null ? null : () => _send(from),
            ),
            PopupMenuButton<String>(
              key: const Key('compose-menu'),
              enabled: !_sending,
              onSelected: (choice) => switch (choice) {
                'insert' => _insertTemplate(),
                _ => _saveTemplate(),
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'insert', child: Text(l.insertTemplate)),
                PopupMenuItem(value: 'save', child: Text(l.saveAsTemplate)),
              ],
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
                focusNode: _toFocus,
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
              if (_typingIn == _to) suggestions(_to),
              if (_showCc) ...[
                TextField(
                  key: const Key('compose-cc'),
                  controller: _cc,
                  focusNode: _ccFocus,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: l.ccLabel,
                    errorText: _ccError,
                    errorMaxLines: 3,
                  ),
                ),
                if (_typingIn == _cc) suggestions(_cc),
                TextField(
                  key: const Key('compose-bcc'),
                  controller: _bcc,
                  focusNode: _bccFocus,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: l.bccLabel,
                    errorText: _bccError,
                    errorMaxLines: 3,
                  ),
                ),
                if (_typingIn == _bcc) suggestions(_bcc),
              ],
              TextField(
                key: const Key('compose-subject'),
                controller: _subject,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: l.subjectLabel),
              ),
              _EncryptRow(
                canEncrypt: _canEncrypt,
                on: _encrypt,
                onChanged: _sending
                    ? null
                    : (v) => setState(() => _encryptChoice = v),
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

/// Asks when a message should go: a few usual times, or any day and time.
/// Null when the user closes it.
Future<DateTime?> pickSendTime(BuildContext context, {DateTime? now}) =>
    pickLaterTime(context, now: now);

/// Asks until when to snooze: later today and this evening too.
Future<DateTime?> pickSnoozeTime(BuildContext context, {DateTime? now}) =>
    pickLaterTime(context, now: now, snooze: true);

/// A time ahead: a few usual ones, or any day and time. Null when the
/// user closes it.
Future<DateTime?> pickLaterTime(
  BuildContext context, {
  DateTime? now,
  bool snooze = false,
}) async {
  final l = context.l10n;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final base = now ?? clock.now();
  final choices = sendLaterChoices(
    base,
    weekStart: locale.startsWith('he') ? DateTime.sunday : DateTime.monday,
  );
  final format = DateFormat.MMMEd(locale).add_Hm();
  final ({DateTime? laterToday, DateTime? thisEvening}) today = snooze
      ? snoozeTodayChoices(base)
      : (laterToday: null, thisEvening: null);
  final picked = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                snooze ? l.snoozeUntil : l.sendLater,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final (label, at) in [
              if (today.laterToday case final at? when at != today.thisEvening)
                (l.snoozeLaterToday, at),
              if (today.thisEvening case final at?) (l.snoozeThisEvening, at),
              (l.sendLaterTomorrowMorning, choices.tomorrowMorning),
              (l.sendLaterTomorrowAfternoon, choices.tomorrowAfternoon),
              (l.sendLaterNextWeek, choices.nextWeek),
            ])
              ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: Text(label),
                trailing: Text(format.format(at)),
                onTap: () => Navigator.of(ctx).pop(at),
              ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_outlined),
              title: Text(l.sendLaterPick),
              onTap: () => Navigator.of(ctx).pop('pick'),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked is DateTime) return picked;
  if (picked != 'pick' || !context.mounted) return null;
  final day = await showDatePicker(
    context: context,
    initialDate: base,
    firstDate: DateTime(base.year, base.month, base.day),
    lastDate: base.add(const Duration(days: 365)),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(base.add(const Duration(hours: 1))),
  );
  if (time == null || !context.mounted) return null;
  final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  if (!at.isAfter(base)) {
    showSnack(context, l.sendLaterPast);
    return null;
  }
  return at;
}

/// The usual send-later times from [now]: tomorrow 8:00 and 13:00, and
/// 8:00 on the next [weekStart] (Sunday in Hebrew, Monday otherwise).
({DateTime tomorrowMorning, DateTime tomorrowAfternoon, DateTime nextWeek})
sendLaterChoices(DateTime now, {int weekStart = DateTime.monday}) {
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 8);
  final ahead = (weekStart - now.weekday + 7) % 7;
  return (
    tomorrowMorning: tomorrow,
    tomorrowAfternoon: DateTime(now.year, now.month, now.day + 1, 13),
    nextWeek: DateTime(
      now.year,
      now.month,
      now.day + (ahead == 0 ? 7 : ahead),
      8,
    ),
  );
}

/// Thrown when a recipient's key went missing between the check and the
/// send.
class PgpMissingKeys implements Exception {
  const PgpMissingKeys();
}

/// Encrypted or not, and the switch for it.
class _EncryptRow extends StatelessWidget {
  const _EncryptRow({
    required this.canEncrypt,
    required this.on,
    required this.onChanged,
  });

  final bool canEncrypt;
  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return SwitchListTile(
      key: const Key('compose-encrypt'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      secondary: Icon(
        on ? Icons.lock : Icons.lock_open_outlined,
        color: on ? theme.colorScheme.primary : null,
      ),
      title: Text(on ? l.encryptOn : l.encryptOff),
      subtitle: canEncrypt ? null : Text(l.encryptNeedsKeys),
      value: on,
      onChanged: canEncrypt ? onChanged : null,
    );
  }
}
