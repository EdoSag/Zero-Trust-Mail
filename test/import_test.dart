import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/import/importer.dart';
import 'package:zerotrust_mail/import/mbox.dart';
import 'package:zerotrust_mail/protocol/imap_backend.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/import_page.dart';

import 'support/app.dart';

const gmail = MailAccount(
  id: 'g',
  email: 'dana@gmail.com',
  protocol: MailProtocol.imap,
  incoming: MailServer(host: 'imap.gmail.com', port: 993),
  outgoing: MailServer(host: 'smtp.gmail.com', port: 465),
);

const zt = MailAccount(
  id: 'z',
  email: 'dana@ztmail.me',
  protocol: MailProtocol.imap,
  incoming: MailServer(host: 'mx1.ztmail.me', port: 993),
  outgoing: MailServer(host: 'mx1.ztmail.me', port: 465),
  order: 1,
);

Future<List<Uint8List?>> split(String text, {int chunk = 3, int? max}) {
  final bytes = utf8.encode(text);
  final chunks = [
    for (var i = 0; i < bytes.length; i += chunk)
      bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk),
  ];
  return mboxMessages(
    Stream.fromIterable(chunks),
    maxBytes: max ?? maxImportedMessageBytes,
  ).toList();
}

String text(Uint8List? b) => utf8.decode(b!);

/// A Gmail account with mail in three folders and a ZT mailbox that
/// already has one of the messages.
(FakeMailServer, FakeMailServer) twoServers() {
  final source = FakeMailServer()
    ..folders.add(
      const MailFolder(
        id: '[Gmail]/All Mail',
        name: 'All Mail',
        role: FolderRole.all,
      ),
    );
  final target = FakeMailServer();
  for (final (folder, subject, id, seen, flagged) in [
    ('INBOX', 'Lunch', '<lunch@x>', true, false),
    ('INBOX', 'Invoice', '<invoice@x>', false, true),
    ('INBOX', 'Already moved', '<moved@x>', true, false),
    ('Receipts', 'Order 1', '<order1@x>', true, false),
    ('Trash', 'Junk offer', '<offer@x>', true, false),
    ('[Gmail]/All Mail', 'Lunch', '<lunch@x>', true, false),
    // Archived in Gmail: only in All mail.
    ('[Gmail]/All Mail', 'Archived note', '<note@x>', true, false),
  ]) {
    _addWithId(source, folder, subject, id, seen: seen, flagged: flagged);
  }
  _addWithId(target, 'INBOX', 'Already moved', '<moved@x>');
  return (source, target);
}

void _addWithId(
  FakeMailServer s,
  String folder,
  String subject,
  String messageId, {
  bool seen = true,
  bool flagged = false,
}) {
  s.add(
    folder,
    from: 'noa@example.com',
    subject: subject,
    seen: seen,
    flagged: flagged,
    messageIdHeader: messageId,
  );
}

