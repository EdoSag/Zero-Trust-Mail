import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../l10n/l10n.dart';
import 'account_page.dart';
import 'accounts_page.dart';
import 'mailbox_page.dart';
import 'settings_page.dart';

/// The mailbox once an account exists; before that, the welcome screen
/// that adds the first one.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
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
