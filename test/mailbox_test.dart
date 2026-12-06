import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/home_page.dart';

import 'support/app.dart';

const second = MailAccount(
  id: 'a2',
  email: 'dana@gmail.com',
  protocol: MailProtocol.imap,
  incoming: MailServer(host: 'imap.gmail.com', port: 993),
  outgoing: MailServer(host: 'smtp.gmail.com', port: 465),
  order: 1,
);

FakeMailServer filled() {
  final mail = FakeMailServer();
  mail.add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa',
    subject: 'Lunch on Friday?',
    date: DateTime(2026, 11, 29, 12),
    seen: true,
    text: 'Shall we meet at 1?',
  );
  mail.add(
    'INBOX',
    from: 'bank@example.com',
    subject: 'Your statement',
    date: DateTime(2026, 11, 30, 8),
    html:
        '<html><head><style>p{color:red}</style></head><body>'
        '<p>Hello&nbsp;Dana,</p><p>Your statement is <b>ready</b>.</p>'
        '<img src="https://track.example.com/pixel.gif"></body></html>',
    attachments: const [
      AttachmentInfo(
        partId: '2',
        fileName: 'statement.pdf',
        mimeType: 'application/pdf',
        size: 52000,
      ),
    ],
  );
  mail.add(
    'Receipts',
    from: 'shop@example.com',
    subject: 'Order 1234',
    seen: true,
    text: 'Thanks for your order.',
  );
  return mail;
}

