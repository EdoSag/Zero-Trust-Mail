import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../accounts/accounts_store.dart';
import '../l10n/l10n.dart';
import '../protocol/mail_backend.dart';
import '../rules/rules.dart';
import '../sync/mail_service.dart';
import 'common.dart';
import 'folder_actions.dart';
import 'mailbox_page.dart';

class RulesTile extends StatelessWidget {
  const RulesTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListTile(
      leading: const Icon(Icons.rule_outlined),
      title: Text(l.rules),
      subtitle: Text(l.rulesHint),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const RulesPage())),
    );
  }
}

/// What a rule does, in a few words: "Read · Starred · To Archive".
String ruleSummary(AppL10n l, MailRule r) => [
  if (r.from.trim().isNotEmpty) l.ruleFromIs(r.from.trim()),
  if (r.to.trim().isNotEmpty) l.ruleToIs(r.to.trim()),
  if (r.subject.trim().isNotEmpty) l.ruleSubjectIs(r.subject.trim()),
].join(' · ');

String ruleActions(AppL10n l, MailRule r, String? folderName) => [
  if (r.markRead) l.ruleMarkRead,
  if (r.star) l.ruleStar,
  if (r.moveTo != null) l.ruleMoveTo(folderName ?? '…'),
].join(' · ');

String? _roleName(AppL10n l, FolderRole role) => switch (role) {
  FolderRole.archive => l.archive,
  FolderRole.trash => l.trash,
  FolderRole.junk => l.junk,
  _ => null,
};

class RulesPage extends ConsumerWidget {
  const RulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final rules = ref.watch(rulesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(l.rules)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('rule-add'),
        icon: const Icon(Icons.add),
        label: Text(l.newRule),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                RuleEditorPage(rule: MailRule.create(), isNew: true),
          ),
        ),
      ),
      body: rules.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l.noRules, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    l.rulesExplained,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                for (final r in rules) _RuleRow(rule: r),
              ],
            ),
    );
  }
}

class _RuleRow extends ConsumerWidget {
  const _RuleRow({required this.rule});
  final MailRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final r = rule;
    String? folderName;
    switch (r.moveTo) {
      case RoleTarget(:final role):
        folderName = _roleName(l, role);
      case FolderTarget(:final folderId):
        final folders = r.accountId == null
            ? const <MailFolder>[]
            : ref.watch(foldersProvider(r.accountId!)).value ?? const [];
        final f = folders.where((f) => f.id == folderId).firstOrNull;
        folderName = f == null ? folderId : folderLabel(l, f);
      case null:
    }
    final title = r.name.trim().isNotEmpty ? r.name : ruleSummary(l, r);
    return ListTile(
      key: ValueKey('rule-${r.id}'),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (r.name.trim().isNotEmpty) ruleSummary(l, r),
          ruleActions(l, r, folderName),
        ].join('\n'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: r.name.trim().isNotEmpty,
      trailing: Switch(
        value: r.on,
        onChanged: (on) => ref.read(ruleListProvider).save(r.copyWith(on: on)),
      ),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => RuleEditorPage(rule: r))),
    );
  }
}

/// Makes or changes a rule.
class RuleEditorPage extends ConsumerStatefulWidget {
  const RuleEditorPage({super.key, required this.rule, this.isNew = false});

  final MailRule rule;
  final bool isNew;

