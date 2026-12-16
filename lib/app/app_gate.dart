import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../ui/home_page.dart';
import '../widget/home_widget.dart';
import 'mail_config.dart';

/// The shared account gate ([ZtAccountGate]) around Mail.
///
/// Mail needs an account (the mailbox and its keys live with it), so
/// there is no "Use without an account" here: sign in, unlock with the
/// password or biometrics, recovery key first.
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key});

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> {
  @override
  void initState() {
    super.initState();
    // A reset link that started the app may finish signing in (the core's
    // ZtEmailLinks) after the gate first read whether a reset is waiting,
    // and before it listened for the sign-in. Read it once more after the
    // first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ZtEmailLinks.recoveryPending &&
          !ref.read(ztPasswordRecoveryProvider)) {
        ref.invalidate(ztPasswordRecoveryProvider);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ZtAccountGate(
    allowLocal: false,
    emailRedirectTo: ZtEmailLinks.confirmed,
    passwordResetRedirectTo: ZtEmailLinks.passwordResetFor(mailAppConfig.appId),
    // Nothing of the account stays on the home screen.
    onSignedOut: () => ref.read(widgetHostProvider).clear(),
    home: (_) => const MailHome(),
  );
}

/// Mail once unlocked: keeps the account list and settings in sync.
class MailHome extends ConsumerWidget {
  const MailHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(ztSyncControllerProvider);
    return const HomePage();
  }
}
