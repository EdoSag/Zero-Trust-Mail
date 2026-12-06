import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/compose/draft.dart';
import 'package:zerotrust_mail/compose/file_pick.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/home_page.dart';

import 'support/app.dart';

FakeMailServer filled() => FakeMailServer()
  ..add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa Cohen',
    to: const [
      MailAddress('dana@example.com', 'Dana Levi'),
      MailAddress('avi@example.com', 'Avi'),
    ],
    cc: const [MailAddress('team@example.com')],
    messageIdHeader: '<lunch@example.com>',
    subject: 'Lunch on Friday?',
    text: 'Shall we meet at 1?\nAt the usual place.',
    attachments: const [
      AttachmentInfo(
        partId: '2',
        fileName: 'menu.pdf',
        mimeType: 'application/pdf',
        size: 4000,
      ),
      AttachmentInfo(
        partId: '3',
        fileName: 'logo.png',
        mimeType: 'image/png',
        size: 300,
        inline: true,
      ),
    ],
  );

Future<void> openHome(
  WidgetTester tester, {
  FakeMailServer? mail,
  Locale locale = ZtLanguages.english,
  AttachmentPicker? picker,
}) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: const [work],
      secrets: const {'a1': 'pw'},
      mail: mail ?? filled(),
      locale: locale,
      picker: picker,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> startNew(WidgetTester tester) async {
  await tester.tap(find.byType(FloatingActionButton));
  await tester.pumpAndSettle();
}

