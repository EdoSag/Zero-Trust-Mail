import 'package:flutter/foundation.dart';

import '../protocol/mail_backend.dart';

/// What the receiving server found when it checked the sender
/// (Authentication-Results): `pass`, `fail`, `softfail`, `none`, ...
@immutable
class MailAuth {
  const MailAuth({this.dmarc, this.dkim, this.spf});
  final String? dmarc;
  final String? dkim;
  final String? spf;

  /// The sender's domain vouched for this message.
  bool get verified => dmarc == 'pass' || (dkim == 'pass' && spf == 'pass');

  /// The domain's own rules say this message is not from it.
  bool get failed =>
      dmarc == 'fail' ||
      (dmarc == null && spf == 'fail' && dkim != 'pass') ||
      (dmarc == null && dkim == 'fail' && spf != 'pass');

  bool get isEmpty => dmarc == null && dkim == null && spf == null;

  Map<String, Object?> toJson() => {'d': dmarc, 'k': dkim, 's': spf};

  static MailAuth? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    return MailAuth(
      dmarc: json['d'] as String?,
      dkim: json['k'] as String?,
      spf: json['s'] as String?,
    );
  }

  /// The results of the topmost Authentication-Results header (the one
  /// the user's own server added); null when there is none.
  static MailAuth? parse(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    String? result(String method) => RegExp(
      '(?:^|[;\\s])$method\\s*=\\s*([a-z]+)',
      caseSensitive: false,
    ).firstMatch(header)?.group(1)?.toLowerCase();
    final auth = MailAuth(
      dmarc: result('dmarc'),
      dkim: result('dkim'),
      spf: result('spf'),
    );
    return auth.isEmpty ? null : auth;
  }
}

/// Why a message may not be from who it says.
enum SenderWarning {
  /// The domain's checks (DMARC, or SPF and DKIM) failed.
  authFailed,

  /// The name shown carries an address other than the real one, like
  /// `service@paypal.com <x@other.example>`.
  nameHasOtherAddress,

  /// The domain looks like a well-known one but isn't (paypa1.com,
  /// Cyrillic letters, xn--).
  lookAlikeDomain,

  /// Replies would go to another domain than the sender's.
  replyToElsewhere,
}

String domainOf(String email) {
  final at = email.lastIndexOf('@');
  return at < 0 ? '' : email.substring(at + 1).trim().toLowerCase();
}

/// Domains people are tricked with most, here and abroad.
const wellKnownDomains = {
  'paypal.com',
  'google.com',
  'gmail.com',
  'apple.com',
  'icloud.com',
  'microsoft.com',
  'outlook.com',
  'live.com',
  'amazon.com',
  'facebook.com',
  'instagram.com',
  'whatsapp.com',
  'netflix.com',
  'linkedin.com',
  'dropbox.com',
  'docusign.net',
  'dhl.com',
  'fedex.com',
  'ups.com',
  'ebay.com',
  'aliexpress.com',
  'bit.ly',
  'proton.me',
  'protonmail.com',
  'bankhapoalim.co.il',
  'leumi.co.il',
  'discountbank.co.il',
  'mizrahi-tefahot.co.il',
  'fibi.co.il',
  'max.co.il',
  'cal-online.co.il',
  'isracard.co.il',
  'gov.il',
  'israelpost.co.il',
  'bezeq.co.il',
  'zerotrust.bz',
  'ztmail.me',
};

/// Letters that pass for others at a glance.
String _skeleton(String s) => s
    .replaceAll('rn', 'm')
    .replaceAll('vv', 'w')
    .replaceAll('0', 'o')
    .replaceAll('1', 'l')
    .replaceAll('i', 'l')
    .replaceAll('5', 's');

/// The well-known domain [domain] imitates; null when it is one, or
/// looks like none.
String? imitatedDomain(String domain, {Set<String> known = wellKnownDomains}) {
  final d = domain.toLowerCase();
  if (d.isEmpty || known.contains(d)) return null;
  // A subdomain of a known one is that one.
  for (final k in known) {
    if (d.endsWith('.$k')) return null;
  }
  final nonAscii = d.codeUnits.any((c) => c > 0x7f) || d.contains('xn--');
  for (final k in known) {
    if (_skeleton(d) == _skeleton(k)) return k;
    // paypal.com.secure-login.example, paypal-security.example
    final name = k.split('.').first;
    if (d.startsWith('$k.') || (name.length >= 5 && d.startsWith('$name-'))) {
      return k;
    }
  }
  return nonAscii ? domain : null;
}

final _emailInText = RegExp(
  r'[^\s<>@"]+@[^\s<>@"]+\.[a-z]{2,}',
  caseSensitive: false,
);

/// What may be wrong with who [m] says it is from.
List<SenderWarning> senderWarnings(MessageSummary m, MailAuth? auth) {
  final from = m.from.email.trim().toLowerCase();
  final domain = domainOf(from);
  return [
    if (auth?.failed ?? false) SenderWarning.authFailed,
    if (_emailInText
        .allMatches(m.from.name)
        .any((e) => e[0]!.toLowerCase() != from))
      SenderWarning.nameHasOtherAddress,
    if (imitatedDomain(domain) != null) SenderWarning.lookAlikeDomain,
    if (m.replyTo.any((r) {
      final d = domainOf(r.email);
      return d.isNotEmpty &&
          d != domain &&
          !d.endsWith('.$domain') &&
          !domain.endsWith('.$d');
    }))
      SenderWarning.replyToElsewhere,
  ];
}
