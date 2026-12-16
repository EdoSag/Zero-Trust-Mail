import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    final l = context.l10n;
    ZtSettingsRow row(String title, String subtitle, Widget child) =>
        ZtSettingsRow(title: title, subtitle: subtitle, child: child);
    return ZtSettingsPage(
      groups: [
        // Mail's own rows, on the settings home under the app's name as
        // before; search finds them.
        ZtSettingsGroup(
          id: 'mail',
          icon: Icons.mail_outline,
          title: 'ZT Mail',
          inline: true,
          rows: [
            row(
              l.conversationsSetting,
              l.conversationsSettingHint,
              const ConversationsSwitch(),
            ),
            row(
              l.formattedSetting,
              l.formattedSettingHint,
              const FormattedSwitch(),
            ),
            row(
              l.contactsLookupSetting,
              l.contactsLookupHint,
              const ContactsLookupSwitch(),
            ),
            row(l.undoSetting, l.undoSettingHint, const UndoSetting()),
            row(
              l.blockedSenders,
              l.blockedSendersHint,
              const BlockedSendersTile(),
            ),
            row(l.encryptionKeys, l.encryptionKeysHint, const EncryptionTile()),
            row(l.templates, l.templatesHint, const TemplatesTile()),
            row(l.rules, l.rulesHint, const RulesTile()),
            row(l.notifySetting, l.notifySettingHint, const NotifySwitch()),
            row(
              l.notifyDetails,
              l.notifyDetailsHint,
              const NotifyDetailsSwitch(),
            ),
            row(
              l.widgetDetails,
              l.widgetDetailsHint,
              const WidgetDetailsSwitch(),
            ),
          ],
        ),
      ],
      showSyncStatus: true,
      onSignedOut: () => Navigator.of(context).popUntil((r) => r.isFirst),
      privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy'),
      termsUrl: Uri.parse('https://zerotrust.bz/terms'),
      supportUrl: Uri.parse('https://zerotrust.bz/support'),
    );
  }
}

/// How the message lists look: the four rows below, together.
class MailViewSwitches extends StatelessWidget {
  const MailViewSwitches({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ConversationsSwitch(),
      FormattedSwitch(),
      ContactsLookupSwitch(),
      UndoSetting(),
    ],
  );
}

/// Messages grouped by conversation.
class ConversationsSwitch extends ConsumerWidget {
  const ConversationsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final prefs = ref.watch(mailPrefsProvider).value;
    final notifier = ref.read(mailPrefsProvider.notifier);
    return SwitchListTile(
      secondary: const Icon(Icons.forum_outlined),
      title: Text(l.conversationsSetting),
      subtitle: Text(l.conversationsSettingHint),
      value: prefs?.conversations ?? true,
      onChanged: prefs == null
          ? null
          : (on) => notifier.change((p) => p.copyWith(conversations: on)),
    );
  }
}

/// Formatted mail shown as sent.
class FormattedSwitch extends ConsumerWidget {
  const FormattedSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final prefs = ref.watch(mailPrefsProvider).value;
    final notifier = ref.read(mailPrefsProvider.notifier);
    return SwitchListTile(
      secondary: const Icon(Icons.web_outlined),
      title: Text(l.formattedSetting),
      subtitle: Text(l.formattedSettingHint),
      value: prefs?.formatted ?? true,
      onChanged: prefs == null
          ? null
          : (on) => notifier.change((p) => p.copyWith(formatted: on)),
    );
  }
}

/// Address suggestions from ZT Contacts' copy on the phone.
class ContactsLookupSwitch extends ConsumerWidget {
  const ContactsLookupSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final prefs = ref.watch(mailPrefsProvider).value;
    final notifier = ref.read(mailPrefsProvider.notifier);
    return SwitchListTile(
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
    );
  }
}

/// How long Undo stays after sending.
class UndoSetting extends ConsumerWidget {
  const UndoSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final prefs = ref.watch(mailPrefsProvider).value;
    final notifier = ref.read(mailPrefsProvider.notifier);
    String undoLabel(int s) => s == 0 ? l.undoOff : l.undoSeconds(s);
    return ListTile(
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
    );
  }
}

/// New-mail notifications on or off, and how much they say: the two rows
/// below, together.
class NewMailSwitches extends StatelessWidget {
  const NewMailSwitches({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [NotifySwitch(), NotifyDetailsSwitch()],
  );
}

/// New-mail notifications on or off.
class NotifySwitch extends ConsumerWidget {
  const NotifySwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final settings = ref.watch(newMailNotifyProvider).value;
    final accounts = ref.watch(accountsProvider).value;
    final notifier = ref.read(newMailNotifyProvider.notifier);
    return SwitchListTile(
      secondary: const Icon(Icons.notifications_outlined),
      title: Text(l.notifySetting),
      subtitle: Text(l.notifySettingHint),
      value: settings?.on ?? false,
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
    );
  }
}

/// Whether new-mail notifications show the sender and subject.
class NotifyDetailsSwitch extends ConsumerWidget {
  const NotifyDetailsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final settings = ref.watch(newMailNotifyProvider).value;
    final notifier = ref.read(newMailNotifyProvider.notifier);
    return SwitchListTile(
      secondary: const Icon(Icons.visibility_outlined),
      title: Text(l.notifyDetails),
      subtitle: Text(l.notifyDetailsHint),
      value: settings?.details ?? false,
      onChanged: settings?.on ?? false ? notifier.setDetails : null,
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
