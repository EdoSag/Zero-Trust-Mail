import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// A mail's HTML made safe to show, with what was taken out of it.
class SafeHtml {
  const SafeHtml({
    required this.html,
    this.blockedImages = 0,
    this.trackers = 0,
    this.cleanedLinks = 0,
  });

  /// A whole document: no scripts, no frames, no forms, a Content Security
  /// Policy that lets nothing load from the network unless remote images
  /// were allowed, and no Referer sent when they are.
  final String html;

  /// Pictures on the internet not loaded (they would tell the sender when
  /// and where the mail was opened).
  final int blockedImages;

  /// Tracking pixels taken out (never loaded, even when images are on).
  final int trackers;

  /// Links whose tracking parameters were taken out.
  final int cleanedLinks;
}

/// Elements dropped with everything in them.
const _drop = {
  'script',
  'noscript',
  'iframe',
  'frame',
  'frameset',
  'object',
  'embed',
  'applet',
  'base',
  'meta',
  'link',
  'audio',
  'video',
  'source',
  'track',
  'canvas',
  'template',
  'portal',
  'dialog',
  'title',
};

/// Elements dropped but their content kept.
const _unwrap = {'form', 'html', 'head', 'body'};

/// Form fields: shown as nothing (nothing can be sent from a mail).
const _fields = {'input', 'button', 'select', 'textarea', 'option'};

/// Attributes that can load something or name somewhere to go.
const _loading = {
  'background',
  'srcset',
  'ping',
  'formaction',
  'action',
  'poster',
  'dynsrc',
  'lowsrc',
  'longdesc',
  'manifest',
  'codebase',
  'archive',
  'data',
  'xlink:href',
  'cite',
  'usemap',
  'imagesrcset',
};

/// Query parameters that only tell the sender who clicked.
final _trackingParams = RegExp(
  r'^(utm_[a-z_]+|fbclid|gclid|gclsrc|dclid|gbraid|wbraid|msclkid|yclid|'
  r'mc_cid|mc_eid|_hsenc|_hsmi|__hssc|__hstc|__hsfp|hsctatracking|'
  r'mkt_tok|igshid|oly_anon_id|oly_enc_id|vero_id|vero_conv|wickedid|'
  r'_ke|ss_source|ss_campaign_id|ss_email_id|trk|trkcampaign|sc_cid|'
  r'ref_src|s_cid|elqtrackid|elqtrack|cmpid)$',
  caseSensitive: false,
);

/// Addresses of pictures that only report the opening of a mail.
final _trackerUrl = RegExp(
  r'(/track/open|/open\.aspx|/open\.php|/wf/open|/e2t/o/|/o/[A-Za-z0-9_-]{20,}|'
  r'/trk\?|/beacon|/pixel(\.gif|\.png)?(\?|$)|/1x1\.(gif|png)|/spacer\.gif|'
  r'list-manage\.com/track|mandrillapp\.com/track|sendgrid\.net/wf/open|'
  r'mailtrack\.io|mailtrack\.com|getnotify\.com|bananatag|yesware|'
  r'mixmax\.com/api/track|streak\.com|superhuman\.com|'
  r'google-analytics\.com/collect|facebook\.com/tr|'
  r'/email/open|emltrk|/eo\?|/ea/|/imp\?|/view/open|returnpath)',
  caseSensitive: false,
);

final _remoteUrlInCss = RegExp(
  r'''url\(\s*(['"]?)\s*(https?:|//)[^)]*\)''',
  caseSensitive: false,
);
final _cssImport = RegExp(r'@import[^;]*;?', caseSensitive: false);
final _cssDanger = RegExp(
  r'(expression\s*\(|behavior\s*:|-moz-binding|javascript:)',
  caseSensitive: false,
);

bool _isRemote(String url) {
  final u = url.trim().toLowerCase();
  return u.startsWith('http:') || u.startsWith('https:') || u.startsWith('//');
}

