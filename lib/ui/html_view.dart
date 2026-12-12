import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../html/safe_html.dart';

/// Shows a cleaned mail page ([SafeHtml.html]); a tapped link goes to
/// [onLink] and nowhere else.
typedef HtmlViewBuilder =
    Widget Function(String html, void Function(Uri link) onLink);

/// The phone's web view. Tests put a plain one here.
final htmlViewBuilderProvider = Provider<HtmlViewBuilder>(
  (ref) =>
      (html, onLink) =>
          SafeWebView(key: ValueKey(html), html: html, onLink: onLink),
);

/// Opens a link outside the app. True when something opened it.
final linkOpenerProvider = Provider<Future<bool> Function(Uri link)>(
  (ref) =>
      (link) => launchUrl(link, mode: LaunchMode.externalApplication),
);

/// [html] made safe (with [remote] pictures or without), off the screen's
/// thread when it is big.
final safeHtmlProvider = FutureProvider.autoDispose
    .family<SafeHtml, ({String html, bool remote})>((ref, arg) async {
      if (arg.html.length < 40 * 1024) {
        return makeSafeHtml(arg.html, remoteImages: arg.remote);
      }
      final html = arg.html;
      final remote = arg.remote;
      return Isolate.run(() => makeSafeHtml(html, remoteImages: remote));
    });

/// A locked-down web view: JavaScript off, no file or content access, no
/// navigation (links go to [onLink]), and the page's own policy (see
/// [makeSafeHtml]) decides what may load.
class SafeWebView extends StatefulWidget {
  const SafeWebView({super.key, required this.html, required this.onLink});
  final String html;
  final void Function(Uri link) onLink;

  @override
  State<SafeWebView> createState() => _SafeWebViewState();
}

class _SafeWebViewState extends State<SafeWebView> {
  late final WebViewController _controller = _make();

  WebViewController _make() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..enableZoom(true)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            // The page itself (loaded as a string) is the only load.
            if (uri == null ||
                request.url == 'about:blank' ||
                uri.isScheme('data')) {
              return NavigationDecision.navigate;
            }
            if (request.isMainFrame) widget.onLink(uri);
            return NavigationDecision.prevent;
          },
        ),
      );
    final platform = c.platform;
    if (platform is AndroidWebViewController) {
      platform
        ..setAllowFileAccess(false)
        ..setAllowContentAccess(false)
        ..setGeolocationEnabled(false)
        ..setMediaPlaybackRequiresUserGesture(true)
        ..setMixedContentMode(MixedContentMode.neverAllow);
    }
    c.loadHtmlString(widget.html);
    return c;
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(
    controller: _controller,
    // The page scrolls and zooms inside itself.
    gestureRecognizers: {
      Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
    },
  );
}
