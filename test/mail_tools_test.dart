import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/import/export.dart';
import 'package:zerotrust_mail/import/mbox.dart';
import 'package:zerotrust_mail/protect/unsubscribe.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';

import 'compose_test.dart' show openHome, startNew, field;
import 'support/app.dart';

FakeMailServer newsletter({Unsubscribe? unsubscribe}) {
  final mail = FakeMailServer();
  final m = mail.add(
    'INBOX',
    from: 'news@shop.example',
    fromName: 'Shop News',
    subject: 'Big sale',
    text: 'Everything half price.',
  );
  mail.bodies['INBOX/${m.id}'] = MessageBody(
    text: 'Everything half price.',
    unsubscribe: unsubscribe,
  );
  return mail;
}

void main() {
  group('List-Unsubscribe', () {
    test('https and mailto; one-click only with the POST header', () {
      final u = Unsubscribe.parse(
        '<mailto:leave@shop.example?subject=bye>, <https://shop.example/u/1>',
        'List-Unsubscribe=One-Click',
      )!;
      expect(u.web.toString(), 'https://shop.example/u/1');
      expect(u.mail!.path, 'leave@shop.example');
      expect(u.oneClick, isTrue);
      expect(
        Unsubscribe.parse('<https://shop.example/u/1>', null)!.oneClick,
        isFalse,
      );
      // Plain http would tell the list over an open line.
      expect(Unsubscribe.parse('<http://shop.example/u>', null), isNull);
      expect(Unsubscribe.parse(null, null), isNull);
      expect(Unsubscribe.fromJson(u.toJson())!.oneClick, isTrue);
    });
  });

  group('mbox', () {
    RawMessage raw(String text, {DateTime? date}) => RawMessage(
      id: '1',
      bytes: Uint8List.fromList(utf8.encode(text)),
      date: date ?? DateTime.utc(2026, 12, 6, 9, 5, 7),
    );

    test('lines that look like a new message are quoted, and read back', () {
      final entry = mboxEntry(
        raw('Subject: Hi\r\n\r\nFrom here on\r\n>From the top\r\nok\r\n'),
      );
      final text = utf8.decode(entry);
      expect(text, startsWith('From MAILER-DAEMON Sun Dec  6 09:05:07 2026\n'));
      expect(text, contains('\n>From here on\r\n'));
      expect(text, contains('\n>>From the top\r\n'));
      expect(text, endsWith('ok\r\n\n'));
    });

    test('a folder in parts, each a file the importer reads', () async {
      final mail = FakeMailServer();
      for (var i = 0; i < 5; i++) {
        mail.add('INBOX', from: 'a@x.example', subject: 'M$i', text: 'T$i');
      }
      final parts = <Uint8List>[];
      final count = await exportFolder(
        FakeBackend(mail, work, 'pw'),
        'INBOX',
        batch: 2,
        partBytes: 1,
        save: (bytes, part) async {
          parts.add(bytes);
          return true;
        },
      );
      expect(count, 5);
      expect(parts, hasLength(3));
      final back = [
        for (final p in parts) ...await mboxMessages(Stream.value(p)).toList(),
      ];
      expect(back.whereType<Uint8List>(), hasLength(5));
    });
  });

  testWidgets('one-click unsubscribe asks first, then is done', (tester) async {
    await openHome(
      tester,
      mail: newsletter(
        unsubscribe: Unsubscribe(
          web: Uri.parse('https://shop.example/u/1'),
          oneClick: true,
        ),
      ),
    );
    await tester.tap(find.text('Big sale'));
    await tester.pumpAndSettle();
    expect(find.text('From a mailing list'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Unsubscribe'));
    await tester.pumpAndSettle();
    expect(find.text('Unsubscribe from Shop News?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Unsubscribe').last);
    await tester.pumpAndSettle();
    expect(oneClickPosts.single.toString(), 'https://shop.example/u/1');
    expect(find.text('Unsubscribed'), findsOneWidget);
  });

  testWidgets('a list that takes mail gets one from the outbox', (
    tester,
  ) async {
    await openHome(
      tester,
      mail: newsletter(
        unsubscribe: Unsubscribe(
          mail: Uri.parse('mailto:leave@shop.example?subject=stop'),
        ),
      ),
    );
    await tester.tap(find.text('Big sale'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Unsubscribe'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Unsubscribe').last);
    await tester.pumpAndSettle();
    expect(find.text('Unsubscribe request sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    final sent = server.sent.single;
    expect(sent.to.single.email, 'leave@shop.example');
    expect(sent.subject, 'stop');
    expect(oneClickPosts, isEmpty);
  });

  testWidgets('a template saved in compose fills the next message', (
    tester,
  ) async {
    await openHome(tester, mail: FakeMailServer());
    await startNew(tester);
    await tester.enterText(field('subject'), 'Weekly report');
    await tester.enterText(field('body'), 'Done this week:\n');
    await tester.tap(find.byKey(const Key('compose-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as template'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly report'), findsWidgets);
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Template "Weekly report" saved'), findsOneWidget);
    expect((await templateList.all()).single.text, 'Done this week:\n');

    await tester.enterText(field('subject'), '');
    await tester.enterText(field('body'), '');
    await tester.tap(find.byKey(const Key('compose-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insert template'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly report').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field('subject')).controller!.text,
      'Weekly report',
    );
    expect(
      tester.widget<TextField>(field('body')).controller!.text,
      'Done this week:\n',
    );
  });

  testWidgets('a folder exports to an .mbox file; a message to .eml', (
    tester,
  ) async {
    await openHome(tester);
    await tester.tap(find.byKey(const Key('mailbox-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export folder (.mbox)'));
    await tester.pumpAndSettle();
    expect(files.saved.single.$1, 'Inbox.mbox');
    expect(files.saved.single.$2, contains('Lunch on Friday?'));
    expect(find.text('1 message exported'), findsOneWidget);

    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as file (.eml)'));
    await tester.pumpAndSettle();
    expect(files.saved.last.$1, 'Lunch on Friday?.eml');
  });
}