/// [url] without the tracking parameters; null when nothing changed.
String? cleanLink(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      !uri.hasQuery ||
      !(uri.isScheme('http') || uri.isScheme('https'))) {
    return null;
  }
  final params = uri.queryParametersAll;
  final kept = {
    for (final e in params.entries)
      if (!_trackingParams.hasMatch(e.key)) e.key: e.value,
  };
  if (kept.length == params.length) return null;
  final out = kept.isEmpty
      ? uri.replace(query: '')
      : uri.replace(queryParameters: kept);
  // An empty query leaves a lone "?" behind.
  return out.toString().replaceFirst(RegExp(r'\?(?=#|$)'), '');
}

int? _px(String? v) {
  if (v == null) return null;
  final m = RegExp(r'^\s*(\d+)').firstMatch(v);
  return m == null ? null : int.parse(m[1]!);
}

/// Whether [img] is a tracking pixel: tiny, hidden, or from a known
/// tracker address.
bool _isTracker(Element img, String src) {
  if (_trackerUrl.hasMatch(src)) return true;
  final w = _px(img.attributes['width']);
  final h = _px(img.attributes['height']);
  if ((w != null && w <= 2) && (h == null || h <= 2)) return true;
  if ((h != null && h <= 2) && (w == null || w <= 2)) return true;
  final style = (img.attributes['style'] ?? '').toLowerCase().replaceAll(
    ' ',
    '',
  );
  if (style.contains('display:none') ||
      style.contains('visibility:hidden') ||
      RegExp(
        r'(^|;)(width|height|max-width|max-height):[01]px',
      ).hasMatch(style)) {
    return true;
  }
  return false;
}