  @override
  ConsumerState<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends ConsumerState<RuleEditorPage> {
  late final _name = TextEditingController(text: widget.rule.name);
  late final _from = TextEditingController(text: widget.rule.from);
  late final _to = TextEditingController(text: widget.rule.to);
  late final _subject = TextEditingController(text: widget.rule.subject);
  late String? _account = widget.rule.accountId;
  late bool _read = widget.rule.markRead;
  late bool _star = widget.rule.star;
  late RuleTarget? _move = widget.rule.moveTo;

  @override
  void dispose() {
    _name.dispose();
    _from.dispose();
    _to.dispose();
    _subject.dispose();
    super.dispose();
  }

  MailRule _rule() => MailRule(
    id: widget.rule.id,
    name: _name.text.trim(),
    accountId: _account,
    from: _from.text.trim(),
    to: _to.text.trim(),
    subject: _subject.text.trim(),
    markRead: _read,
    star: _star,
    moveTo: _move,
    on: widget.rule.on,
  );

  Future<void> _save() async {
    final l = context.l10n;
    final rule = _rule();
    if (!rule.hasCondition) {
      showSnack(context, l.ruleNeedsCondition);
      return;
    }
    if (!rule.hasAction) {
      showSnack(context, l.ruleNeedsAction);
      return;
    }
    await ref.read(ruleListProvider).save(rule);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    await ref.read(ruleListProvider).delete(widget.rule.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickFolder() async {
    final account = _account;
    if (account == null) return;
    final f = await pickFolder(context, ref, account, current: '');
    if (f != null && mounted) setState(() => _move = FolderTarget(f.id));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final folders = _account == null
        ? const <MailFolder>[]
        : ref.watch(foldersProvider(_account!)).value ?? const [];
    final move = _move;
    final moveValue = move?.encode() ?? '';
    String folderName(String id) {
      final f = folders.where((f) => f.id == id).firstOrNull;
      return f == null ? id : folderLabel(l, f);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? l.newRule : l.editRule),
        actions: [
          if (!widget.isNew)
            IconButton(
              tooltip: l.deleteRule,
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('rule-name'),
            controller: _name,
            decoration: InputDecoration(labelText: l.ruleName),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const Key('rule-account'),
            initialValue: _account ?? '',
            decoration: InputDecoration(labelText: l.ruleAccount),
            items: [
              DropdownMenuItem(value: '', child: Text(l.allAccounts)),
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(a.email, overflow: TextOverflow.ellipsis),
                ),
              // An account removed since: still shown, so nothing changes
              // until the user picks.
              if (_account != null && !accounts.any((a) => a.id == _account))
                DropdownMenuItem(value: _account, child: Text(_account!)),
            ],
            onChanged: (id) => setState(() {
              _account = id == null || id.isEmpty ? null : id;
              // A folder belongs to one account.
              if (_move is FolderTarget) _move = null;
            }),
          ),
          const SizedBox(height: 24),
          Text(l.ruleWhen, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          TextField(
            key: const Key('rule-from'),
            controller: _from,
            decoration: InputDecoration(labelText: l.ruleFrom),
          ),
          TextField(
            key: const Key('rule-to'),
            controller: _to,
            decoration: InputDecoration(labelText: l.ruleTo),
          ),
          TextField(
            key: const Key('rule-subject'),
            controller: _subject,
            decoration: InputDecoration(labelText: l.ruleSubject),
          ),
          const SizedBox(height: 24),
          Text(l.ruleThen, style: Theme.of(context).textTheme.titleSmall),
          SwitchListTile(
            key: const Key('rule-read'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.ruleMarkRead),
            value: _read,
            onChanged: (v) => setState(() => _read = v),
          ),
          SwitchListTile(
            key: const Key('rule-star'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.ruleStar),
            value: _star,
            onChanged: (v) => setState(() => _star = v),
          ),
          DropdownButtonFormField<String>(
            key: const Key('rule-move'),
            initialValue: moveValue,
            decoration: InputDecoration(labelText: l.ruleMove),
            items: [
              DropdownMenuItem(value: '', child: Text(l.ruleDontMove)),
              for (final role in const [
                FolderRole.archive,
                FolderRole.junk,
                FolderRole.trash,
              ])
                DropdownMenuItem(
                  value: RoleTarget(role).encode(),
                  child: Text(_roleName(l, role)!),
                ),
              if (move case FolderTarget(:final folderId))
                DropdownMenuItem(
                  value: moveValue,
                  child: Text(
                    folderName(folderId),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (_account != null)
                DropdownMenuItem(value: 'pick', child: Text(l.ruleOtherFolder)),
            ],
            onChanged: (v) {
              if (v == 'pick') {
                _pickFolder();
                return;
              }
              setState(() => _move = v == null ? null : RuleTarget.parse(v));
            },
          ),
          if (_account == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l.ruleFolderNeedsAccount,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('rule-save'),
            onPressed: _save,
            child: Text(l.saveRule),
          ),
        ],
      ),
    );
  }
}
