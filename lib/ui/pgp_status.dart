import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';

/// Says whether [body] came encrypted, and what its signature says.
class PgpStatusLine extends StatelessWidget {
  const PgpStatusLine({super.key, required this.body});
  final MessageBody body;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    if (body.pgp != null && !body.decrypted) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: const Icon(Icons.lock_outline),
          title: Text(l.pgpLockedTitle),
          subtitle: Text(l.pgpLockedBody),
        ),
      );
    }
    final signature = body.signature;
    if (signature == null) return const SizedBox.shrink();
    final bad = signature == PgpSignature.bad;
    final color = bad ? theme.colorScheme.error : theme.colorScheme.primary;
    final note = switch (signature) {
      PgpSignature.verified => l.pgpSigned,
      PgpSignature.unknownKey => l.pgpSignedUnknown,
      PgpSignature.bad => l.pgpSignedBad,
      PgpSignature.none => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              [l.pgpEncrypted, ?note].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: bad ? theme.colorScheme.error : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