/// Cleans [source] (a mail's HTML) for showing. With [remoteImages] off,
/// pictures on the internet are left out and the page's policy forbids
/// loading any; tracking pixels and link tracking go either way.
SafeHtml makeSafeHtml(String source, {bool remoteImages = false}) {
  final doc = html_parser.parse(source);
  var blocked = 0;
  var trackers = 0;
  var cleaned = 0;

  // <style> blocks of the head move to the body before the head goes.
  final styles = [for (final s in doc.querySelectorAll('style')) s.text];
  for (final s in doc.querySelectorAll('style')) {
    s.remove();
  }

  void walk(Node node) {
    for (final child in [...node.nodes]) {
      if (child is Comment) {
        child.remove();
        continue;
      }
      if (child is! Element) continue;
      final tag = child.localName?.toLowerCase() ?? '';
      if (_drop.contains(tag) || _fields.contains(tag)) {
        child.remove();
        continue;
      }
      // Attributes first.
      for (final key in [...child.attributes.keys]) {
        final name = '$key'.toLowerCase();
        final value = child.attributes[key] ?? '';
        if (name.startsWith('on') ||
            _loading.contains(name) ||
            name == 'http-equiv' ||
            (name == 'href' && tag != 'a' && tag != 'area')) {
          child.attributes.remove(key);
          continue;
        }
        if (name == 'style') {
          var css = value.replaceAll(_cssDanger, '');
          if (!remoteImages && _remoteUrlInCss.hasMatch(css)) {
            css = css.replaceAll(_remoteUrlInCss, 'none');
            blocked++;
          }
          child.attributes[key] = css;
        }
      }
      if (tag == 'img' || tag == 'image') {
        final src = (child.attributes['src'] ?? '').trim();
        if (src.isEmpty) {
          child.remove();
          continue;
        }
        final lower = src.toLowerCase();
        if (_isRemote(src)) {
          if (_isTracker(child, src)) {
            trackers++;
            child.remove();
            continue;
          }
          if (!remoteImages) {
            blocked++;
            child.attributes.remove('src');
            child.attributes['data-blocked'] = '1';
            // Keeps the layout of the mail and shows what was there.
            final alt = child.attributes['alt'] ?? '';
            if (alt.isEmpty) child.attributes['alt'] = '';
          }
        } else if (!lower.startsWith('data:image/')) {
          // cid: (not found in the mail), file:, javascript: and the rest.
          child.remove();
          continue;
        }
      }
      if (tag == 'a' || tag == 'area') {
        final href = (child.attributes['href'] ?? '').trim();
        final scheme = href.toLowerCase();
        if (!(scheme.startsWith('http:') ||
            scheme.startsWith('https:') ||
            scheme.startsWith('mailto:') ||
            scheme.startsWith('tel:') ||
            scheme.startsWith('#'))) {
          child.attributes.remove('href');
        } else if (cleanLink(href) case final c?) {
          child.attributes['href'] = c;
          cleaned++;
        }
        child.attributes.remove('target');
      }
      if (_unwrap.contains(tag)) {
        walk(child);
        final parent = child.parentNode;
        if (parent != null) {
          for (final n in [...child.nodes]) {
            parent.insertBefore(n, child);
          }
          child.remove();
        }
        continue;
      }
      walk(child);
    }
  }

  final body = doc.body ?? doc.documentElement;
  if (body != null) walk(body);

  final css = [
    for (var s in styles)
      () {
        s = s.replaceAll(_cssImport, '').replaceAll(_cssDanger, '');
        if (!remoteImages && _remoteUrlInCss.hasMatch(s)) {
          blocked++;
          s = s.replaceAll(_remoteUrlInCss, 'none');
        }
        return s.replaceAll('</', '<\\/');
      }(),
  ].join('\n');

  final images = remoteImages ? 'data: https: http:' : 'data:';
  final page = StringBuffer()
    ..write('<!DOCTYPE html><html><head><meta charset="utf-8">')
    ..write(
      '<meta http-equiv="Content-Security-Policy" content="default-src '
      "'none'; img-src $images; style-src 'unsafe-inline'; font-src data:; "
      "form-action 'none'; base-uri 'none'\">",
    )
    ..write('<meta name="referrer" content="no-referrer">')
    ..write(
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    )
    ..write(
      '<style>html,body{margin:0;padding:0;background:#fff;color:#111;}'
      'body{padding:8px 12px;font-family:sans-serif;overflow-wrap:anywhere;}'
      'img{max-width:100%;height:auto;}'
      'img[data-blocked]{display:inline-block;min-width:16px;min-height:16px;'
      'background:#eee;}table{max-width:100%;}pre{white-space:pre-wrap;}'
      '</style>',
    )
    ..write('<style>$css</style>')
    ..write('</head><body>')
    ..write(body?.innerHtml ?? '')
    ..write('</body></html>');
  return SafeHtml(
    html: page.toString(),
    blockedImages: blocked,
    trackers: trackers,
    cleanedLinks: cleaned,
  );
}

/// One picture of a message, for [embedInlineImages].
typedef InlineImage = ({String mimeType, Uint8List bytes});

/// [html] with each `cid:` picture (one sent inside the mail) put in as a
/// `data:` address from [find], so it shows without anything fetched.
/// Pictures past [maxTotal] bytes in all stay out.
String embedInlineImages(
  String html,
  InlineImage? Function(String contentId) find, {
  int maxTotal = 6 * 1024 * 1024,
}) {
  var total = 0;
  return html.replaceAllMapped(
    RegExp(r'''(src\s*=\s*)(["']?)cid:([^"'\s>]+)\2''', caseSensitive: false),
    (m) {
      String id;
      try {
        id = Uri.decodeComponent(m[3]!);
      } on ArgumentError {
        // A broken escape: this picture stays out, the rest still shows.
        return m[0]!;
      }
      final image = find(id);
      if (image == null || !image.mimeType.startsWith('image/')) return m[0]!;
      total += image.bytes.length;
      if (total > maxTotal) return m[0]!;
      return '${m[1]}"data:${image.mimeType};base64,'
          '${base64Encode(image.bytes)}"';
    },
  );
}
