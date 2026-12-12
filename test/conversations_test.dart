import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/sync/conversations.dart';
import 'package:zerotrust_mail/ui/conversation_page.dart';
import 'package:zerotrust_mail/ui/message_page.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/settings_page.dart';

import 'support/app.dart';

MessageSummary msg(
  String id, {
  String? mid,
  List<String> refs = const [],
  String? thread,
  int hour = 9,
  String folder = 'INBOX',
  bool seen = true,
}) => MessageSummary(
  id: id,
  folderId: folder,
  from: const MailAddress('noa@example.com', 'Noa'),
  subject: 'Trip',
  date: DateTime.utc(2026, 12, 1, hour),
  messageIdHeader: mid,
  references: refs,
  threadId: thread,
  seen: seen,
);

/// Noa asks, Dana answers (in Sent), Noa answers again.
FakeMailServer threaded() {
  final mail = FakeMailServer();
  mail.folders.insert(
    1,
    const MailFolder(id: 'Sent', name: 'Sent', role: FolderRole.sent),
  );
  mail.add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa',
    subject: 'Trip to the north',
    messageIdHeader: '<root@example.com>',
    date: DateTime(2026, 12, 1, 9),
    seen: true,
    text: 'Shall we go on Friday?',
  );
  mail.add(
    'Sent',
    from: 'dana@example.com',
    fromName: 'Dana Levi',
    to: const [MailAddress('noa@example.com', 'Noa')],
    subject: 'Re: Trip to the north',
    messageIdHeader: '<mine@example.com>',
    references: const ['<root@example.com>'],
    date: DateTime(2026, 12, 1, 10),
    seen: true,
    text: 'Friday works.',
  );
  mail.add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa',
    subject: 'Re: Trip to the north',
    messageIdHeader: '<again@example.com>',
    references: const ['<root@example.com>', '<mine@example.com>'],
    date: DateTime(2026, 12, 1, 11),
    text: 'Great, I will book the cabin.',
  );
  mail.add(
    'INBOX',
    from: 'bank@example.com',
    subject: 'Your statement',
    date: DateTime(2026, 11, 30, 8),
    seen: true,
    text: 'Balance attached',
  );
  return mail;
}

