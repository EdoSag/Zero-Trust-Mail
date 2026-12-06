import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/store/disk_mail_cache.dart';
import 'package:zerotrust_mail/store/mail_cache.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/search_page.dart';

import 'support/app.dart';

const second = MailAccount(
  id: 'a2',
  email: 'dana@gmail.com',
  displayName: 'Dana (Gmail)',
  protocol: MailProtocol.imap,
  incoming: MailServer(host: 'imap.gmail.com', port: 993),
  outgoing: MailServer(host: 'smtp.gmail.com', port: 465),
  order: 1,
);

MessageSummary row(
  String id, {
  String folder = 'INBOX',
  String subject = 'Hello',
  String from = 'noa@example.com',
  String name = 'Noa',
  String? mid,
  int day = 1,
}) => MessageSummary(
  id: id,
  folderId: folder,
  from: MailAddress(from, name),
  to: const [MailAddress('dana@example.com', 'Dana Levi')],
  subject: subject,
  date: DateTime.utc(2026, 11, day),
  messageIdHeader: mid,
);

FakeMailServer mailbox() {
  final mail = FakeMailServer();
  mail.add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa',
    subject: 'Lunch on Friday?',
    date: DateTime(2026, 11, 29, 12),
    text: 'Shall we meet at the falafel place?',
  );
  mail.add(
    'INBOX',
    from: 'bank@example.com',
    subject: 'Your statement',
    date: DateTime(2026, 11, 30, 8),
    text: 'Balance attached',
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

Future<void> pumpHome(
  WidgetTester tester, {
  FakeMailServer? mail,
  List<MailAccount> accounts = const [work],
  Map<String, FakeMailServer> servers = const {},
  Locale locale = ZtLanguages.english,
}) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: accounts,
      secrets: const {'a1': 'pw', 'a2': 'pw2'},
      mail: mail ?? mailbox(),
      servers: servers,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('matching', () {
    test('every word must appear, in any field, any case', () {
      final m = row('1', subject: 'Invoice for November', name: 'Noa Cohen');
      expect(summaryMatches(m, 'invoice noa'), isTrue);
      expect(summaryMatches(m, 'NOVEMBER'), isTrue);
      expect(summaryMatches(m, 'dana@example'), isTrue, reason: 'recipients');
      expect(summaryMatches(m, 'invoice december'), isFalse);
      expect(summaryMatches(m, '   '), isFalse);
    });

    test('Hebrew words match', () {
      final m = row('1', subject: 'ארוחת צהריים ביום שישי');
      expect(summaryMatches(m, 'צהריים'), isTrue);
      expect(summaryMatches(m, 'ערב'), isFalse);
    });

    test('the same message in two folders is one row, newest first', () {
      final rows = mergeResults([
        row('5', folder: 'INBOX', mid: '<x@a>', day: 2),
        row('99', folder: '[Gmail]/All Mail', mid: '<x@a>', day: 2),
        row('6', folder: 'INBOX', mid: '<y@a>', day: 3),
        row('7', folder: 'INBOX', day: 1),
      ]);
      expect([for (final r in rows) r.id], ['6', '5', '7']);
    });

    test('the server is asked about the open folder and All mail', () {
      const folders = [
        MailFolder(id: 'INBOX', name: 'INBOX', role: FolderRole.inbox),
        MailFolder(id: 'All', name: 'All', role: FolderRole.all),
      ];
      expect(searchFolders(folders, 'INBOX'), ['INBOX', 'All']);
      expect(searchFolders(folders, 'All'), ['All']);
      expect(searchFolders(const [], 'INBOX'), ['INBOX']);
    });
  });

  group('disk cache search', () {
    late Directory dir;
    late DiskMailCache cache;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mail_search');
      cache = await DiskMailCache.open(
        appKey: Uint8List.fromList(List.generate(32, (i) => i)),
        path: '${dir.path}/c.db',
      );
      await cache.applyChanges(
        'a1',
        'INBOX',
        FolderChanges(
          state: 's',
          upserted: [
            row('1', subject: 'Lunch 50% off', day: 1),
            row('2', subject: 'פגישה מחר', day: 2),
            row('3', subject: 'Other', from: 'bank@example.com', day: 3),
            row('5', subject: r'Files in C:\Users\dana', day: 4),
          ],
        ),
      );
      await cache.applyChanges(
        'a1',
        'Archive',
        FolderChanges(
          state: 's',
          upserted: [row('4', folder: 'Archive', subject: 'Lunch again')],
        ),
      );
      await cache.applyChanges(
        'a2',
        'INBOX',
        FolderChanges(
          state: 's',
          upserted: [row('9', subject: 'Lunch')],
        ),
      );
    });
    tearDown(() async {
      cache.close();
      await dir.delete(recursive: true);
    });

    test('finds in every folder of the account only', () async {
      final found = await cache.search('a1', 'lunch');
      expect(
        {for (final m in found) '${m.folderId}/${m.id}'},
        {'INBOX/1', 'Archive/4'},
      );
    });

    test('Hebrew, wildcards and JSON keys', () async {
      expect([for (final m in await cache.search('a1', 'מחר')) m.id], ['2']);
      expect([for (final m in await cache.search('a1', '50%')) m.id], ['1']);
      // "s" is a JSON key in every row, but only matches real text.
      expect(await cache.search('a1', '"f"'), isEmpty);
      expect([for (final m in await cache.search('a1', 'bank')) m.id], ['3']);
      // JSON doubles a backslash, so such words skip the SQL narrowing.
      expect(
        [for (final m in await cache.search('a1', r'C:\Users')) m.id],
        ['5'],
      );
    });
  });

  testWidgets('search shows saved mail, then what the server found', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    // "falafel" is only in the text, which only the server searches.
    await tester.enterText(find.byType(TextField), 'falafel');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Lunch on Friday?'), findsOneWidget);
    expect(find.text('Your statement'), findsNothing);
    expect(server.calls, contains('search INBOX falafel'));

    // Saved on the phone: found by sender without the text.
    await tester.enterText(find.byType(TextField), 'bank');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Your statement'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget, reason: 'folder shown');

    await tester.tap(find.text('Your statement'));
    await tester.pumpAndSettle();
    expect(find.text('Balance attached'), findsOneWidget);
  });

  testWidgets('an old search result past the loaded page can be starred', (
    tester,
  ) async {
    final mail = mailbox();
    mail.add(
      'INBOX',
      from: 'shop@example.com',
      subject: 'Old order 77',
      seen: true,
      date: DateTime(2025, 1, 1),
      text: 'Long ago.',
    );
    for (var i = 0; i < 60; i++) {
      mail.add(
        'INBOX',
        from: 'news@example.com',
        subject: 'News $i',
        seen: true,
        date: DateTime(2026, 10, 1 + i % 28, i % 24),
        text: 'News.',
      );
    }
    await pumpHome(tester, mail: mail);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Old order');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Old order 77'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Star'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove star'), findsOneWidget);
    expect(
      server.calls.where((c) => c.startsWith('setFlagged INBOX')),
      isNotEmpty,
    );
  });

  testWidgets('offline, search shows only saved mail and says so', (
    tester,
  ) async {
    await pumpHome(tester);
    server.failWith = MailFailure.offline;
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lunch');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Lunch on Friday?'), findsOneWidget);
    expect(find.textContaining('saved on this phone'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nothing like this');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('No messages found'), findsOneWidget);
  });

  testWidgets('move to folder from the message', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    // Not the folder it is in.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Inbox'),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Receipts'));
    await tester.pumpAndSettle();
    expect(find.text('Moved to Receipts'), findsOneWidget);
    expect(server.calls.where((c) => c.startsWith('move INBOX')), hasLength(1));
    expect(server.inFolder('Receipts').map((m) => m.subject), [
      'Order 1234',
      'Lunch on Friday?',
    ]);
    expect(find.text('Lunch on Friday?'), findsNothing, reason: 'off the list');
  });

  testWidgets('long press: read, star and move', (tester) async {
    await pumpHome(tester);
    await tester.longPress(find.text('Your statement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as read'));
    await tester.pumpAndSettle();
    expect(server.calls, contains(startsWith('setSeen INBOX')));

    await tester.longPress(find.text('Your statement'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as unread'), findsOneWidget);
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(server.calls, contains(endsWith('true')));

    await tester.longPress(find.text('Your statement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(server.inFolder('Archive').single.subject, 'Your statement');
  });

  testWidgets('all inboxes: both accounts, newest first, with the account', (
    tester,
  ) async {
    final gmail = FakeMailServer()
      ..add(
        'INBOX',
        from: 'yoni@gmail.com',
        subject: 'Photos from the trip',
        date: DateTime(2026, 11, 29, 20),
      );
    await pumpHome(
      tester,
      accounts: const [work, second],
      servers: {'a2': gmail},
    );
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All inboxes'));
    await tester.pumpAndSettle();

    final subjects = [
      'Your statement',
      'Photos from the trip',
      'Lunch on Friday?',
    ];
    final ys = [for (final s in subjects) tester.getTopLeft(find.text(s)).dy];
    expect(ys, orderedEquals([...ys]..sort()), reason: 'newest first');
    expect(find.text('Dana (Gmail)'), findsOneWidget);
    expect(find.text('Dana Levi'), findsNWidgets(2));

    // Swiping a Gmail row archives it on Gmail's server, not the other.
    gmail.folders.add(
      const MailFolder(
        id: 'Archive',
        name: 'Archive',
        role: FolderRole.archive,
      ),
    );
    await tester.drag(find.text('Photos from the trip'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(gmail.calls, contains(startsWith('move INBOX')));
    expect(server.calls.where((c) => c.startsWith('move')), isEmpty);
  });

  testWidgets('Hebrew: search and all inboxes fit right to left', (
    tester,
  ) async {
    await pumpHome(
      tester,
      accounts: const [work, second],
      servers: {'a2': FakeMailServer()},
      locale: ZtLanguages.hebrew,
    );
    await tester.tap(find.byTooltip('חיפוש'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('חיפוש בדואר'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DrawerButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('כל תיבות הדואר הנכנס'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final title = tester.getTopRight(find.text('כל תיבות הדואר הנכנס').first);
    expect(title.dx, greaterThan(200), reason: 'title starts on the right');
  });
}
