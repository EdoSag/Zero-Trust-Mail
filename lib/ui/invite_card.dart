import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../accounts/accounts_store.dart';
import '../attachments/attachment_files.dart';
import '../l10n/l10n.dart';
import '../outbox/outbox.dart';
import '../outbox/outbox_providers.dart';
import '../protocol/mail_backend.dart';
import '../suite/invite.dart';
import 'common.dart';

/// When an invite's event is, in the reader's words and time.
String inviteWhen(BuildContext context, Invite invite) {
  final l = context.l10n;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final start = invite.start;
  if (start == null) return '';
  final day = DateFormat.yMMMEd(locale);
  final time = DateFormat.Hm(locale);
  final end = invite.end;
  if (start.allDay) {
    // The end day is not part of it.
    final last = end?.at.subtract(const Duration(days: 1));
    return last == null || !last.isAfter(start.at)
        ? '${day.format(start.at)} · ${l.inviteAllDay}'
        : '${day.format(start.at)} – ${day.format(last)}';
  }
  if (start.zone != null) {
    // A zone the invite didn't describe: its own clock, named.
    return '${day.format(start.at)} ${time.format(start.at)}'
        '${end == null ? '' : '–${time.format(end.at)}'} (${start.zone})';
  }
  final from = start.at.toLocal();
  final to = end?.at.toLocal();
  if (to == null) return '${day.format(from)} ${time.format(from)}';
  final sameDay =
      from.year == to.year && from.month == to.month && from.day == to.day;
  return sameDay
      ? '${day.format(from)} ${time.format(from)}–${time.format(to)}'
      : '${day.format(from)} ${time.format(from)} – '
            '${day.format(to)} ${time.format(to)}';
}

/// A calendar invite inside a message: what, when and where, the answer,
/// and adding it to ZT Calendar.
class InviteCard extends ConsumerStatefulWidget {
  const InviteCard({
    super.key,
    required this.invite,
    required this.accountId,
    required this.message,
  });

  final Invite invite;
  final String accountId;
  final MessageSummary message;

  @override
  ConsumerState<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends ConsumerState<InviteCard> {
  InviteAnswer? _answered;
  bool _sending = false;

  Future<void> _answer(InviteAnswer answer) async {
    final l = context.l10n;
    final invite = widget.invite;
    final organizer = invite.organizer;
    final accounts = ref.read(accountsProvider).value ?? const [];
    final account = accounts.where((a) => a.id == widget.accountId).firstOrNull;
    if (organizer == null || account == null) {
      showSnack(context, l.inviteNoOrganizer);
      return;
    }
    setState(() => _sending = true);
    // Answer as the address the invite went to, when it is this account's.
    final me = invite.attendee(account.email)?.email ?? account.email;
    final now = clock.now();
    final reply = invite.reply(
      me: me,
      myName: account.displayName,
      answer: answer,
      now: now,
    );
    final title = invite.summary.isEmpty
        ? widget.message.subject
        : invite.summary;
    final (subject, text) = switch (answer) {
      InviteAnswer.accepted => (
        l.inviteAcceptedSubject(title),
        l.inviteAcceptedText(
          account.displayName.isEmpty ? me : account.displayName,
        ),
      ),
      InviteAnswer.tentative => (
        l.inviteMaybeSubject(title),
        l.inviteMaybeText(
          account.displayName.isEmpty ? me : account.displayName,
        ),
      ),
      InviteAnswer.declined => (
        l.inviteDeclinedSubject(title),
        l.inviteDeclinedText(
          account.displayName.isEmpty ? me : account.displayName,
        ),
      ),
    };
    try {
      await ref
          .read(outboxProvider.notifier)
          .queue(
            OutboxEntry(
              id: const Uuid().v4(),
              account: account,
              message: OutgoingMessage(
                from: MailAddress(me, account.displayName),
                to: [MailAddress(organizer.email, organizer.name)],
                subject: subject,
                text: text,
                inReplyTo: widget.message.messageIdHeader,
                references: [
                  ...widget.message.references,
                  ?widget.message.messageIdHeader,
                ],
                attachments: [
                  OutgoingAttachment(
                    fileName: 'invite.ics',
                    mimeType: 'text/calendar; method=REPLY',
                    bytes: utf8.encode(reply),
                  ),
                ],
              ),
              sendAt: now,
              queuedAt: now,
            ),
          );
      if (!mounted) return;
      setState(() => _answered = answer);
      showSnack(context, l.inviteAnswerSent);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _addToCalendar() async {
    final l = context.l10n;
    final outcome = await ref
        .read(attachmentFilesProvider)
        .open('invite.ics', 'text/calendar', utf8.encode(widget.invite.raw));
    if (!mounted) return;
    switch (outcome) {
      case OpenOutcome.opened:
        break;
      case OpenOutcome.noApp:
        showSnack(context, l.inviteNoCalendar);
      case OpenOutcome.failed:
        showSnack(context, l.attachmentOpenFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final invite = widget.invite;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final email = accounts
        .where((a) => a.id == widget.accountId)
        .firstOrNull
        ?.email;
    final mine = email == null ? null : invite.attendee(email);
    final answered = _answered ?? InviteAnswer.of(mine?.partstat);
    final canceled = invite.method == InviteMethod.cancel;
    final asks = invite.method == InviteMethod.request && !canceled;
    final when = inviteWhen(context, invite);
    return Card(
      key: const Key('invite-card'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  canceled ? Icons.event_busy_outlined : Icons.event_outlined,
                  color: canceled ? theme.colorScheme.error : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    invite.summary.isEmpty ? l.invite : invite.summary,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (canceled)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l.inviteCanceled,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            if (when.isNotEmpty) _line(Icons.schedule_outlined, when),
            if (invite.location.isNotEmpty)
              _line(Icons.place_outlined, invite.location),
            if (invite.organizer case final o?)
              _line(Icons.person_outline, l.inviteOrganizer(o.label)),
            if (invite.attendees.length > 1)
              _line(
                Icons.group_outlined,
                l.inviteGuests(invite.attendees.length),
              ),
            if (asks) ...[
              const SizedBox(height: 8),
              Text(
                answered == null
                    ? l.inviteGoing
                    : l.inviteYouAnswered(switch (answered) {
                        InviteAnswer.accepted => l.inviteYes,
                        InviteAnswer.tentative => l.inviteMaybe,
                        InviteAnswer.declined => l.inviteNo,
                      }),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final (a, label) in [
                    (InviteAnswer.accepted, l.inviteYes),
                    (InviteAnswer.tentative, l.inviteMaybe),
                    (InviteAnswer.declined, l.inviteNo),
                  ])
                    ChoiceChip(
                      key: Key('invite-${a.name}'),
                      label: Text(label),
                      selected: answered == a,
                      onSelected: _sending ? null : (_) => _answer(a),
                    ),
                ],
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const Key('invite-add'),
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text(canceled ? l.inviteOpenCalendar : l.inviteAdd),
                onPressed: _addToCalendar,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