Future<void> openHome(
  WidgetTester tester, {
  FakeMailServer? mail,
  List<MailAccount> accounts = const [work],
  Map<String, String> secrets = const {'a1': 'pw', 'a2': 'pw2'},
  Locale locale = ZtLanguages.english,
}) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: accounts,
      secrets: secrets,
      mail: mail ?? filled(),
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the inbox lists mail newest first, unread in bold', (
    tester,
  ) async {
    await openHome(tester);
    expect(find.text('Inbox'), findsOneWidget);
    final newest = tester.getRect(find.text('Your statement'));
    final older = tester.getRect(find.text('Lunch on Friday?'));
    expect(newest.top, lessThan(older.top));
    // The sender's name, or the address when there is none.
    expect(find.text('Noa'), findsOneWidget);
    expect(find.text('bank@example.com'), findsOneWidget);
    final unread = tester.widget<Text>(find.text('bank@example.com'));
    final read = tester.widget<Text>(find.text('Noa'));
    expect(unread.style?.fontWeight, FontWeight.bold);
    expect(read.style?.fontWeight, FontWeight.normal);
    // The date sits after the sender on the same line.
    final sender = tester.getRect(find.text('Noa'));
    final date = tester.getRect(find.text('Nov 29'));
    expect(date.left, greaterThan(sender.right));
    expect((date.center.dy - sender.center.dy).abs(), lessThan(4));
    expect(find.byIcon(Icons.attach_file), findsOneWidget);
    expect(server.secretsUsed, contains('pw'));
  });

  testWidgets('opening a message shows it as text and marks it read', (
    tester,
  ) async {
    await openHome(tester);
    await tester.tap(find.text('Your statement'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Hello Dana,'), findsOneWidget);
    expect(find.textContaining('Your statement is ready.'), findsOneWidget);
    // Nothing from the HTML's code or remote parts shows up.
    expect(find.textContaining('color:red'), findsNothing);
    expect(find.textContaining('track.example.com'), findsNothing);
    // Formatted, with the tracking pixel taken out before anything loads.
    expect(shownHtml.last, isNot(contains('track.example.com')));
    expect(find.text('1 tracker removed'), findsOneWidget);
    await tester.tap(find.text('Show as plain text'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hello Dana,'), findsOneWidget);
    expect(find.textContaining('Shown as plain text'), findsOneWidget);
    expect(find.text('1 attachment'), findsOneWidget);
    expect(find.text('statement.pdf'), findsOneWidget);
    expect(find.text('51 KB'), findsOneWidget);
    expect(server.calls, contains('setSeen INBOX 101 true'));

    // Star it; the list shows the star after going back.
    await tester.tap(find.byTooltip('Star'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('setFlagged INBOX 101 true'));
    expect(find.byTooltip('Remove star'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final title = tester.widget<Text>(find.text('bank@example.com'));
    expect(title.style?.fontWeight, FontWeight.normal);
    expect(find.byIcon(Icons.star), findsOneWidget);

    // The body was fetched once, then read from the phone's copy.
    await tester.tap(find.text('Your statement'));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c == 'body INBOX 101'), hasLength(1));
  });

  testWidgets('mark as unread from the message goes back to the list', (
    tester,
  ) async {
    await openHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    expect(find.text('Shall we meet at 1?'), findsOneWidget);
    expect(find.textContaining('Shown as plain text'), findsNothing);
    await tester.tap(find.byTooltip('Mark as unread'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('setSeen INBOX 100 false'));
    final title = tester.widget<Text>(find.text('Noa'));
    expect(title.style?.fontWeight, FontWeight.bold);
  });

  testWidgets('swipe to archive and to delete', (tester) async {
    await openHome(tester);
    await tester.drag(find.text('Lunch on Friday?'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Lunch on Friday?'), findsNothing);
    expect(find.text('Archived'), findsOneWidget);
    expect(server.calls, contains('move INBOX 100 Archive'));

    await tester.drag(find.text('Your statement'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Your statement'), findsNothing);
    expect(find.text('Moved to Trash'), findsOneWidget);
    expect(server.calls, contains('move INBOX 101 Trash'));
    expect(find.text('No messages here'), findsOneWidget);
  });

  testWidgets('in Trash, delete asks first and deletes for good', (
    tester,
  ) async {
    final mail = FakeMailServer()
      ..add('Trash', from: 'old@example.com', subject: 'Old news', seen: true);
    await openHome(tester, mail: mail);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(find.text('Old news'), findsOneWidget);

    await tester.tap(find.text('Old news'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete forever'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.startsWith('expunge')), isEmpty);

    await tester.tap(find.byTooltip('Delete forever'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('expunge Trash 100'));
    expect(find.text('Old news'), findsNothing);
    expect(find.text('Deleted'), findsOneWidget);
  });

  testWidgets('the menu lists folders, unread counts and other accounts', (
    tester,
  ) async {
    final mail = filled()
      ..add('INBOX', from: 'x@example.com', subject: 'For the other one');
    await openHome(tester, mail: mail, accounts: const [work, second]);
    // With two accounts, the title says which one is shown.
    expect(find.text('Dana Levi'), findsOneWidget);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Receipts'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('dana@gmail.com'), findsOneWidget);

    await tester.tap(find.text('Receipts'));
    await tester.pumpAndSettle();
    expect(find.text('Order 1234'), findsOneWidget);
    expect(find.text('Your statement'), findsNothing);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    // The other account's inbox: the second tile labelled Inbox.
    await tester.tap(find.text('Inbox').last);
    await tester.pumpAndSettle();
    expect(find.text('dana@gmail.com'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(server.secretsUsed, contains('pw2'));
  });

  testWidgets('a refused password says so and opens the account', (
    tester,
  ) async {
    final mail = filled()..failWith = MailFailure.signIn;
    await openHome(tester, mail: mail);
    expect(
      find.text('The server refused the password. Tap to fix it.'),
      findsOneWidget,
    );
    await tester.tap(
      find.text('The server refused the password. Tap to fix it.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit account'), findsOneWidget);
  });

  testWidgets('no password on this phone asks for it', (tester) async {
    await openHome(tester, secrets: const {});
    expect(
      find.text('The server refused the password. Tap to fix it.'),
      findsOneWidget,
    );
    expect(server.secretsUsed, isEmpty);
  });

  testWidgets('offline keeps what was loaded and says so', (tester) async {
    await openHome(tester);
    expect(find.text('Your statement'), findsOneWidget);
    server.failWith = MailFailure.offline;
    await tester.fling(
      find.text('Lunch on Friday?'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No connection. Showing the mail saved on this phone.'),
      findsOneWidget,
    );
    expect(find.text('Your statement'), findsOneWidget);

    // Back online: the next pull clears the note.
    server.failWith = null;
    await tester.fling(
      find.text('Lunch on Friday?'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No connection. Showing the mail saved on this phone.'),
      findsNothing,
    );
  });

  testWidgets('Hebrew mailbox: right to left, nothing overflows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await openHome(tester, locale: ZtLanguages.hebrew);
    expect(find.text('דואר נכנס'), findsOneWidget);
    final sender = tester.getRect(find.text('Noa'));
    final date = tester.getRect(find.text('29 בנוב׳'));
    // Right to left: the date is on the left of the sender.
    expect(date.right, lessThan(sender.left));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Your statement'));
    await tester.pumpAndSettle();
    expect(find.text('קובץ מצורף אחד'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused move puts the message back', (tester) async {
    await openHome(tester);
    server.failWith = MailFailure.server;
    await tester.drag(find.text('Lunch on Friday?'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Lunch on Friday?'), findsOneWidget);
    expect(
      find.text('The mail server had a problem. Pull down to try again.'),
      findsOneWidget,
    );
  });

  testWidgets('a refused star is taken back', (tester) async {
    await openHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    server.failWith = MailFailure.offline;
    await tester.tap(find.byTooltip('Star'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Star'), findsOneWidget);
  });

  testWidgets('older pages continue from the lowest UID, not the last row', (
    tester,
  ) async {
    final mail = FakeMailServer();
    // UIDs 100..149; the newest arrival carries the oldest date.
    for (var i = 0; i < 50; i++) {
      mail.add(
        'INBOX',
        from: 'n$i@example.com',
        subject: 'Message $i',
        seen: true,
        date: i == 49
            ? DateTime(2020, 1, 1)
            : DateTime(2026, 11, 1).add(Duration(hours: i)),
      );
    }
    await openHome(tester, mail: mail);
    await tester.scrollUntilVisible(
      find.text('Load older messages'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Load older messages'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('older INBOX 100'));
  });

  testWidgets('an empty inbox can be pulled to check for mail', (tester) async {
    await openHome(tester, mail: FakeMailServer());
    expect(find.text('No messages here'), findsOneWidget);
    server.add('INBOX', from: 'new@example.com', subject: 'Just arrived');
    await tester.fling(
      find.text('No messages here'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Just arrived'), findsOneWidget);
  });

  testWidgets('archiving a row keeps the way to older messages', (
    tester,
  ) async {
    final mail = FakeMailServer();
    for (var i = 0; i < 50; i++) {
      mail.add(
        'INBOX',
        from: 'n$i@example.com',
        subject: 'Message $i',
        seen: true,
        date: DateTime(2026, 11, 1).add(Duration(hours: i)),
      );
    }
    await openHome(tester, mail: mail);
    await tester.drag(find.text('Message 49'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Message 49'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Load older messages'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Load older messages'), findsOneWidget);
  });
}
