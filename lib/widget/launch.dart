import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../compose/draft.dart';
import '../protocol/mail_backend.dart';

/// Why Android opened the app: a mailto: link from another app, or a tap
/// on the home screen widget.
sealed class LaunchRequest {
  const LaunchRequest();

  /// What MainActivity.kt hands over; null for anything else.
  static LaunchRequest? fromMap(Object? raw) {
    if (raw is! Map) return null;
    switch (raw['kind']) {
      case 'compose':
        final link = raw['mailto'];
        final uri = link is String ? Uri.tryParse(link) : null;
        List<String> strings(Object? list) => [
          for (final s in list is List ? list : const []) '$s',
        ];
        return ComposeRequest(
          draftFromMailto(
            uri != null && uri.isScheme('mailto') ? uri : null,
            to: strings(raw['to']),
            cc: strings(raw['cc']),
            bcc: strings(raw['bcc']),
            subject: raw['subject'] is String ? raw['subject'] as String : '',
            text: raw['text'] is String ? raw['text'] as String : '',
          ),
        );
      case 'inbox':
        final account = raw['account'];
        return InboxRequest(
          account is String && account.isNotEmpty ? account : null,
        );
    }
    return null;
  }
}

/// Write a new message, filled from the link.
class ComposeRequest extends LaunchRequest {
  const ComposeRequest(this.draft);
  final Draft draft;
}

/// Show an account's inbox (null: the one already shown).
class InboxRequest extends LaunchRequest {
  const InboxRequest(this.accountId);
  final String? accountId;
}

/// Longest text a link may put in a new message: links can be long, but
/// not a book.
const _maxLinkText = 20000;

/// A new message from a mailto: link (RFC 6068): addresses in the path and
/// in to/cc/bcc, subject and body. Android's extras ([to], [subject],
/// [text]...) fill what the link leaves empty. Attachments are never
/// taken from a link.
Draft draftFromMailto(
  Uri? link, {
  List<String> to = const [],
  List<String> cc = const [],
  List<String> bcc = const [],
  String subject = '',
  String text = '',
}) {
  final fields = <String, List<String>>{};
  if (link != null) {
    for (final pair in link.query.split('&')) {
      if (pair.isEmpty) continue;
      final at = pair.indexOf('=');
      final key = (at < 0 ? pair : pair.substring(0, at)).toLowerCase();
      final value = at < 0 ? '' : pair.substring(at + 1);
      String decoded;
      try {
        decoded = Uri.decodeComponent(value);
      } on ArgumentError {
        decoded = value;
      }
      (fields[key] ??= []).add(decoded);
    }
  }
  String path = '';
  if (link != null) {
    try {
      path = Uri.decodeComponent(link.path);
    } on ArgumentError {
      path = link.path;
    }
  }
  List<MailAddress> addresses(List<String> parts) =>
      parseAddresses(parts.where((p) => p.trim().isNotEmpty).join(', ')).valid;
  String first(String key, String fallback) {
    final v = fields[key]?.firstOrNull ?? '';
    return v.isEmpty ? fallback : v;
  }

  var body = first('body', text);
  if (body.length > _maxLinkText) body = body.substring(0, _maxLinkText);
  var title = first('subject', subject).replaceAll(RegExp(r'[\r\n]+'), ' ');
  if (title.length > 500) title = title.substring(0, 500);
  return Draft(
    to: addresses([path, ...?fields['to'], ...to]),
    cc: addresses([...?fields['cc'], ...cc]),
    bcc: addresses([...?fields['bcc'], ...bcc]),
    subject: title,
    text: body,
  );
}

/// The Android side (MainActivity.kt, channel `zt_mail/launch`).
abstract class LaunchHost {
  /// Calls [onRequest] for what opened the app, now and each time Android
  /// opens it again.
  void listen(void Function(LaunchRequest request) onRequest);
}

class ChannelLaunchHost implements LaunchHost {
  const ChannelLaunchHost();

  static const _channel = MethodChannel('zt_mail/launch');

  @override
  void listen(void Function(LaunchRequest request) onRequest) {
    Future<void> take() async {
      try {
        final raw = await _channel.invokeMethod<Object?>('take');
        if (LaunchRequest.fromMap(raw) case final request?) onRequest(request);
      } on MissingPluginException {
        // Not on Android.
      } on PlatformException {
        // Nothing to do.
      }
    }

    _channel.setMethodCallHandler((call) async {
      // Android has something new; it is taken, once.
      if (call.method == 'pending') await take();
    });
    take();
  }
}

final launchHostProvider = Provider<LaunchHost>(
  (ref) => const ChannelLaunchHost(),
);

final launchRequestsProvider = NotifierProvider<LaunchRequests, LaunchRequest?>(
  LaunchRequests.new,
);

/// The request waiting for the mailbox (after unlocking, if need be).
class LaunchRequests extends Notifier<LaunchRequest?> {
  @override
  LaunchRequest? build() {
    ref.read(launchHostProvider).listen(add);
    return null;
  }

  void add(LaunchRequest request) => state = request;

  /// Hands the waiting request over, once.
  LaunchRequest? take() {
    final request = state;
    if (request != null) state = null;
    return request;
  }
}
