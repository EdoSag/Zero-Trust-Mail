import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/attachments/attachment_files.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/home_page.dart';

import 'support/app.dart';

FakeMailServer withFile() => FakeMailServer()
  ..add(
    'INBOX',
    from: 'bank@example.com',
    subject: 'Your statement',
    seen: true,
    text: 'Attached.',
    attachments: const [
      AttachmentInfo(
        partId: '2',
        fileName: 'statement.pdf',
        mimeType: 'application/pdf',
        size: 52000,
      ),
    ],
  );

Future<void> openMessage(WidgetTester tester) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: const [work],
      secrets: const {'a1': 'pw'},
      mail: withFile(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Your statement'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tapping a file opens it in another app', (tester) async {
    await openMessage(tester);
    await tester.tap(find.text('statement.pdf'));
    await tester.pumpAndSettle();
    expect(files.opened, [('statement.pdf', 'application/pdf', 'file 2')]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('with no app for it, the user is told to save it', (
    tester,
  ) async {
    await openMessage(tester);
    files.outcome = OpenOutcome.noApp;
    await tester.tap(find.text('statement.pdf'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No app on this phone'), findsOneWidget);
  });

  testWidgets('the download button saves it to the phone', (tester) async {
    await openMessage(tester);
    await tester.tap(find.byTooltip('Save to phone'));
    await tester.pumpAndSettle();
    expect(files.saved, [('statement.pdf', 'file 2')]);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('a cancelled save says nothing', (tester) async {
    await openMessage(tester);
    files.saveAccepted = false;
    await tester.tap(find.byTooltip('Save to phone'));
    await tester.pumpAndSettle();
    expect(files.saved, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('offline, the download fails with a message', (tester) async {
    await openMessage(tester);
    server.failWith = MailFailure.offline;
    await tester.tap(find.text('statement.pdf'));
    await tester.pumpAndSettle();
    expect(files.opened, isEmpty);
    expect(find.textContaining("Couldn't download this file"), findsOneWidget);
  });

  test('file names are made safe for the disk', () {
    expect(safeFileName('../../etc/passwd'), '_.._etc_passwd');
    expect(safeFileName('a:b*c?.pdf'), 'a_b_c_.pdf');
    expect(safeFileName('  '), 'attachment');
    expect(safeFileName('.hidden'), 'hidden');
    final long = safeFileName('${'x' * 300}.pdf');
    expect(long.length, 200);
    expect(long, endsWith('.pdf'));
    // Chinese characters take three bytes each; one is never split.
    final wide = safeFileName('${'文' * 100}.pdf');
    expect(utf8.encode(wide).length, lessThanOrEqualTo(200));
    expect(wide, '${'文' * 65}.pdf');
    expect(safeFileName('😀' * 80), '😀' * 50);
  });
}
