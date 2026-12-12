import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

const _zbase32 = 'ybndrfg8ejkmcpqxot1uwisza345h769';

/// z-base-32 (RFC 6189) of [bytes], as Web Key Directory uses it.
String zbase32(List<int> bytes) {
  final out = StringBuffer();
  var buffer = 0, bits = 0;
  for (final b in bytes) {
    buffer = (buffer << 8) | b;
    bits += 8;
    while (bits >= 5) {
      out.write(_zbase32[(buffer >> (bits - 5)) & 31]);
      bits -= 5;
    }
    buffer &= (1 << bits) - 1;
  }
  if (bits > 0) out.write(_zbase32[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

/// Where the Web Key Directory of [email]'s domain keeps its key: the
/// advanced address first, then the direct one.
List<Uri> wkdUris(String email) {
  final at = email.lastIndexOf('@');
  if (at <= 0 || at == email.length - 1) return const [];
  final local = email.substring(0, at);
  final domain = email.substring(at + 1).toLowerCase();
  final hash = zbase32(sha1.convert(utf8.encode(local.toLowerCase())).bytes);
  final query = {'l': local};
  return [
    Uri.https(
      'openpgpkey.$domain',
      '/.well-known/openpgpkey/$domain/hu/$hash',
      query,
    ),
    Uri.https(domain, '/.well-known/openpgpkey/hu/$hash', query),
  ];
}

/// Looks up [email]'s public key in its domain's Web Key Directory: the
/// key bytes, or null when the domain publishes none. Only the address's
/// hash and domain go out; nothing about the user.
Future<Uint8List?> fetchWkdKey(
  String email, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final c = client ?? http.Client();
  try {
    for (final uri in wkdUris(email)) {
      try {
        final r = await c.get(uri).timeout(timeout);
        if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
          // A key is a few kilobytes; anything huge is not one.
          if (r.bodyBytes.length > 256 * 1024) return null;
          return r.bodyBytes;
        }
      } on Object {
        // No such host, refused, timed out: try the next way.
      }
    }
    return null;
  } finally {
    if (client == null) c.close();
  }
}
