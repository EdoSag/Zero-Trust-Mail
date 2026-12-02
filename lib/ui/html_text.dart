/// Turns an HTML mail body into readable plain text: paragraphs and line
/// breaks kept, links shown as their text, nothing fetched. Scripts,
/// styles and hidden head content are dropped.
String htmlToText(String html) {
  var s = html;
  // Content that is never shown as text.
  s = s.replaceAll(
    RegExp(
      r'<(script|style|head|title|template)\b[^>]*>[\s\S]*?</\1\s*>',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  // Layout whitespace from the source isn't meaningful in HTML.
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n• ');
  s = s.replaceAll(
    RegExp(
      r'</?(p|div|tr|table|h[1-6]|ul|ol|blockquote|section|article|header|footer|hr)\b[^>]*>',
      caseSensitive: false,
    ),
    '\n',
  );
  s = s.replaceAll(RegExp(r'</t[dh]\s*>', caseSensitive: false), '  ');
  s = s.replaceAll(RegExp(r'<[^>]*>'), '');
  s = _decodeEntities(s);
  // Tidy: no spaces at line ends, at most one empty line in a row.
  s = s
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t ]+'), ' ').trim())
      .join('\n');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

const _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'zwnj': '',
  'zwj': '',
  'shy': '',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'hellip': '…',
  'mdash': '—',
  'ndash': '–',
  'lsquo': '‘',
  'rsquo': '’',
  'ldquo': '“',
  'rdquo': '”',
  'bull': '•',
  'middot': '·',
  'euro': '€',
};

String _decodeEntities(String s) =>
    s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#')) {
        final code = e.startsWith('#x') || e.startsWith('#X')
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.substring(1));
        if (code == null || code <= 0 || code > 0x10FFFF) return m[0]!;
        return String.fromCharCode(code);
      }
      return _named[e.toLowerCase()] ?? m[0]!;
    });