Future<void> send(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Send'));
  await tester.pumpAndSettle();
  // Past the seconds Undo is offered, when the outbox sends it.
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

Finder field(String key) => find.byKey(Key('compose-$key'));

String textOf(WidgetTester tester, String key) =>
    tester.widget<TextField>(field(key)).controller!.text;

void main() {
  group('addresses', () {
    test('names, quotes and bare addresses; bad ones are kept apart', () {
      final r = parseAddresses(
        'Noa Cohen <noa@example.com>, "Levi, Dana" <dana@example.com>;'
        ' avi@example.com\nnot-an-address, NOA@example.com, ',
      );
      expect(r.valid, const [
        MailAddress('noa@example.com', 'Noa Cohen'),
        MailAddress('dana@example.com', 'Levi, Dana'),
        MailAddress('avi@example.com'),
      ]);
      expect(r.invalid, ['not-an-address']);
      expect(parseAddresses('  ').valid, isEmpty);
      expect(parseAddresses('a@b').invalid, ['a@b']);
      // A second address typed without a comma is never dropped silently.
      expect(
        parseAddresses('Alice <alice@example.com> bob@example.com').invalid,
        ['Alice <alice@example.com> bob@example.com'],
      );
      // Escaped quotes and commas stay inside the name.
      expect(
        parseAddresses(r'"Doe, \"John, Jr.\"" <john@example.com>').valid,
        const [MailAddress('john@example.com', 'Doe, "John, Jr."')],
      );
    });

    test('what a field shows reads back to the same addresses', () {
      const list = [
        MailAddress('noa@example.com', 'Noa Cohen'),
        MailAddress('dana@example.com', 'Levi, Dana'),
        MailAddress('avi@example.com'),
        MailAddress('yael@example.com', 'יעל כהן'),
        MailAddress('j@example.com', r'Doe, "J\R"'),
      ];
      final text = formatAddresses(list);
      expect(
        text,
        'Noa Cohen <noa@example.com>, "Levi, Dana" <dana@example.com>, '
        'avi@example.com, יעל כהן <yael@example.com>, '
        r'"Doe, \"J\\R\"" <j@example.com>',
      );
      expect(parseAddresses(text).valid, list);
    });
  });

  test('subjects get one Re: or Fwd:, never two', () {
    expect(replySubject('Lunch'), 'Re: Lunch');
    expect(replySubject('RE: Lunch'), 'RE: Lunch');
    expect(replySubject('Aw: Mittag'), 'Aw: Mittag');
    expect(forwardSubject('Lunch'), 'Fwd: Lunch');
    expect(forwardSubject('FW: Lunch'), 'FW: Lunch');
    expect(replySubject(''), 'Re: ');
  });

  test('quotes mark every line', () {
    expect(quote('One\n\nTwo\n> old\n'), '> One\n>\n> Two\n>> old');
  });

  group('drafts', () {
    final message = MessageSummary(
      id: '7',
      folderId: 'INBOX',
      from: const MailAddress('noa@example.com', 'Noa'),
      to: const [
        MailAddress('dana@example.com', 'Dana'),
        MailAddress('avi@example.com'),
      ],
      cc: const [MailAddress('NOA@example.com'), MailAddress('t@example.com')],
      subject: 'Lunch',
      date: DateTime(2026, 11, 30),
      messageIdHeader: '<m2@example.com>',
      references: const ['<m1@example.com>'],
    );
    Draft draft(ComposeMode mode, {MessageSummary? of}) => draftFrom(
      mode: mode,
      message: of ?? message,
      accountId: 'a1',
      ownEmails: {'Dana@example.com'},
      bodyText: 'Hi\nthere',
      quoteHeader: 'On Monday, Noa wrote:',
      forwardHeader: '--- Forwarded ---',
      attachments: const [
        AttachmentInfo(
          partId: '2',
          fileName: 'a.pdf',
          mimeType: 'x/y',
          size: 1,
        ),
        AttachmentInfo(
          partId: '3',
          fileName: 'b.png',
          mimeType: 'x/y',
          size: 1,
          inline: true,
        ),
      ],
    );

    test('reply goes to the sender and threads under the message', () {
      final d = draft(ComposeMode.reply);
      expect(d.to, const [MailAddress('noa@example.com', 'Noa')]);
      expect(d.cc, isEmpty);
      expect(d.subject, 'Re: Lunch');
      expect(d.text, '\n\nOn Monday, Noa wrote:\n> Hi\n> there\n');
      expect(d.inReplyTo, '<m2@example.com>');
      expect(d.references, ['<m1@example.com>', '<m2@example.com>']);
    });

    test('reply uses Reply-To when the sender set one', () {
      final d = draft(
        ComposeMode.reply,
        of: MessageSummary(
          id: '8',
          folderId: 'INBOX',
          from: const MailAddress('news@example.com'),
          replyTo: const [MailAddress('help@example.com')],
          subject: 'News',
          date: DateTime(2026),
        ),
      );
      expect(d.to, const [MailAddress('help@example.com')]);
    });

    test('reply all leaves out me and anyone twice', () {
      final d = draft(ComposeMode.replyAll);
      expect(d.to, const [MailAddress('noa@example.com', 'Noa')]);
      expect(d.cc, const [
        MailAddress('avi@example.com'),
        MailAddress('t@example.com'),
      ]);
    });

    test('replying to my own sent message goes to its recipients', () {
      final mine = MessageSummary(
        id: '9',
        folderId: 'Sent',
        from: const MailAddress('dana@example.com'),
        to: const [MailAddress('noa@example.com')],
        subject: 'Plans',
        date: DateTime(2026),
      );
      expect(draft(ComposeMode.reply, of: mine).to, const [
        MailAddress('noa@example.com'),
      ]);
    });

    test('forward carries the text and the attached files only', () {
      final d = draft(ComposeMode.forward);
      expect(d.to, isEmpty);
      expect(d.subject, 'Fwd: Lunch');
      expect(d.text, '\n\n--- Forwarded ---\n\nHi\nthere\n');
      expect(d.inReplyTo, isNull);
      expect(d.forwarded.map((f) => f.info.fileName), ['a.pdf']);
      expect(d.forwarded.single.messageId, '7');
    });
  });

  test('file types come from the name', () {
    expect(mimeTypeOf('report.pdf'), 'application/pdf');
    expect(mimeTypeOf('photo.JPG'), 'image/jpeg');
    expect(mimeTypeOf('noextension'), 'application/octet-stream');
  });

  testWidgets('a new message is sent from the inbox', (tester) async {
    await openHome(tester);
    await startNew(tester);
    expect(find.text('New message'), findsOneWidget);
    expect(find.text('dana@example.com'), findsOneWidget);

    await tester.enterText(
      field('to'),
      'Noa <noa@example.com>, avi@example.com',
    );
    await tester.enterText(field('subject'), 'Picnic');
    await tester.enterText(field('body'), 'Sunday at 11?');
    await send(tester);

    final sent = server.sent.single;
    expect(sent.from, const MailAddress('dana@example.com', 'Dana Levi'));
    expect(sent.to, const [
      MailAddress('noa@example.com', 'Noa'),
      MailAddress('avi@example.com'),
    ]);
    expect(sent.subject, 'Picnic');
    expect(sent.text, 'Sunday at 11?');
    expect(sent.inReplyTo, isNull);
    expect(find.text('Lunch on Friday?'), findsOneWidget);
  });

  testWidgets('wrong or missing recipients stop the send', (tester) async {
    await openHome(tester);
    await startNew(tester);
    await send(tester);
    expect(find.text('Add at least one recipient.'), findsOneWidget);

    await tester.enterText(field('to'), 'noa@example.com, noa@');
    await tester.tap(find.byTooltip('Add Cc and Bcc'));
    await tester.pumpAndSettle();
    await tester.enterText(field('bcc'), 'boss at work');
    await send(tester);
    expect(find.text('Check these addresses: noa@'), findsOneWidget);
    expect(find.text('Check these addresses: boss at work'), findsOneWidget);
    expect(server.sent, isEmpty);
  });

  testWidgets('no subject asks first', (tester) async {
    await openHome(tester);
    await startNew(tester);
    await tester.enterText(field('to'), 'noa@example.com');
    await send(tester);
    expect(find.text('Send without a subject?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.sent, isEmpty);

    await send(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Send'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(server.sent.single.subject, '');
  });

  testWidgets('reply all from a message: recipients, quote and thread', (
    tester,
  ) async {
    await openHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply all'));
    await tester.pumpAndSettle();

    expect(textOf(tester, 'to'), 'Noa Cohen <noa@example.com>');
    expect(textOf(tester, 'cc'), 'Avi <avi@example.com>, team@example.com');
    expect(textOf(tester, 'subject'), 'Re: Lunch on Friday?');
    expect(textOf(tester, 'body'), contains('> Shall we meet at 1?\n'));
    expect(textOf(tester, 'body'), contains('Noa Cohen <noa@example.com>'));

    await tester.enterText(field('body'), 'Yes!${textOf(tester, 'body')}');
    await send(tester);
    final sent = server.sent.single;
    expect(sent.inReplyTo, '<lunch@example.com>');
    expect(sent.references, ['<lunch@example.com>']);
    expect(sent.text, startsWith('Yes!\n\nOn '));
    expect(sent.cc.length, 2);
    // Back on the message.
    expect(find.text('Reply all'), findsOneWidget);
  });

  testWidgets('Reply all shows only when it reaches more people', (
    tester,
  ) async {
    final mail = FakeMailServer()
      ..add(
        'INBOX',
        from: 'noa@example.com',
        subject: 'Just me',
        date: DateTime(2026, 11, 30),
      )
      // Came by Bcc: the only visible recipient is someone else.
      ..add(
        'INBOX',
        from: 'noa@example.com',
        to: const [MailAddress('avi@example.com')],
        subject: 'Bcc to me',
        date: DateTime(2026, 11, 29),
      );
    await openHome(tester, mail: mail);
    await tester.tap(find.text('Just me'));
    await tester.pumpAndSettle();
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Reply all'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bcc to me'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply all'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'to'), 'noa@example.com');
    expect(textOf(tester, 'cc'), 'avi@example.com');
  });

  testWidgets('forward fetches the attached files when sending', (
    tester,
  ) async {
    await openHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();

    expect(textOf(tester, 'to'), isEmpty);
    expect(textOf(tester, 'subject'), 'Fwd: Lunch on Friday?');
    expect(textOf(tester, 'body'), contains('Forwarded message'));
    expect(textOf(tester, 'body'), contains('At the usual place.'));
    expect(find.text('menu.pdf'), findsOneWidget);
    expect(find.text('logo.png'), findsNothing);

    await tester.enterText(field('to'), 'avi@example.com');
    await send(tester);
    final sent = server.sent.single;
    expect(sent.attachments.single.fileName, 'menu.pdf');
    expect(utf8.decode(sent.attachments.single.bytes), 'file 2');
    expect(server.calls, contains('attachment INBOX 100 2'));
  });

  testWidgets('offline, the message waits in the Outbox and goes later', (
    tester,
  ) async {
    await openHome(tester);
    await startNew(tester);
    await tester.enterText(field('to'), 'noa@example.com');
    await tester.enterText(field('subject'), 'Hi');
    await tester.enterText(field('body'), 'Long text I wrote');
    server.failWith = MailFailure.offline;
    await send(tester);

    expect(server.sent, isEmpty);
    expect(
      find.text('Not sent: no connection. It waits in the Outbox.'),
      findsOneWidget,
    );
    final waiting = outboxStore.entries.values.single;
    expect(waiting.attempts, 1);
    expect(waiting.message.text, 'Long text I wrote');
    // Android is asked to try again while the app is closed.
    expect(outboxScheduler.wakes.last, waiting.sendAt);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outbox'));
    await tester.pumpAndSettle();
    expect(find.text('Hi'), findsOneWidget);
    expect(
      find.textContaining('Not sent: no connection. Tries again'),
      findsOneWidget,
    );

    // A minute later the connection is back.
    server.failWith = null;
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(server.sent.single.text, 'Long text I wrote');
    expect(outboxStore.entries, isEmpty);
    expect(find.text('Nothing is waiting to go.'), findsOneWidget);
    expect(outboxScheduler.wakes.last, isNull);
  });

  testWidgets('Undo takes the message back into the compose screen', (
    tester,
  ) async {
    await openHome(tester);
    await startNew(tester);
    await tester.enterText(field('to'), 'noa@example.com');
    await tester.enterText(field('subject'), 'Oops');
    await tester.enterText(field('body'), 'Not yet');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Sending…'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('New message'), findsOneWidget);
    expect(textOf(tester, 'subject'), 'Oops');
    expect(textOf(tester, 'body'), 'Not yet');
    await tester.pump(const Duration(seconds: 10));
    expect(server.sent, isEmpty);
    expect(outboxStore.entries, isEmpty);

    // Back keeps it in Drafts, like any message written.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(server.calls, contains(startsWith('saveDraft')));
  });

  testWidgets('send later waits for its time, and can be sent now', (
    tester,
  ) async {
    await openHome(tester);
    await startNew(tester);
    await tester.enterText(field('to'), 'noa@example.com');
    await tester.enterText(field('subject'), 'Birthday');
    await tester.tap(find.byTooltip('Send later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow morning'));
    await tester.pumpAndSettle();

    final waiting = outboxStore.entries.values.single;
    expect(waiting.later, isTrue);
    expect(waiting.sendAt.hour, 8);
    expect(find.textContaining('Will be sent'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    expect(server.sent, isEmpty);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outbox'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sends '), findsOneWidget);
    await tester.tap(find.text('Send now'));
    await tester.pumpAndSettle();
    expect(server.sent.single.subject, 'Birthday');
  });

  testWidgets('the bin throws a message away after asking', (tester) async {
    await openHome(tester);
    await startNew(tester);
    // Nothing written: back just leaves, nothing saved.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('New message'), findsNothing);

    await startNew(tester);
    await tester.enterText(field('body'), 'Draft');
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this message?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'body'), 'Draft');

    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Discard'));
    await tester.pumpAndSettle();
    expect(find.text('New message'), findsNothing);
    expect(server.sent, isEmpty);
    expect(server.calls.where((c) => c.startsWith('saveDraft')), isEmpty);
  });

  testWidgets('picked files are attached; too big ones are named', (
    tester,
  ) async {
    int? room;
    await openHome(
      tester,
      picker: (max) async {
        room = max;
        return (
          files: [
            OutgoingAttachment(
              fileName: 'plan.txt',
              mimeType: 'text/plain',
              bytes: Uint8List.fromList(utf8.encode('the plan')),
            ),
          ],
          tooBig: ['movie.mp4'],
        );
      },
    );
    await startNew(tester);
    await tester.tap(find.byTooltip('Attach files'));
    await tester.pumpAndSettle();
    expect(room, 18 * 1024 * 1024);
    expect(find.text('plan.txt (8 B)'), findsOneWidget);
    expect(find.text('Too big to attach: movie.mp4'), findsOneWidget);

    await tester.enterText(field('to'), 'noa@example.com');
    await tester.enterText(field('subject'), 'Plan');
    await send(tester);
    expect(server.sent.single.attachments.single.fileName, 'plan.txt');
  });

  testWidgets('removing an attachment leaves it out', (tester) async {
    await openHome(tester);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove menu.pdf'));
    await tester.pumpAndSettle();
    await tester.enterText(field('to'), 'avi@example.com');
    await send(tester);
    expect(server.sent.single.attachments, isEmpty);
    expect(server.calls.where((c) => c.startsWith('attachment')), isEmpty);
  });

  testWidgets('Hebrew compose: right to left, nothing overflows', (
    tester,
  ) async {
    await openHome(tester, locale: ZtLanguages.hebrew);
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    expect(find.text('השב לכולם'), findsOneWidget);
    await tester.tap(find.text('השב'));
    await tester.pumpAndSettle();
    expect(find.text('נושא'), findsOneWidget);
    expect(Directionality.of(tester.element(field('body'))), TextDirection.rtl);
    expect(textOf(tester, 'body'), contains('כתב/ה:'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Hebrew send later and outbox fit right to left', (tester) async {
    await openHome(tester, locale: ZtLanguages.hebrew);
    await startNew(tester);
    await tester.enterText(field('to'), 'noa@example.com');
    await tester.enterText(field('subject'), 'יום הולדת');
    await tester.tap(find.byTooltip('שליחה מאוחר יותר'));
    await tester.pumpAndSettle();
    expect(find.text('בשבוע הבא'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('מחר בבוקר'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DrawerButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('דואר יוצא'));
    await tester.pumpAndSettle();
    expect(find.text('יום הולדת'), findsOneWidget);
    expect(find.text('שליחה עכשיו'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
