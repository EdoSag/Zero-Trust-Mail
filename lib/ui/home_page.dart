import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../l10n/l10n.dart';
import '../notify/notify_providers.dart';
import '../outbox/outbox_providers.dart';
import 'account_page.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'mailbox_page.dart';
import 'outbox_page.dart';
import 'settings_page.dart';
import '../widget/home_widget.dart';

/// The mailbox once an account exists; before that, the welcome screen
/// that adds the first one.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    // New-mail notifications keep their phone-only copy of the accounts
    // (and the language their words are in) up to date.
    final language = Localizations.localeOf(context).languageCode;
    ref.listen(accountsProvider, (_, next) {
      if (next.value case final accounts?) {
        ref
            .read(newMailNotifyProvider.notifier)
            .accountsChanged(accounts, language);
        // A removed account leaves the home screen widget too.
        ref.read(widgetHostProvider).keepOnly({for (final a in accounts) a.id});
      }
    });
    // The outbox sends what is due from the moment the app opens.
    ref.listen(outboxProvider, (_, _) {});
    ref.listen(outboxEventsProvider, (_, next) {
      if (next.value case OutboxFailed(
        :final entry,
      ) when entry.attempts == 1 || entry.held) {
        showSnack(context, l.outboxFailedSnack(outboxReason(l, entry.failure)));
      }
    });
    final list = ref.watch(accountsProvider).value;
    if (list != null && list.isNotEmpty) return MailboxPage(accounts: list);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ZT Mail'),
        actions: [
          IconButton(
            tooltip: l.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MailSettingsPage()),
            ),
          ),
        ],
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : NoAccounts(
              onAdd: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AccountPage()),
              ),
            ),
    );
  }
}
