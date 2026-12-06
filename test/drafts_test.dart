import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/home_page.dart';

import 'support/app.dart';

FakeMailServer withDraft() {
  final mail = FakeMailServer()
    ..folders.add(
      const MailFolder(id: 'Drafts', name: 'Drafts', role: FolderRole.drafts),
    )
    ..add(
      'INBOX',
      from: 'noa@example.com',
      fromName: 'Noa',
      subject: 'Lunch on Friday?',
      messageIdHeader: '<lunch@example.com>',
      text: 'Shall we?',
      attachments: const [
        AttachmentInfo(
          partId: '2',
          fileName: 'menu.pdf',
          mimeType: 'application/pdf',
          size: 6,
        ),
      ],
    );
  return mail;
}

Future<void> openHome(WidgetTester tester, FakeMailServer mail) async {
  await tester.pumpWidget(
    app(
      const HomePage(),
      accounts: const [work],
      secrets: const {'a1': 'pw'},
      mail: mail,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openFolder(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip('Open navigation menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

Finder field(String key) => find.byKey(Key('compose-$key'));

String textOf(WidgetTester tester, String key) =>
    tester.widget<TextField>(field(key)).controller!.text;

List<MessageSummary> drafts() => server.inFolder('Drafts');

void main() {
  testWidgets('back saves what was written to Drafts', (tester) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('to'), 'Avi <avi@example.com>, avi@');
    await tester.tap(find.byTooltip('Add Cc and Bcc'));
    await tester.pumpAndSettle();
    await tester.enterText(field('bcc'), 'boss@example.com');
    await tester.enterText(field('subject'), 'Plans');
    await tester.enterText(field('body'), 'Half written');
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Saved to Drafts'), findsOneWidget);
    expect(find.text('New message'), findsNothing);
    final d = drafts().single;
    expect(d.subject, 'Plans');
    // Only the good address; a draft keeps Bcc.
    expect(d.to, const [MailAddress('avi@example.com', 'Avi')]);
    expect(d.bcc, const [MailAddress('boss@example.com')]);
    expect(d.messageIdHeader, matches(r'^<[0-9a-f-]+@example\.com>$'));
    expect(server.bodies['Drafts/${d.id}']!.text, 'Half written');
    expect(server.sent, isEmpty);
  });

  testWidgets('a draft opens to keep writing, and saves over itself', (
    tester,
  ) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('to'), 'avi@example.com');
    await tester.enterText(field('subject'), 'Plans');
    await tester.enterText(field('body'), 'First');
    await tester.pageBack();
    await tester.pumpAndSettle();
    final id = drafts().single.messageIdHeader;

    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'to'), 'avi@example.com');
    expect(textOf(tester, 'subject'), 'Plans');
    expect(textOf(tester, 'body'), 'First');

    // Unchanged: back saves nothing.
    server.calls.clear();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.startsWith('saveDraft')), isEmpty);

    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    await tester.enterText(field('body'), 'First and second');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(drafts().single.messageIdHeader, id);
    expect(
      server.bodies['Drafts/${drafts().single.id}']!.text,
      'First and second',
    );
  });

  testWidgets('sending a draft removes it, same Message-ID', (tester) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('to'), 'avi@example.com');
    await tester.enterText(field('subject'), 'Plans');
    await tester.pageBack();
    await tester.pumpAndSettle();
    final id = drafts().single.messageIdHeader!;

    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(server.sent.single.messageIdHeader, id);
    expect(server.calls, contains('deleteDraft $id'));
    expect(drafts(), isEmpty);
  });

  testWidgets('a forward saved as a draft keeps its file', (tester) async {
    await openHome(tester, withDraft());
    await tester.tap(find.text('Lunch on Friday?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    await tester.enterText(field('to'), 'avi@example.com');
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Back on the message, then the inbox.
    await tester.pageBack();
    await tester.pumpAndSettle();

    final d = drafts().single;
    expect(d.subject, 'Fwd: Lunch on Friday?');
    expect(
      server.bodies['Drafts/${d.id}']!.attachments.single.fileName,
      'menu.pdf',
    );

    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Fwd: Lunch on Friday?'));
    await tester.pumpAndSettle();
    expect(find.text('menu.pdf'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    final sent = server.sent.single;
    expect(sent.attachments.single.fileName, 'menu.pdf');
    expect(utf8.decode(sent.attachments.single.bytes), 'file 2');
  });

  testWidgets('a draft that cannot be saved asks before it is lost', (
    tester,
  ) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('body'), 'Precious');
    server.failWith = MailFailure.offline;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Draft not saved'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'body'), 'Precious');

    server.failWith = null;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(drafts().single.subject, '');
    expect(find.text('Saved to Drafts'), findsOneWidget);
  });

  testWidgets('the bin on a saved draft deletes it', (tester) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('subject'), 'Throwaway');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Throwaway'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Discard'));
    await tester.pumpAndSettle();
    expect(drafts(), isEmpty);
  });

  testWidgets('a draft opened once opens again offline', (tester) async {
    await openHome(tester, withDraft());
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('subject'), 'Plans');
    await tester.enterText(field('body'), 'Kept here');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    server.failWith = MailFailure.offline;
    server.calls.clear();
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'body'), 'Kept here');
    expect(server.calls.where((c) => c.startsWith('body')), isEmpty);
  });

  testWidgets('a draft moved to another account goes with it', (tester) async {
    const gmail = MailAccount(
      id: 'a2',
      email: 'dana@gmail.com',
      protocol: MailProtocol.imap,
      incoming: MailServer(host: 'imap.gmail.com', port: 993),
      outgoing: MailServer(host: 'smtp.gmail.com', port: 465),
      order: 1,
    );
    final first = withDraft();
    final second = FakeMailServer();
    await tester.pumpWidget(
      app(
        const HomePage(),
        accounts: const [work, gmail],
        secrets: const {'a1': 'pw', 'a2': 'pw2'},
        mail: first,
        servers: {'a1': first, 'a2': second},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('subject'), 'Plans');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(first.inFolder('Drafts'), hasLength(1));

    await openFolder(tester, 'Drafts');
    await tester.tap(find.text('Plans'));
    await tester.pumpAndSettle();
    // Only the sending account changes.
    await tester.tap(find.text('dana@example.com').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('dana@gmail.com').last);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(second.inFolder('Drafts').single.subject, 'Plans');
    expect(first.inFolder('Drafts'), isEmpty);
  });
}
