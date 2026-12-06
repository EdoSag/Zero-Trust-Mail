import 'dart:convert';
import 'dart:typed_data';

/// An Autocrypt header (autocrypt.org, level 1): the sender's address,
/// whether they want encrypted replies, and their public key.
class AutocryptHeader {
  const AutocryptHeader({
    required this.addr,
    required this.keydata,
    this.mutual = false,
  });

  /// Lower case.
  final String addr;

  /// The public key, unarmored.
  final Uint8List keydata;

  /// `prefer-encrypt=mutual`.
  final bool mutual;

  /// The header's value.
  String format() {
    final key = base64Encode(keydata);
    // Folded in 76-character lines, as mail headers prefer.
    final lines = [
      for (var i = 0; i < key.length; i += 76)
        key.substring(i, i + 76 > key.length ? key.length : i + 76),
    ];
    return 'addr=$addr; ${mutual ? 'prefer-encrypt=mutual; ' : ''}'
        'keydata=${lines.join('\r\n ')}';
  }

  /// Null when [value] is no valid header (a missing address or key, or
  /// an attribute this version must understand but doesn't).
  static AutocryptHeader? parse(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    String? addr, keydata;
    var mutual = false;
    for (final part in value.split(';')) {
      final eq = part.indexOf('=');
      if (eq < 0) continue;
      final name = part.substring(0, eq).trim().toLowerCase();
      final v = part.substring(eq + 1).trim();
      switch (name) {
        case 'addr':
          addr = v.toLowerCase();
        case 'keydata':
          keydata = v.replaceAll(RegExp(r'\s'), '');
        case 'prefer-encrypt':
          mutual = v.toLowerCase() == 'mutual';
        default:
          // Unknown attributes that start with "_" may be skipped; any
          // other means the header is not for us.
          if (!name.startsWith('_')) return null;
      }
    }
    if (addr == null || keydata == null || !addr.contains('@')) return null;
    try {
      final bytes = base64Decode(keydata);
      if (bytes.isEmpty) return null;
      return AutocryptHeader(addr: addr, keydata: bytes, mutual: mutual);
    } on FormatException {
      return null;
    }
  }
}
