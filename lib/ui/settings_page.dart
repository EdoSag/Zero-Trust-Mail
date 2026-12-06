import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/accounts_store.dart';
import '../app/mail_prefs.dart';
import '../l10n/l10n.dart';
import '../notify/notify_providers.dart';
import '../spam/spam_providers.dart';
import '../suite/suite_host.dart';
import 'common.dart';
import 'encryption_page.dart';
import 'rules_page.dart';
import 'templates_page.dart';
import '../widget/home_widget.dart';

/// The shared Zero-Trust settings screen, with Mail's own rows on top.
class MailSettingsPage extends ConsumerWidget {
  const MailSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtSettingsPage(
      appSection: const [
        MailViewSwitches(),
        BlockedSendersTile(),
        EncryptionTile(),
        TemplatesTile(),
        RulesTile(),
        NewMailSwitches(),
        WidgetDetailsSwitch(),
      ],
      showSyncStatus: true,
      onSignedOut: () => Navigator.of(context).popUntil((r) => r.isFirst),
      onOpenUrl: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy'),
      termsUrl: Uri.parse('https://zerotrust.bz/terms'),
      supportUrl: Uri.parse('https://zerotrust.bz/support'),
    );
  }
}

/// How the message lists look.
class MailViewSwitches extends ConsumerWidget {
  const MailViewSwitches({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final prefs = ref.watch(mailPrefsProvider).value;
    final notifier = ref.read(mailPrefsProvider.notifier);
    String undoLabel(int s) => s == 0 ? l.undoOff : l.undoSeconds(s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.forum_outlined),
          title: Text(l.conversationsSetting),
          subtitle: Text(l.conversationsSettingHint),
          value: prefs?.conversations ?? true,
          onChanged: prefs == null
              ? null
              : (on) => notifier.change((p) => p.copyWith(conversations: on)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.web_outlined),
          title: Text(l.formattedSetting),
          subtitle: Text(l.formattedSettingHint),
          value: prefs?.formatted ?? true,
          onChanged: prefs == null
              ? null
              : (on) => notifier.change((p) => p.copyWith(formatted: on)),
        ),
        SwitchListTile(
          key: const Key('contacts-lookup'),
          secondary: const Icon(Icons.contacts_outlined),
          title: Text(l.contactsLookupSetting),
          subtitle: Text(l.contactsLookupHint),
          value: prefs?.contactsLookup ?? false,
          onChanged: prefs == null
              ? null
              : (on) async {
                  if (on && !await ref.read(suiteHostProvider).askContacts()) {
                    if (context.mounted) {
                      showSnack(context, l.contactsLookupDenied);
                    }
                    return;
                  }
                  await notifier.change((p) => p.copyWith(contactsLookup: on));
                },
        ),
        ListTile(
          leading: const Icon(Icons.undo),
          title: Text(l.undoSetting),
          subtitle: Text(
            '${l.undoSettingHint}: ${undoLabel(prefs?.undoSeconds ?? 5)}',
          ),
          enabled: prefs != null,
          onTap: () async {
            final picked = await showModalBottomSheet<int>(
              context: context,
              showDragHandle: true,
              builder: (ctx) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final s in MailPrefs.undoChoices)
                      ListTile(
                        title: Text(undoLabel(s)),
                        trailing: s == prefs?.undoSeconds
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.of(ctx).pop(s),
                      ),
                  ],
                ),
              ),
            );
            if (picked != null) {
              await notifier.change((p) => p.copyWith(undoSeconds: picked));
            }
          },
        ),
      ],
    );
  }
}

/// New-mail notifications on or off, and how much they say.
class NewMailSwitches extends ConsumerWidget {
  const NewMailSwitches({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final settings = ref.watch(newMailNotifyProvider).value;
    final on = settings?.on ?? false;
    final accounts = ref.watch(accountsProvider).value;
    final notifier = ref.read(newMailNotifyProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: Text(l.notifySetting),
          subtitle: Text(l.notifySettingHint),
          value: on,
          onChanged: settings == null || accounts == null
              ? null
              : (value) async {
                  final ok = await notifier.setOn(
                    value,
                    accounts: accounts,
                    language: Localizations.localeOf(context).languageCode,
                  );
                  if (!ok && context.mounted) {
                    showSnack(context, l.notifyRefused);
                  }
                },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_outlined),
          title: Text(l.notifyDetails),
          subtitle: Text(l.notifyDetailsHint),
          value: settings?.details ?? false,
          onChanged: on ? notifier.setDetails : null,
        ),
      ],
    );
  }
}

/// What the home screen widget may show (the suite's W3 switch).
class WidgetDetailsSwitch extends ConsumerWidget {
  const WidgetDetailsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final on = ref.watch(widgetDetailsProvider).value;
    return SwitchListTile(
      key: const Key('widget-details'),
      secondary: const Icon(Icons.widgets_outlined),
      title: Text(l.widgetDetails),
      subtitle: Text(l.widgetDetailsHint),
      value: on ?? false,
      onChanged: on == null
          ? null
          : ref.read(widgetDetailsProvider.notifier).set,
    );
  }
}

/// Opens the list of blocked senders.
class BlockedSendersTile extends ConsumerWidget {
  const BlockedSendersTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final count = ref.watch(spamProvider).value?.blocked.length ?? 0;
    return ListTile(
      leading: const Icon(Icons.block),
      title: Text(l.blockedSenders),
      subtitle: Text(l.blockedSendersHint),
      trailing: count > 0 ? Text('$count') : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const BlockedSendersPage()),
      ),
    );
  }
}

class BlockedSendersPage extends ConsumerWidget {
  const BlockedSendersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final blocked = [...?ref.watch(spamProvider).value?.blocked]..sort();
    return Scaffold(
      appBar: AppBar(title: Text(l.blockedSenders)),
      body: blocked.isEmpty
          ? Center(child: Text(l.blockedNone))
          : ListView(
              children: [
                for (final b in blocked)
                  ListTile(
                    leading: const Icon(Icons.block),
                    title: Text(b, overflow: TextOverflow.ellipsis),
                    trailing: TextButton(
                      onPressed: () =>
                          ref.read(spamProvider.notifier).unblock(b),
                      child: Text(l.unblock),
                    ),
                  ),
              ],
            ),
    );
  }
}
