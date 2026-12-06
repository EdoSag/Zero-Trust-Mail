import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../store/item_list.dart';

/// A saved message to start from: a subject and text.
class MailTemplate {
  const MailTemplate({
    required this.id,
    required this.name,
    this.subject = '',
    this.text = '',
  });

  factory MailTemplate.create({
    required String name,
    String subject = '',
    String text = '',
  }) => MailTemplate(
    id: const Uuid().v4(),
    name: name,
    subject: subject,
    text: text,
  );

  final String id;
  final String name;
  final String subject;
  final String text;

  Map<String, Object?> toJson() => {
    'name': name,
    'subject': subject,
    'text': text,
  };

  static MailTemplate? fromJson(String id, Map<String, Object?> json) {
    final name = json['name'];
    if (name is! String) return null;
    return MailTemplate(
      id: id,
      name: name,
      subject: json['subject'] as String? ?? '',
      text: json['text'] as String? ?? '',
    );
  }
}

final templatesCollection = ZtCollection<MailTemplate?>(
  kind: 'mail_template',
  fromJson: (id, json, _) => MailTemplate.fromJson(id, json),
  toJson: (t) => t!.toJson(),
  idOf: (t) => t!.id,
);

final templateListProvider = Provider<ItemList<MailTemplate>>(
  (ref) => VaultItemList<MailTemplate>(ref, templatesCollection),
);

List<MailTemplate> sortedTemplates(Iterable<MailTemplate> all) =>
    [...all]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

/// By name.
final templatesProvider = StreamProvider<List<MailTemplate>>(
  (ref) => ref.watch(templateListProvider).watch().map(sortedTemplates),
);