Future<void> openImport(
  WidgetTester tester, {
  required FakeMailServer source,
  required FakeMailServer target,
  List<ImportFile> files = const [],
  Locale locale = ZtLanguages.english,
}) async {
  await tester.pumpWidget(
    app(
      const ImportPage(),
      accounts: const [gmail, zt],
      secrets: const {'g': 'pw', 'z': 'pw'},
      servers: {'g': source, 'z': target},
      importPicker: () async => files,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

/// Lets the import run to its end: file reading uses timers, which
/// pumpAndSettle alone doesn't wait for.
Future<void> finishImport(WidgetTester tester) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (find.text('Pause').evaluate().isEmpty &&
        find.text('השהיה').evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<void> startAccountImport(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Start import'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text('Start import'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Start import'));
  await finishImport(tester);
}

List<String> subjectsIn(FakeMailServer s, String folder) =>
    s.inFolder(folder).map((m) => m.subject).toList();

/// A file read in [parts]. Not Stream.fromIterable: stopping one early
/// never finishes under the test clock.
Stream<List<int>> chunks(List<List<int>> parts) async* {
  for (final p in parts) {
    yield p;
  }
}

ImportFile fileOf(String name, String content) {
  final bytes = utf8.encode(content);
  return ImportFile(
    name: name,
    size: bytes.length,
    open: () => chunks([bytes.sublist(0, 10), bytes.sublist(10)]),
  );
}

const takeout =
    'From 1781234567890@xxx Mon Nov 30 09:15:00 +0000 2026\n'
    'X-GM-THRID: 1\n'
    'X-Gmail-Labels: Inbox,Unread,Category Personal\n'
    'Message-ID: <a@x>\n'
    'Date: Mon, 30 Nov 2026 09:15:00 +0200\n'
    'Subject: New one\n'
    '\n'
    'Hello\n'
    '>From the start\n'
    '\n'
    'From 1781234567891@xxx Mon Nov 30 09:16:00 +0000 2026\n'
    'X-Gmail-Labels: Sent,Opened\n'
    'Message-ID: <b@x>\n'
    'Subject: I wrote this\n'
    '\n'
    'Text\n'
    '\n'
    'From 1781234567892@xxx Mon Nov 30 09:17:00 +0000 2026\n'
    'X-Gmail-Labels: =?UTF-8?B?15jXmdeV15zXmded?=,Starred,Opened\n'
    'Message-ID: <c@x>\n'
    'Subject: Flights\n'
    '\n'
    'Booked\n'
    '\n'
    'From 1781234567893@xxx Mon Nov 30 09:18:00 +0000 2026\n'
    'X-Gmail-Labels: Chat\n'
    'Subject: chat\n'
    '\n'
    'hi\n'
    '\n'
    'From 1781234567894@xxx Mon Nov 30 09:19:00 +0000 2026\n'
    'X-Gmail-Labels: Archived,Opened\n'
    'Message-ID: <d@x>\n'
    'Subject: Kept\n'
    '\n'
    'Old\n';

void main() {
  group('mbox', () {
    test('splits on From lines, any chunking, CRLF out', () async {
      final out = await split(
        'Some preamble\n'
        'From a@b Mon Nov 30 09:15:00 2026\n'
        'Subject: One\n'
        '\n'
        'Line\n'
        '>From me, with love\n'
        '>>From quoted\n'
        'From here on it is body\n'
        '\n'
        '\n'
        'From c@d Tue Dec  1 10:00:00 2026\r\n'
        'Subject: Two\r\n'
        '\r\n'
        'Last\r\n',
      );
      expect(out, hasLength(2));
      expect(
        text(out[0]),
        'Subject: One\r\n\r\nLine\r\nFrom me, with love\r\n>From quoted\r\n'
        'From here on it is body\r\n\r\n',
      );
      expect(text(out[1]), 'Subject: Two\r\n\r\nLast\r\n');
      for (final size in [1, 7, 4096]) {
        expect(
          (await split(takeout, chunk: size)).map(text).toList(),
          (await split(takeout)).map(text).toList(),
        );
      }
    });

    test('too big messages come out empty', () async {
      final out = await split(
        'From a@b Mon Nov 30 09:15:00 2026\nSubject: Big\n\n${'x' * 500}\n'
        'From a@b Mon Nov 30 09:15:00 2026\nSubject: Small\n\nok\n',
        max: 200,
      );
      expect(out.first, isNull);
      expect(text(out.last), 'Subject: Small\r\n\r\nok\r\n');
    });

    test('Takeout labels, read and starred marks', () async {
      final out = await split(takeout);
      final h = out.map((m) => headersOf(m!)).toList();
      expect(h[0].isTakeout, isTrue);
      expect(h[0].labels, ['Inbox', 'Unread', 'Category Personal']);
      expect(h[0].seen, isFalse);
      expect(h[0].messageIdHeader, '<a@x>');
      expect(h[0].date!.toUtc(), DateTime.utc(2026, 11, 30, 7, 15));
      expect(h[2].labels.first, 'טיולים');
      expect(h[2].flagged, isTrue);
      expect(h[2].seen, isTrue);

      expect(placeOf(h[0].labels), (role: FolderRole.inbox, name: null));
      expect(placeOf(h[1].labels), (role: FolderRole.sent, name: null));
      expect(placeOf(h[2].labels), (role: FolderRole.other, name: 'טיולים'));
      expect(placeOf(h[3].labels), isNull);
      expect(placeOf(h[4].labels), (role: FolderRole.archive, name: null));
      expect(placeOf(['Spam', 'Inbox'])!.role, FolderRole.junk);
      expect(
        headersOf(
          utf8.encode('X-Gmail-Labels: "Work, clients",Opened\r\n\r\n'),
        ).labels,
        ['Work, clients', 'Opened'],
      );
    });

    test('other exports: Status and X-Status headers', () {
      Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));
      final unread = headersOf(b('Status: O\r\nSubject: x\r\n\r\nbody'));
      expect(unread.isTakeout, isFalse);
      expect(unread.seen, isFalse);
      final read = headersOf(b('Status: RO\r\nX-Status: F\r\n\r\n'));
      expect(read.seen, isTrue);
      expect(read.flagged, isTrue);
      expect(headersOf(b('Subject: no status\r\n\r\n')).seen, isTrue);
    });

    test('eml files get CRLF line ends', () {
      expect(
        utf8.decode(emlMessage(utf8.encode('A: 1\nB: 2\r\n\nbody\n'))),
        'A: 1\r\nB: 2\r\n\r\nbody\r\n',
      );
    });
  });

  test('IMAP internal dates', () {
    expect(
      internalDateOf('17-Jul-1996 02:44:25 -0700'),
      DateTime.utc(1996, 7, 17, 9, 44, 25),
    );
    expect(
      internalDateOf(' 1-Dec-2026 10:00:00 +0200'),
      DateTime.utc(2026, 12, 1, 8),
    );
    expect(internalDateOf('yesterday'), isNull);
    expect(messageIdOf(' <a@b> '), '<a@b>');
    expect(messageIdOf(''), isNull);
  });

  testWidgets('copies Gmail folders into the ZT mailbox, no duplicates', (
    tester,
  ) async {
    final (source, target) = twoServers();
    await openImport(tester, source: source, target: target);

    // The ZT mailbox is picked as the target; Trash is not ticked.
    expect(find.text('dana@ztmail.me'), findsOneWidget);
    expect(find.text('dana@gmail.com'), findsOneWidget);
    CheckboxListTile tile(String label) =>
        tester.widget(find.widgetWithText(CheckboxListTile, label));
    expect(tile('Inbox').value, isTrue);
    expect(tile('Receipts').value, isTrue);
    expect(tile('Trash').value, isFalse);
    expect(tile('All mail').value, isTrue);

    await startAccountImport(tester);
    expect(find.text('Import finished'), findsOneWidget);
    expect(
      find.text(
        '4 copied · 2 already there or left out · 0 refused by the server',
      ),
      findsOneWidget,
    );
    // All mail adds only what no other folder had, and never downloads
    // the rest.
    expect(subjectsIn(target, 'Archive'), ['Archived note']);
    expect(source.calls, contains('raw [Gmail]/All Mail 106'));
    expect(subjectsIn(target, 'INBOX'), ['Already moved', 'Lunch', 'Invoice']);
    expect(subjectsIn(target, 'Receipts'), ['Order 1']);
    expect(subjectsIn(target, 'Trash'), isEmpty);
    // Read and starred marks travel along.
    final invoice = target.inFolder('INBOX')[2];
    expect(invoice.seen, isFalse);
    expect(invoice.flagged, isTrue);
  });

  testWidgets('starting again copies only what is new', (tester) async {
    final (source, target) = twoServers();
    await openImport(tester, source: source, target: target);
    await startAccountImport(tester);
    source.calls.clear();

    _addWithId(source, 'INBOX', 'Fresh', '<fresh@x>');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await startAccountImport(tester);

    expect(
      find.text(
        '1 copied · 0 already there or left out · 0 refused by the server',
      ),
      findsOneWidget,
    );
    expect(source.calls.where((c) => c.startsWith('raw')), ['raw INBOX 107']);
    expect(subjectsIn(target, 'INBOX').last, 'Fresh');
  });

  testWidgets('a refused message is counted and the rest go on', (
    tester,
  ) async {
    final (source, target) = twoServers();
    target.refuse.add('<lunch@x>');
    await openImport(tester, source: source, target: target);
    await startAccountImport(tester);
    expect(
      find.text(
        '3 copied · 1 already there or left out · 2 refused by the server',
      ),
      findsOneWidget,
    );
    expect(subjectsIn(target, 'INBOX'), ['Already moved', 'Invoice']);
  });

  testWidgets('no connection stops the import and says how to go on', (
    tester,
  ) async {
    final (source, target) = twoServers();
    await openImport(tester, source: source, target: target);
    target.failWith = MailFailure.offline;
    await startAccountImport(tester);
    expect(find.text('Import stopped'), findsOneWidget);
    expect(
      find.text('No connection. Start the same import again to carry on.'),
      findsOneWidget,
    );
  });

  testWidgets('a Takeout file lands in folders by label', (tester) async {
    final (source, target) = twoServers();
    await openImport(
      tester,
      source: source,
      target: target,
      files: [fileOf('All mail Including Spam and Trash.mbox', takeout)],
    );
    await tester.scrollUntilVisible(
      find.text('Choose .mbox or .eml files'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Choose .mbox or .eml files'));
    await finishImport(tester);

    expect(find.text('Import finished'), findsOneWidget);
    expect(subjectsIn(target, 'INBOX'), ['Already moved', 'New one']);
    expect(target.inFolder('INBOX').last.seen, isFalse);
    expect(subjectsIn(target, 'Sent'), ['I wrote this']);
    expect(subjectsIn(target, 'טיולים'), ['Flights']);
    expect(target.inFolder('טיולים').single.flagged, isTrue);
    expect(subjectsIn(target, 'Archive'), ['Kept']);
    expect(
      find.text(
        '4 copied · 1 already there or left out · 0 refused by the server',
      ),
      findsOneWidget,
    );
    // The body keeps its text, with the mbox escaping undone.
    final first = target.appended.first.$2;
    expect(utf8.decode(first.bytes), contains('Hello\r\nFrom the start\r\n'));
    expect(first.date!.toUtc(), DateTime.utc(2026, 11, 30, 7, 15));
  });

  testWidgets('other files go to the Imported folder', (tester) async {
    final (source, target) = twoServers();
    await openImport(
      tester,
      source: source,
      target: target,
      files: [
        fileOf('note.eml', 'Message-ID: <e@x>\nSubject: Saved mail\n\nHi\n'),
      ],
    );
    await tester.scrollUntilVisible(
      find.text('Choose .mbox or .eml files'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Choose .mbox or .eml files'));
    await finishImport(tester);
    expect(subjectsIn(target, 'Imported'), ['Saved mail']);
    expect(
      utf8.decode(target.appended.single.$2.bytes),
      'Message-ID: <e@x>\r\nSubject: Saved mail\r\n\r\nHi\r\n',
    );
  });

  testWidgets('same name and size, different files: both are imported', (
    tester,
  ) async {
    final (source, target) = twoServers();
    final big = Uint8List(1024 * 1024);
    await openImport(
      tester,
      source: source,
      target: target,
      files: [
        fileOf('message.eml', 'Message-ID: <1@x>\nSubject: One\n\nA\n'),
        fileOf('message.eml', 'Message-ID: <2@x>\nSubject: Two\n\nB\n'),
        // Over 50 MB: left out without being held in memory.
        ImportFile(
          name: 'huge.eml',
          size: 60 * big.length,
          open: () => chunks(List.filled(60, big)),
        ),
      ],
    );
    await tester.scrollUntilVisible(
      find.text('Choose .mbox or .eml files'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Choose .mbox or .eml files'));
    await finishImport(tester);
    expect(subjectsIn(target, 'Imported'), ['One', 'Two']);
    expect(
      find.text(
        '2 copied · 1 already there or left out · 0 refused by the server',
      ),
      findsOneWidget,
    );
  });

  testWidgets('one account only: says to add the other first', (tester) async {
    await tester.pumpWidget(
      app(const ImportPage(), accounts: const [zt], secrets: const {'z': 'pw'}),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Add the account you're moving from"),
      findsOneWidget,
    );
    expect(find.text('Choose .mbox or .eml files'), findsOneWidget);
  });

  testWidgets('Hebrew import page: right to left, nothing overflows', (
    tester,
  ) async {
    final (source, target) = twoServers();
    await openImport(
      tester,
      source: source,
      target: target,
      locale: ZtLanguages.hebrew,
    );
    expect(find.text('ייבוא דואר'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('ייבוא דואר'))),
      TextDirection.rtl,
    );
    await tester.scrollUntilVisible(
      find.text('התחלת ייבוא'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('התחלת ייבוא'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('התחלת ייבוא'));
    await finishImport(tester);
    expect(find.text('הייבוא הסתיים'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