Future<void> pumpHome(WidgetTester tester, {FakeMailServer? mail}) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: const [work],
      secrets: const {'a1': 'pw'},
      mail: mail ?? threaded(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('conversation keys', () {
    test('a reply joins the message it answers', () {
      final root = msg('1', mid: '<A@x>');
      final reply = msg('2', mid: '<b@x>', refs: const ['<a@x>', '<c@x>']);
      expect(conversationKey(root), conversationKey(reply));
    });

    test('a server thread id wins; mail with no ids stands alone', () {
      expect(conversationKey(msg('1', mid: '<a@x>', thread: 'T1')), 't:T1');
      expect(
        conversationKey(msg('1')),
        isNot(conversationKey(msg('2'))),
        reason: 'no Message-ID: never joined to another',
      );
    });

    test('rows sit where their newest message is', () {
      final rows = groupConversations([
        msg('3', mid: '<c@x>', refs: const ['<a@x>'], hour: 12),
        msg('9', mid: '<z@x>', hour: 11),
        msg('1', mid: '<a@x>', hour: 9, seen: false),
      ]);
      expect([for (final r in rows) r.count], [2, 1]);
      expect(rows.first.latest.id, '3');
      expect(rows.first.unread, isTrue);
      expect(rows.first.row.seen, isFalse, reason: 'bold while any unread');
    });

    test('the thread adds Sent copies once, oldest first', () {
      final inbox = [
        msg('3', mid: '<c@x>', refs: const ['<a@x>'], hour: 12),
        msg('1', mid: '<a@x>', hour: 9),
      ];
      final sent = [
        msg('7', mid: '<b@x>', refs: const ['<a@x>'], hour: 10, folder: 'Sent'),
        msg('8', mid: '<other@x>', hour: 11, folder: 'Sent'),
        // The same message again (Gmail keeps it in two places).
        msg('5', mid: '<C@x>', refs: const ['<a@x>'], hour: 12, folder: 'Sent'),
      ];
      expect(
        [for (final m in conversationThread(inbox, sent)) m.id],
        ['1', '7', '3'],
      );
    });
  });

  testWidgets('a conversation is one row and opens as cards', (tester) async {
    await pumpHome(tester);
    // Sent once, so the phone has Dana's reply saved.
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sent'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inbox'));
    await tester.pumpAndSettle();

    expect(find.text('Noa (2)'), findsOneWidget);
    expect(find.text('Re: Trip to the north'), findsOneWidget);
    expect(find.text('Trip to the north'), findsNothing);

    await tester.tap(find.text('Noa (2)'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationPage), findsOneWidget);
    // All three, oldest first; the newest one is open.
    final cards = find.byType(Card);
    expect(cards, findsNWidgets(3));
    expect(find.text('Great, I will book the cabin.'), findsOneWidget);
    expect(find.text('Shall we go on Friday?'), findsNothing);
    final noa = tester.getTopLeft(find.text('Noa').first).dy;
    final dana = tester.getTopLeft(find.text('Dana Levi')).dy;
    expect(noa, lessThan(dana));
    // Opening it read the unread one.
    expect(server.calls, contains(startsWith('setSeen INBOX')));

    // A closed card opens on tap.
    await tester.tap(find.text('Dana Levi'));
    await tester.pumpAndSettle();
    expect(find.text('Friday works.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lone answered message opens with its reply from Sent', (
    tester,
  ) async {
    final mail = FakeMailServer();
    mail.folders.insert(
      1,
      const MailFolder(id: 'Sent', name: 'Sent', role: FolderRole.sent),
    );
    mail.add(
      'INBOX',
      from: 'noa@example.com',
      fromName: 'Noa',
      subject: 'Dinner?',
      messageIdHeader: '<dinner@example.com>',
      date: DateTime(2026, 12, 1, 9),
      seen: true,
      answered: true,
      text: 'Dinner on Sunday?',
    );
    mail.add(
      'INBOX',
      from: 'bank@example.com',
      subject: 'Your statement',
      date: DateTime(2026, 11, 30, 8),
      seen: true,
      text: 'Balance attached',
    );
    await pumpHome(tester, mail: mail);
    await tester.tap(find.text('Dinner?'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your statement'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationPage), findsNothing);
    expect(find.byType(MessagePage), findsOneWidget);
  });

  testWidgets('reply in a conversation answers the other person', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Noa (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('Noa <noa@example.com>'), findsOneWidget);
    expect(find.text('Re: Trip to the north'), findsWidgets);
  });

  testWidgets('swiping a conversation archives every message of it', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.drag(find.text('Noa (2)'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.startsWith('move INBOX')), hasLength(2));
    expect(server.inFolder('INBOX').map((m) => m.subject), ['Your statement']);
  });

  testWidgets('the setting shows every message on its own row', (tester) async {
    await tester.pumpWidget(
      app(
        const Scaffold(body: Column(children: [MailViewSwitches(), Inbox()])),
        accounts: const [work],
        secrets: const {'a1': 'pw'},
        mail: threaded(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noa (2)'), findsOneWidget);
    await tester.tap(find.text('Group by conversation'));
    await tester.pumpAndSettle();
    expect(find.text('Noa (2)'), findsNothing);
    expect(find.text('Noa'), findsNWidgets(2));
    expect(find.text('Trip to the north'), findsOneWidget);

    // A reply on its own row still opens with its conversation.
    await tester.tap(find.text('Re: Trip to the north'));
    await tester.pumpAndSettle();
    expect(find.text('No messages here'), findsNothing);
    expect(find.text('Great, I will book the cabin.'), findsOneWidget);
  });

  testWidgets('Hebrew conversation fits right to left', (tester) async {
    await tester.pumpWidget(
      app(
        const HomePage(),
        accounts: const [work],
        secrets: const {'a1': 'pw'},
        mail: threaded(),
        locale: ZtLanguages.hebrew,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Noa (2)'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('פתיחת ההודעה'), findsOneWidget);
  });
}

/// The home screen's list, under the settings switch.
class Inbox extends StatelessWidget {
  const Inbox({super.key});

  @override
  Widget build(BuildContext context) => const Expanded(child: HomePage());
}
