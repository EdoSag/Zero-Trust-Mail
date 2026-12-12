import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../protocol/mail_backend.dart';

/// ZT Tasks' Android package: shared text opens its task editor, filled.
const ztTasksPackage = 'dev.sagron.zerotrusttasks';

/// The Android side of working with the other Zero-Trust apps
/// (MainActivity.kt, channel `zt_mail/suite`). Tests put a made-up one here.
abstract class SuiteHost {
  /// Hands [subject] and [text] to the app [package], as Android's Share
  /// does. False when it isn't installed.
  Future<bool> shareText(String package, String subject, String text);

  /// Whether Android lets the app read the phone's contacts.
  Future<bool> contactsAllowed();

  /// Asks Android for it; true when allowed.
  Future<bool> askContacts();

  /// Addresses from ZT Contacts' copy on the phone whose name or address
  /// contains [query]. Empty without the permission.
  Future<List<MailAddress>> findContacts(String query, {int limit = 8});
}

class ChannelSuiteHost implements SuiteHost {
  const ChannelSuiteHost();

  static const _channel = MethodChannel('zt_mail/suite');

  /// Not on Android (tests, a desktop run): nothing to hand over to.
  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<bool> shareText(String package, String subject, String text) async =>
      await _call<bool>('shareText', {
        'package': package,
        'subject': subject,
        'text': text,
      }) ??
      false;

  @override
  Future<bool> contactsAllowed() async =>
      await _call<bool>('contactsAllowed') ?? false;

  @override
  Future<bool> askContacts() async => await _call<bool>('askContacts') ?? false;

  @override
  Future<List<MailAddress>> findContacts(String query, {int limit = 8}) async {
    final found = await _call<List<Object?>>('findContacts', {
      'query': query,
      'limit': limit,
    });
    return [
      for (final f in found ?? const <Object?>[])
        if (f case {'email': final String email, 'name': final String name})
          MailAddress(email, name),
    ];
  }
}

final suiteHostProvider = Provider<SuiteHost>(
  (ref) => const ChannelSuiteHost(),
);

/// What a task made from [m] says: the subject as its title, who sent it
/// and the start of the text as its description.
({String title, String text}) taskFromMessage(
  MessageSummary m, {
  String? body,
  required String noSubject,
}) {
  final title = m.subject.trim().isEmpty ? noSubject : m.subject.trim();
  final from = m.from.name.trim().isEmpty
      ? m.from.email
      : '${m.from.name} <${m.from.email}>';
  final text = (body ?? m.preview).trim();
  final cut = text.length > 1000 ? '${text.substring(0, 1000)}…' : text;
  return (title: title, text: [from, if (cut.isNotEmpty) cut].join('\n\n'));
}
