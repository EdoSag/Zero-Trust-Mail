import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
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
import 'widget/home_widget.dart';

/// The core's start (ztRunApp): the language picked in Settings, the
/// account server and the links in account emails (ZtEmailLinks), all
/// before the first frame, then the app. The background entry points below
/// start on their own, with no screen and no account.
Future<void> main() => ztRunApp(
  config: mailAppConfig,
  beforeStart: () => dotenv.load(fileName: '.env'),
  server: () => ZtServer.fromEnv(dotenv.env),
  prepare: () {
    // Attachments opened last time are not kept around.
    unawaited(DeviceAttachmentFiles().clearOpened());
    return const [];
  },
  app: const ZeroTrustMailApp(),
);

/// The new-mail check, started by Android about every 15 minutes with no
/// screen (ChannelNotifyHost.newMailJob). No Zero-Trust account and no
/// vault: it uses the phone-only copy of the mail accounts and their
/// passwords.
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
/// closed (ChannelOutboxScheduler.job): sends it with the phone-only
/// passwords.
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

class ZeroTrustMailApp extends StatelessWidget {
  const ZeroTrustMailApp({super.key, this.home = const AppGate()});

  final Widget home;

  @override
  Widget build(BuildContext context) => ZtAppFrame(
    // On-device task switcher label; the store name is Zero-Trust Mail.
    title: 'ZT Mail',
    localizationsDelegates: const [AppL10n.delegate],
    home: home,
  );
}
