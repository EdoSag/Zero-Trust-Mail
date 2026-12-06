import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../compose/draft.dart';
import '../l10n/l10n.dart';
import '../outbox/outbox.dart';
import '../outbox/outbox_providers.dart';
import '../protocol/mail_backend.dart';
import 'common.dart';
import 'compose_page.dart';

/// Why a send failed, in a few words.
String outboxReason(AppL10n l, MailFailure? failure) => switch (failure) {
  MailFailure.signIn => l.outboxReasonSignIn,
  MailFailure.certificate => l.outboxReasonCertificate,
  MailFailure.server => l.outboxReasonServer,
  MailFailure.offline || null => l.outboxReasonOffline,
};

/// What an outbox row says about [e] at [now].
String outboxStatus(BuildContext context, OutboxEntry e, DateTime now) {
  final l = context.l10n;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final local = e.sendAt.toLocal();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  final time =
      (sameDay ? DateFormat.Hm(locale) : DateFormat.MMMEd(locale).add_Hm())
          .format(local);
  if (e.sendingAt(now)) return l.sending;
  if (e.held) return l.outboxHeld(outboxReason(l, e.failure));
  if (e.failure != null) {
    return l.outboxRetry(outboxReason(l, e.failure), time);
  }
  return l.outboxSendsAt(time);
}

/// Messages waiting to go: sent later, or not sent yet.
class OutboxPage extends ConsumerWidget {
  const OutboxPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final entries = ref.watch(outboxProvider);
    final list = entries.value ?? const <OutboxEntry>[];
    final now = clock.now();
    return Scaffold(
      appBar: AppBar(title: Text(l.outbox)),
      body: entries.isLoading && list.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
          ? Center(child: Text(l.outboxEmpty))
          : ListView(
              children: [
                for (final e in list)
                  _OutboxRow(key: ValueKey(e.id), entry: e, now: now),
              ],
            ),
    );
  }
}

class _OutboxRow extends ConsumerWidget {
  const _OutboxRow({super.key, required this.entry, required this.now});
  final OutboxEntry entry;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final m = entry.message;
    final to = [...m.to, ...m.cc, ...m.bcc].map((a) => a.label).join(', ');
    final outbox = ref.read(outboxProvider.notifier);
    final failed = entry.failure != null;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              to.isEmpty ? m.from.email : to,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
            Text(
              m.subject.isEmpty ? l.noSubject : m.subject,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              outboxStatus(context, entry, now),
              style: theme.textTheme.bodySmall?.copyWith(
                color: failed ? theme.colorScheme.error : null,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () async {
                    final ok = await confirm(
                      context,
                      title: l.outboxDeleteTitle,
                      body: l.outboxDeleteBody,
                      action: l.deleteAction,
                      destructive: true,
                    );
                    if (!ok) return;
                    final gone = await outbox.takeBack(entry.id);
                    if (gone != null && context.mounted) {
                      showSnack(context, l.outboxDeleted);
                    }
                  },
                  child: Text(l.deleteAction),
                ),
                TextButton(
                  onPressed: () async {
                    final back = await outbox.takeBack(entry.id);
                    if (back == null || !context.mounted) return;
                    await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => ComposePage(
                          accountId: back.account.id,
                          draft: draftOfQueued(back.message),
                        ),
                      ),
                    );
                  },
                  child: Text(l.outboxEdit),
                ),
                TextButton(
                  onPressed: () => outbox.sendNow(entry.id),
                  child: Text(l.outboxSendNow),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
