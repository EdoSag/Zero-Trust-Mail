import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/html/safe_html.dart';
import 'package:zerotrust_mail/ui/home_page.dart';

import 'support/app.dart';

const newsletter = '''
<html><head>
<meta http-equiv="refresh" content="0;url=https://evil.example.com">
<base href="https://evil.example.com/">
<link rel="stylesheet" href="https://shop.example.com/a.css">
<style>@import url(https://shop.example.com/b.css); .hero{background:url('https://shop.example.com/hero.jpg')}</style>
<script>alert(1)</script>
</head><body onload="steal()">
<h1>Winter sale</h1>
<img src="https://shop.example.com/boots.jpg" alt="Boots" width="300">
<img src="https://shop.example.com/o.gif" width="1" height="1">
<img src="https://ext.example.com/open.aspx?id=9">
<img src="file:///etc/passwd">
<a href="https://shop.example.com/boots?utm_source=mail&amp;utm_medium=x&amp;size=42" onclick="x()">Buy boots</a>
<a href="javascript:steal()">Click</a>
<iframe src="https://evil.example.com"></iframe>
<form action="https://evil.example.com/login"><input name="pw"><button>Go</button></form>
<div style="background-image:url(https://shop.example.com/bg.png);color:blue">Blue</div>
<p>See you</p>
</body></html>''';

void main() {
  group('making a mail safe', () {
    test('nothing in it can run or load from the internet', () {
      final safe = makeSafeHtml(newsletter);
      final h = safe.html;
      for (final bad in [
        '<script',
        'alert(1)',
        'onload',
        'onclick',
        'refresh',
        'evil.example.com',
        '<iframe',
        '<form',
        '<input',
        'javascript:',
        'file:',
        '@import',
        'boots.jpg',
        'hero.jpg',
        'bg.png',
        'a.css',
      ]) {
        expect(h, isNot(contains(bad)), reason: bad);
      }
      expect(h, contains("img-src data:;"));
      expect(h, contains("default-src 'none'"));
      expect(h, contains('no-referrer'));
      expect(h, contains('Winter sale'));
      expect(h, contains('color:blue'));
      expect(h, contains('alt="Boots"'));
      expect(safe.blockedImages, greaterThanOrEqualTo(3));
      expect(safe.trackers, 2);
    });

    test('links lose their tracking, keep the rest', () {
      final safe = makeSafeHtml(newsletter);
      expect(safe.cleanedLinks, 1);
      expect(safe.html, contains('https://shop.example.com/boots?size=42'));
      expect(
        cleanLink('https://a.example.com/x?fbclid=1'),
        'https://a.example.com/x',
      );
      expect(cleanLink('https://a.example.com/x?q=1'), isNull);
    });

    test('allowed pictures load, trackers still never do', () {
      final safe = makeSafeHtml(newsletter, remoteImages: true);
      expect(safe.html, contains('boots.jpg'));
      expect(safe.html, contains('hero.jpg'));
      expect(safe.html, contains('img-src data: https: http:'));
      expect(safe.html, isNot(contains('o.gif')));
      expect(safe.html, isNot(contains('open.aspx')));
      expect(safe.blockedImages, 0);
    });

    test('pictures sent inside the mail show from the mail itself', () {
      final logo = Uint8List.fromList([1, 2, 3]);
      final html = embedInlineImages(
        '<img src="cid:logo@x"><img src=\'cid:missing\'>',
        (cid) => cid == 'logo@x' ? (mimeType: 'image/png', bytes: logo) : null,
      );
      expect(
        html,
        contains('src="data:image/png;base64,${base64Encode(logo)}"'),
      );
      final safe = makeSafeHtml(html);
      expect(safe.html, contains('data:image/png'));
      expect(safe.html, isNot(contains('cid:')), reason: 'unknown ones go');
    });

    test('a broken escape in a picture reference leaves the rest', () {
      final html = embedInlineImages(
        '<p>Hi</p><img src="cid:bad%"><img src="cid:ok">',
        (cid) => cid == 'ok'
            ? (mimeType: 'image/png', bytes: Uint8List.fromList([1]))
            : null,
      );
      expect(html, contains('cid:bad%'));
      expect(html, contains('data:image/png'));
    });
  });

  group('on screen', () {
    FakeMailServer newsletterMail() => FakeMailServer()
      ..add(
        'INBOX',
        from: 'news@shop.example.com',
        fromName: 'Shop',
        subject: 'Winter sale',
        date: DateTime(2026, 12, 1, 9),
        html: newsletter,
      );

    Future<void> openIt(WidgetTester tester, {Locale? locale}) async {
      await tester.pumpWidget(
        app(
          const HomePage(),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
          mail: newsletterMail(),
          locale: locale ?? ZtLanguages.english,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Winter sale'));
      await tester.pumpAndSettle();
    }

    testWidgets('pictures wait for the user, once or for the sender', (
      tester,
    ) async {
      await openIt(tester);
      expect(find.byKey(const Key('html-view')), findsOneWidget);
      expect(shownHtml.last, isNot(contains('boots.jpg')));
      expect(
        find.textContaining('Pictures from the internet are hidden'),
        findsOneWidget,
      );
      expect(find.text('2 trackers removed'), findsOneWidget);

      await tester.tap(find.text('Show pictures'));
      await tester.pumpAndSettle();
      expect(shownHtml.last, contains('boots.jpg'));
      expect(shownHtml.last, isNot(contains('o.gif')));

      // Next time: hidden again, until "always" for this sender.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Winter sale'));
      await tester.pumpAndSettle();
      expect(shownHtml.last, isNot(contains('boots.jpg')));
      await tester.tap(find.text('Always from news@shop.example.com'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Winter sale'));
      await tester.pumpAndSettle();
      expect(shownHtml.last, contains('boots.jpg'));
    });

    testWidgets('a link shows where it goes, cleaned, before it opens', (
      tester,
    ) async {
      await openIt(tester);
      await tester.tap(find.text('link: Buy boots'));
      await tester.pumpAndSettle();
      expect(find.text('Open this link?'), findsOneWidget);
      expect(find.text('shop.example.com'), findsOneWidget);
      expect(
        find.text('https://shop.example.com/boots?size=42'),
        findsOneWidget,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        openedLinks.single.toString(),
        'https://shop.example.com/boots?size=42',
      );
      // A javascript: link was left with nothing to open.
      expect(find.text('link: Click'), findsNothing);
    });

    testWidgets('Hebrew: the note and link sheet fit right to left', (
      tester,
    ) async {
      await openIt(tester, locale: ZtLanguages.hebrew);
      expect(find.text('הצגת תמונות'), findsOneWidget);
      await tester.tap(find.text('link: Buy boots'));
      await tester.pumpAndSettle();
      expect(find.text('לפתוח את הקישור?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
