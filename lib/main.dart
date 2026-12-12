import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'app/app_gate.dart';
import 'accounts/credential_store.dart';
import 'attachments/attachment_files.dart';
import 'notify/new_mail_check.dart';
import 'notify/notify_host.dart';
import 'outbox/outbox.dart';
import 'outbox/outbox_background.dart';
import 'outbox/outbox_providers.dart';
import 'protocol/imap_backend.dart';
import 'app/mail_config.dart';
import 'l10n/l10n.dart';
import 'app/email_links.dart';
import 'widget/home_widget.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL']!,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY']!,
  );
  unawaited(EmailLinks.listen());
  // Attachments opened last time are not kept around.
  unawaited(DeviceAttachmentFiles().clearOpened());
  // English or Hebrew, as picked in Settings, from the first frame.
  await ZtLanguageController.preload();
  runApp(
    ProviderScope(
      overrides: [
        ztAppConfigProvider.overrideWithValue(mailAppConfig),
        ztPasswordRecoveryProvider.overrideWith(MailPasswordRecovery.new),
      ],
      child: const ZeroTrustMailApp(),
    ),
  );
}

/// The new-mail check, started by Android about every 15 minutes with no
/// screen (MailCheck.kt). No Zero-Trust account and no vault: it uses the
/// phone-only copy of the mail accounts and their passwords.
@pragma('vm:entry-point')
Future<void> newMailCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const host = ChannelNotifyHost();
  try {
    await runNewMailCheck(
      store: SecurePreferencesStore(),
      credentials: SecureCredentialStore(),
      connect: (account, secret) =>
          ImapBackend(account: account, secret: secret),
      host: host,
      widget: const ChannelWidgetHost(),
    );
  } on Object {
    // Tried again at the next check.
  } finally {
    await host.finish();
  }
}

/// The outbox, started by Android when a message is due while the app is
/// closed (MailCheck.kt): sends it with the phone-only passwords.
@pragma('vm:entry-point')
Future<void> outboxSend() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const host = ChannelNotifyHost();
  try {
    await runOutboxInBackground(
      store: FileOutboxStore.standard(),
      credentials: SecureCredentialStore(),
      connect: (account, secret) =>
          ImapBackend(account: account, secret: secret),
      host: host,
      scheduler: const ChannelOutboxScheduler(),
      notifyStore: SecurePreferencesStore(),
    );
  } on Object {
    // Android runs it again (the run was asked for before it started).
  } finally {
    await host.finish();
  }
}

class ZeroTrustMailApp extends ConsumerWidget {
  const ZeroTrustMailApp({super.key, this.home = const AppGate()});

  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtThemeBuilder(
      builder: (context, theme, darkTheme, mode) => MaterialApp(
        // On-device task switcher label; the store name is Zero-Trust Mail.
        title: 'ZT Mail',
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        // English (default) or Hebrew, from Settings → Appearance → Language.
        locale: ref.watch(ztLanguageProvider),
        supportedLocales: ZtLanguages.supported,
        localizationsDelegates: const [
          AppL10n.delegate,
          ...ZtLanguages.delegates,
        ],
        home: ZtSignInHandoffScope(child: home),
        // Any touch on any screen counts as activity for auto-lock.
        builder: (BuildContext context, Widget? child) => Listener(
          onPointerDown: (_) =>
              ref.read(vaultControllerProvider.notifier).touch(),
          child: child,
        ),
      ),
    );
  }
}
