import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../protocol/mail_backend.dart';
import '../store/item_list.dart';

/// Where a rule puts the mail: a usual folder of any account, or one
/// folder of one account.
sealed class RuleTarget {
  const RuleTarget();

  static RuleTarget? parse(Object? s) {
    if (s is! String) return null;
    if (s.startsWith('role:')) {
      final name = s.substring(5);
      final role = FolderRole.values.where((r) => r.name == name).firstOrNull;
      return role == null ? null : RoleTarget(role);
    }
    if (s.startsWith('folder:')) return FolderTarget(s.substring(7));
    return null;
  }

  String encode();

  /// The folder id in an account with [folders]; null when it has none.
  String? resolve(List<MailFolder> folders);
}

class RoleTarget extends RuleTarget {
  const RoleTarget(this.role);
  final FolderRole role;

  @override
  String encode() => 'role:${role.name}';

  @override
  String? resolve(List<MailFolder> folders) =>
      folderWithRole(folders, role)?.id;

  @override
  bool operator ==(Object other) => other is RoleTarget && other.role == role;

  @override
  int get hashCode => role.hashCode;
}

class FolderTarget extends RuleTarget {
  const FolderTarget(this.folderId);
  final String folderId;

  @override
  String encode() => 'folder:$folderId';

  @override
  String? resolve(List<MailFolder> folders) =>
      folders.any((f) => f.id == folderId) ? folderId : null;

  @override
  bool operator ==(Object other) =>
      other is FolderTarget && other.folderId == folderId;

  @override
  int get hashCode => folderId.hashCode;
}

/// A rule the phone applies to new mail in the inbox: when every filled
/// condition matches, it marks it read, stars it, or moves it. Kept in the
/// vault, so every phone of the account applies the same rules.
class MailRule {
  const MailRule({
    required this.id,
    this.name = '',
    this.accountId,
    this.from = '',
    this.to = '',
    this.subject = '',
    this.markRead = false,
    this.star = false,
    this.moveTo,
    this.on = true,
  });

  factory MailRule.create({
    String name = '',
    String? accountId,
    String from = '',
    String to = '',
    String subject = '',
    bool markRead = false,
    bool star = false,
    RuleTarget? moveTo,
  }) => MailRule(
    id: const Uuid().v4(),
    name: name,
    accountId: accountId,
    from: from,
    to: to,
    subject: subject,
    markRead: markRead,
    star: star,
    moveTo: moveTo,
  );

  final String id;
  final String name;

  /// Only this account's mail; null for every account.
  final String? accountId;

  /// Text in the sender's address or name.
  final String from;

  /// Text in a recipient's address or name (To or Cc).
  final String to;

  /// Text in the subject.
  final String subject;

  final bool markRead;
  final bool star;
  final RuleTarget? moveTo;
  final bool on;

  bool get hasCondition =>
      from.trim().isNotEmpty ||
      to.trim().isNotEmpty ||
      subject.trim().isNotEmpty;

  bool get hasAction => markRead || star || moveTo != null;

  MailRule copyWith({bool? on}) => MailRule(
    id: id,
    name: name,
    accountId: accountId,
    from: from,
    to: to,
    subject: subject,
    markRead: markRead,
    star: star,
    moveTo: moveTo,
    on: on ?? this.on,
  );

  static bool _has(String hay, String needle) {
    final n = needle.trim().toLowerCase();
    return n.isEmpty || hay.toLowerCase().contains(n);
  }

  static String _who(MailAddress a) => '${a.name}\n${a.email}';

  /// Whether this rule applies to [m] of [accountId].
  bool matches(String accountId, MessageSummary m) =>
      on &&
      hasCondition &&
      hasAction &&
      (this.accountId == null || this.accountId == accountId) &&
      _has(_who(m.from), from) &&
      _has(
        [
          for (final a in [...m.to, ...m.cc]) _who(a),
        ].join('\n'),
        to,
      ) &&
      _has(m.subject, subject);

  Map<String, Object?> toJson() => {
    'name': name,
    'account': ?accountId,
    'from': from,
    'to': to,
    'subject': subject,
    'read': markRead,
    'star': star,
    'move': ?moveTo?.encode(),
    'on': on,
  };

  static MailRule? fromJson(String id, Map<String, Object?> json) {
    final rule = MailRule(
      id: id,
      name: json['name'] as String? ?? '',
      accountId: json['account'] as String?,
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      markRead: json['read'] == true,
      star: json['star'] == true,
      moveTo: RuleTarget.parse(json['move']),
      on: json['on'] != false,
    );
    return rule.hasCondition ? rule : null;
  }
}

final rulesCollection = ZtCollection<MailRule?>(
  kind: 'mail_rule',
  fromJson: (id, json, _) => MailRule.fromJson(id, json),
  toJson: (r) => r!.toJson(),
  idOf: (r) => r!.id,
);

final ruleListProvider = Provider<ItemList<MailRule>>(
  (ref) => VaultItemList<MailRule>(ref, rulesCollection),
);

List<MailRule> sortedRules(Iterable<MailRule> all) =>
    [...all]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

final rulesProvider = StreamProvider<List<MailRule>>(
  (ref) => ref.watch(ruleListProvider).watch().map(sortedRules),
);

/// The first rule that applies to [m], in name order.
MailRule? ruleFor(List<MailRule> rules, String accountId, MessageSummary m) {
  for (final r in rules) {
    if (r.matches(accountId, m)) return r;
  }
  return null;
}
