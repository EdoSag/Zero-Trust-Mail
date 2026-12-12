import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// How a mailing list says to leave it (RFC 2369 List-Unsubscribe, and
/// RFC 8058 one-click).
@immutable
class Unsubscribe {
  const Unsubscribe({this.web, this.mail, this.oneClick = false});

  /// An https page (or, with [oneClick], an address to POST to).
  final Uri? web;

  /// A mailto: address to write to.
  final Uri? mail;

  /// [web] takes a POST with no page to visit (List-Unsubscribe-Post).
  final bool oneClick;

  Map<String, Object?> toJson() => {
    if (web != null) 'w': '$web',
    if (mail != null) 'm': '$mail',
    if (oneClick) 'o': true,
  };

  static Unsubscribe? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final web = Uri.tryParse('${json['w'] ?? ''}');
    final mail = Uri.tryParse('${json['m'] ?? ''}');
    final u = Unsubscribe(
      web: web != null && web.hasScheme ? web : null,
      mail: mail != null && mail.hasScheme ? mail : null,
      oneClick: json['o'] == true,
    );
    return u.web == null && u.mail == null ? null : u;
  }

  /// From the List-Unsubscribe and List-Unsubscribe-Post headers; null
  /// when there is no usable way.
  static Unsubscribe? parse(String? header, String? post) {
    if (header == null) return null;
    Uri? web, mail;
    for (final m in RegExp(r'<([^>]+)>').allMatches(header)) {
      final uri = Uri.tryParse(m[1]!.replaceAll(RegExp(r'\s'), ''));
      if (uri == null) continue;
      // Plain http would tell the sender over an open line; only https.
      if (uri.scheme == 'https' && uri.host.isNotEmpty) web ??= uri;
      if (uri.scheme == 'mailto' && uri.path.contains('@')) mail ??= uri;
    }
    if (web == null && mail == null) return null;
    final oneClick =
        web != null &&
        (post ?? '').replaceAll(' ', '').toLowerCase() ==
            'list-unsubscribe=one-click';
    return Unsubscribe(web: web, mail: mail, oneClick: oneClick);
  }
}

/// Sends the one-click request (RFC 8058): a POST with no cookies or
/// anything about the user.
Future<bool> postOneClick(Uri uri, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(
          uri,
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: 'List-Unsubscribe=One-Click',
        )
        .timeout(const Duration(seconds: 15));
    return r.statusCode >= 200 && r.statusCode < 300;
  } on Object {
    return false;
  } finally {
    if (client == null) c.close();
  }
}

/// Sends a one-click request; true when the list took it. Tests replace it.
final oneClickUnsubscribeProvider = Provider<Future<bool> Function(Uri uri)>(
  (ref) => postOneClick,
);
