import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../crypto/pgp_keys.dart';
import '../l10n/l10n.dart';
import 'common.dart';

/// A fingerprint in groups of four, as other apps show it.
String groupedFingerprint(String fpr) => [
  for (var i = 0; i < fpr.length; i += 4)
    fpr.substring(i, i + 4 > fpr.length ? fpr.length : i + 4),
].join(' ');

class EncryptionTile extends StatelessWidget {
  const EncryptionTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListTile(
      leading: const Icon(Icons.key_outlined),
      title: Text(l.encryptionKeys),
      subtitle: Text(l.encryptionKeysHint),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const EncryptionPage())),
    );
  }
}

/// The user's own keys, one per address, and the keys of others.
class EncryptionPage extends ConsumerStatefulWidget {
  const EncryptionPage({super.key});

  @override
  ConsumerState<EncryptionPage> createState() => _EncryptionPageState();
}

class _EncryptionPageState extends ConsumerState<EncryptionPage> {
  final _making = <String>{};

  Future<void> _addKey() async {
    final l = context.l10n;
    final pasted = await showDialog<String>(
      context: context,
      builder: (context) => const _PasteKeyDialog(),
    );
    if (pasted == null || pasted.trim().isEmpty || !mounted) return;
    final added = await ref.read(pgpKeysProvider).addManual(pasted);
    if (!mounted) return;
    showSnack(
      context,
      added == null ? l.publicKeyInvalid : l.publicKeyAdded(added.email),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final own = {
      for (final k in ref.watch(ownKeysProvider).value ?? const []) k.email: k,
    };
    final peers = [...?ref.watch(peerKeysProvider).value?.values]
      ..sort((a, b) => a.email.compareTo(b.email));
    return Scaffold(
      appBar: AppBar(title: Text(l.encryptionKeys)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(l.encryptionIntro, style: theme.textTheme.bodyMedium),
          ),
          ListTile(title: Text(l.yourKeys, style: theme.textTheme.titleSmall)),
          for (final a in accounts)
            if (own[a.email.toLowerCase()] case final key?)
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: Text(a.email),
                subtitle: Text(
                  groupedFingerprint(key.fingerprint),
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
                trailing: IconButton(
                  tooltip: l.copyPublicKey,
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: key.publicKey));
                    messenger.showSnackBar(
                      SnackBar(content: Text(l.publicKeyCopied)),
                    );
                  },
                ),
              )
            else
              ListTile(
                leading: const Icon(Icons.vpn_key_off_outlined),
                title: Text(a.email),
                subtitle: Text(l.noKeyYet),
                trailing: _making.contains(a.id)
                    ? const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: () async {
                          setState(() => _making.add(a.id));
                          try {
                            await ref.read(pgpKeysProvider).ensureOwn(a);
                          } finally {
                            if (mounted) setState(() => _making.remove(a.id));
                          }
                        },
                        child: Text(l.makeKey),
                      ),
              ),
          const Divider(),
          ListTile(
            title: Text(l.othersKeys, style: theme.textTheme.titleSmall),
            trailing: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l.addAction),
              onPressed: _addKey,
            ),
          ),
          if (peers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(l.noOthersKeys, style: theme.textTheme.bodySmall),
            ),
          for (final k in peers)
            ListTile(
              title: Text(k.email),
              subtitle: Text(
                '${switch (k.source) {
                  PeerKeySource.autocrypt => l.keyFromMail,
                  PeerKeySource.wkd => l.keyFromDirectory,
                  PeerKeySource.manual => l.keyAddedByYou,
                }}\n${groupedFingerprint(k.fingerprint)}',
              ),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: l.forgetKey,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref.read(pgpKeysProvider).forget(k.email),
              ),
            ),
        ],
      ),
    );
  }
}

class _PasteKeyDialog extends StatefulWidget {
  const _PasteKeyDialog();

  @override
  State<_PasteKeyDialog> createState() => _PasteKeyDialogState();
}

class _PasteKeyDialogState extends State<_PasteKeyDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.addPublicKey),
      content: TextField(
        controller: _text,
        maxLines: 6,
        decoration: InputDecoration(hintText: l.addPublicKeyHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: Text(l.addAction),
        ),
      ],
    );
  }
}
