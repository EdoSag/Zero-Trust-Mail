import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../templates/templates.dart';

class TemplatesTile extends StatelessWidget {
  const TemplatesTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListTile(
      leading: const Icon(Icons.description_outlined),
      title: Text(l.templates),
      subtitle: Text(l.templatesHint),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const TemplatesPage())),
    );
  }
}

class TemplatesPage extends ConsumerWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final templates = ref.watch(templatesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(l.templates)),
      body: templates.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l.noTemplates, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              children: [
                for (final t in templates)
                  ListTile(
                    title: Text(t.name),
                    subtitle: Text(
                      [
                        t.subject,
                        t.text,
                      ].where((s) => s.trim().isNotEmpty).join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: l.deleteTemplate,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () =>
                          ref.read(templateListProvider).delete(t.id),
                    ),
                  ),
              ],
            ),
    );
  }
}
