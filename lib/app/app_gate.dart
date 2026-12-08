import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../ui/home_page.dart';
import '../widget/home_widget.dart';
import 'email_links.dart';

/// The shared account gate ([ZtAccountGate]) around Mail.
///
/// Mail needs an account (the mailbox and its keys live with it), so
/// there is no "Use without an account" here: sign in, unlock with the
/// password or biometrics, recovery key first.
class AppGate extends ConsumerWidget {
  const AppGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ZtAccountGate(
    allowLocal: false,
    emailRedirectTo: EmailLinks.confirmed,
    passwordResetRedirectTo: EmailLinks.passwordReset,
    // Nothing of the account stays on the home screen.
    onSignedOut: () => ref.read(widgetHostProvider).clear(),
    home: (_) => const MailHome(),
  );
}

/// [PasswordRecovery] that also sees a reset link which signed in before
/// anything listened: a link that starts the app can finish signing in
/// first ([EmailLinks.recoveryPending]).
class MailPasswordRecovery extends PasswordRecovery {
  @override
  bool build() {
    final listening = super.build();
    return listening || EmailLinks.recoveryPending;
  }

  @override
  void done() {
    EmailLinks.recoveryPending = false;
    super.done();
  }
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
