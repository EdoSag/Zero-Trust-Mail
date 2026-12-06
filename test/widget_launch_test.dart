import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/credential_store.dart';
import 'package:zerotrust_mail/notify/new_mail_check.dart';
import 'package:zerotrust_mail/notify/notify_host.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/compose_page.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/settings_page.dart';
import 'package:zerotrust_mail/widget/home_widget.dart';
import 'package:zerotrust_mail/widget/launch.dart';

import 'support/app.dart';

MessageSummary msg(String id, {bool seen = false, int minute = 0}) =>
    MessageSummary(
      id: id,
      folderId: 'INBOX',
      from: MailAddress('$id@example.com', 'Sender $id'),
      subject: 'Subject $id',
      date: DateTime.utc(2026, 12, 6, 9, minute),
      seen: seen,
    );

FakeMailServer inbox() => FakeMailServer()
  ..add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa Cohen',
    subject: 'Lunch on Thursday?',
    date: DateTime(2026, 12, 6, 10),
  )
  ..add(
    'INBOX',
    from: 'dan@example.com',
    subject: 'Old news',
    date: DateTime(2026, 12, 1),
    seen: true,
  );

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

void main() {
  group('mailto links', () {
    test('addresses, copies, subject and body', () {
      final d = draftFromMailto(
        Uri.parse(
          'mailto:noa@example.com,dan@example.com'
          '?cc=dana@example.com&SUBJECT=Hi%20there&body=Line%201%0ALine%202'
          '&bcc=boss@example.com&to=ron@example.com',
        ),
      );
      expect(d.to.map((a) => a.email), [
        'noa@example.com',
        'dan@example.com',
        'ron@example.com',
      ]);
      expect(d.cc.single.email, 'dana@example.com');
      expect(d.bcc.single.email, 'boss@example.com');
      expect(d.subject, 'Hi there');
      expect(d.text, 'Line 1\nLine 2');
    });

    test("Android's extras fill what the link leaves out", () {
      final d = draftFromMailto(
        Uri.parse('mailto:'),
        to: ['noa@example.com', 'not an address'],
        subject: 'From another app',
        text: 'Shared text',
      );
      expect(d.to.single.email, 'noa@example.com');
      expect(d.subject, 'From another app');
      expect(d.text, 'Shared text');
      // The link wins where it says something.
      final e = draftFromMailto(
        Uri.parse('mailto:a@example.com?subject=Link'),
        subject: 'Extra',
      );
      expect(e.subject, 'Link');
    });

    test('broken encoding and odd subjects do no harm', () {
      final d = draftFromMailto(
        Uri.parse('mailto:noa@example.com?subject=50%25%20off%0D%0ABcc:x'),
      );
      expect(d.subject, '50% off Bcc:x');
      expect(draftFromMailto(null).to, isEmpty);
    });

    test('what Android hands over', () {
      final compose = LaunchRequest.fromMap({
        'kind': 'compose',
        'mailto': 'mailto:noa@example.com?subject=Hi',
        'to': null,
      });
      expect(compose, isA<ComposeRequest>());
      expect((compose! as ComposeRequest).draft.subject, 'Hi');
      final blank = LaunchRequest.fromMap({'kind': 'compose'});
      expect((blank! as ComposeRequest).draft.to, isEmpty);
      final inbox = LaunchRequest.fromMap({'kind': 'inbox', 'account': 'a1'});
      expect((inbox! as InboxRequest).accountId, 'a1');
      expect(LaunchRequest.fromMap({'kind': 'other'}), isNull);
      expect(LaunchRequest.fromMap('nope'), isNull);
      // A link of another kind is not used as a mailto: link.
      final web = LaunchRequest.fromMap({
        'kind': 'compose',
        'mailto': 'https://example.com/?to=x@example.com',
      });
      expect((web! as ComposeRequest).draft.to, isEmpty);
    });

    testWidgets('a link from another app starts a new message', (tester) async {
      await openHome(tester, inbox());
      launches.open(
        LaunchRequest.fromMap({
          'kind': 'compose',
          'mailto': 'mailto:noa@example.com?subject=Tickets',
        })!,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ComposePage), findsOneWidget);
      expect(find.text('noa@example.com'), findsOneWidget);
      expect(find.text('Tickets'), findsOneWidget);
    });
  });

  group('home screen widget', () {
    test(
      'counts unread among the newest, lists them only with details',
      () async {
        final host = FakeWidgetHost();
        final messages = [
          msg('1', minute: 1),
          msg('2', seen: true, minute: 2),
          msg('3', minute: 3),
        ];
        await showInboxOnWidget(host, 'a1', messages, details: false);
        expect(host.shown['a1']!.unread, 2);
        expect(host.shown['a1']!.rows, isEmpty);
        expect(host.shown['a1']!.more, isFalse);

        await showInboxOnWidget(host, 'a1', messages, details: true);
        expect(host.shown['a1']!.rows.map((r) => r.subject), [
          'Subject 3',
          'Subject 1',
        ]);
        expect(host.shown['a1']!.rows.first.from, 'Sender 3');

        // Every one of the newest unread: at least that many.
        final many = [for (var i = 0; i < 30; i++) msg('$i', minute: i)];
        await showInboxOnWidget(host, 'a1', many, details: true);
        expect(host.shown['a1']!.unread, widgetWindow);
        expect(host.shown['a1']!.more, isTrue);
        expect(host.shown['a1']!.rows, hasLength(widgetRows));
      },
    );

    testWidgets('the inbox tells the widget, details only when allowed', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: Column(
              children: [
                WidgetDetailsSwitch(),
                Expanded(child: HomePage()),
              ],
            ),
          ),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
          mail: inbox(),
        ),
      );
      await tester.pumpAndSettle();
      expect(homeWidget.shown['a1']!.unread, 1);
      expect(homeWidget.shown['a1']!.rows, isEmpty);

      expect(find.text('Show details on the home screen'), findsOneWidget);
      await tester.tap(find.byKey(const Key('widget-details')));
      await tester.pumpAndSettle();
      expect(await notifyPrefs.read(widgetDetailsKey), 'true');
      // The inbox tells it again, with who wrote.
      final row = homeWidget.shown['a1']!.rows.single;
      expect(row.from, 'Noa Cohen');
      expect(row.subject, 'Lunch on Thursday?');

      // Read: nothing unread is left.
      await tester.tap(find.text('Lunch on Thursday?'));
      await tester.pumpAndSettle();
      expect(homeWidget.shown['a1']!.unread, 0);
      expect(homeWidget.shown['a1']!.rows, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Off again: what the widget kept goes at once, then only the count.
      await tester.tap(find.byKey(const Key('widget-details')));
      await tester.pumpAndSettle();
      expect(homeWidget.cleared, 1);
      expect(homeWidget.shown['a1']!.rows, isEmpty);
    });

    testWidgets('a widget row opens the inbox', (tester) async {
      await openHome(tester, inbox());
      await tester.tap(find.text('Lunch on Thursday?'));
      await tester.pumpAndSettle();
      launches.open(const InboxRequest('a1'));
      await tester.pumpAndSettle();
      // Back at the list.
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    test('the background check keeps it current', () async {
      final store = InMemoryPreferencesStore();
      await const NotifySettings(
        on: true,
      ).withAccounts(const [work]).save(store);
      await store.write(widgetDetailsKey, 'true');
      final secrets = InMemoryCredentialStore()..secrets['a1'] = 'pw';
      final mail = inbox();
      final host = FakeWidgetHost();
      await runNewMailCheck(
        store: store,
        credentials: secrets,
        connect: (account, secret) => FakeBackend(mail, account, secret),
        host: _SilentNotifyHost(),
        widget: host,
      );
      expect(host.shown['a1']!.unread, 1);
      expect(host.shown['a1']!.rows.single.from, 'Noa Cohen');
    });
  });
}

class _SilentNotifyHost implements NotifyHost {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<bool>.value(true);
}
