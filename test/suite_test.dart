import 'dart:convert';

import 'package:enough_mail/enough_mail.dart' as em;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/app/mail_prefs.dart';
import 'package:zerotrust_mail/protocol/imap_backend.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/suite/invite.dart';
import 'package:zerotrust_mail/suite/suite_host.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/settings_page.dart';
import 'package:zt_recurrence/zt_recurrence.dart' show icsLines;

import 'support/app.dart';

/// Berlin's zone, as Google and Outlook describe it in an invite.
const berlin = '''BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:DAYLIGHT
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
DTSTART:19700329T020000
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
BEGIN:STANDARD
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
DTSTART:19701025T030000
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
END:VTIMEZONE''';

String invite({
  String method = 'REQUEST',
  String start = 'DTSTART;TZID=Europe/Berlin:20261210T100000',
  String end = 'DTEND;TZID=Europe/Berlin:20261210T113000',
  String partstat = 'NEEDS-ACTION',
}) =>
    '''BEGIN:VCALENDAR
PRODID:-//Google Inc//Google Calendar 70.9054//EN
VERSION:2.0
METHOD:$method
$berlin
BEGIN:VEVENT
$start
$end
DTSTAMP:20261201T090000Z
ORGANIZER;CN=Noa Cohen:mailto:noa@example.com
UID:abc123@google.com
ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED;CN=Noa
  Cohen:mailto:noa@example.com
ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=$partstat;CN=dana@
 example.com:mailto:dana@example.com
SEQUENCE:2
SUMMARY:Planning\\, part 2
LOCATION:Room 4\\; second floor
DESCRIPTION:Bring the numbers.\\nThanks!
BEGIN:VALARM
ACTION:DISPLAY
DESCRIPTION:Reminder
TRIGGER:-P0DT0H10M0S
END:VALARM
END:VEVENT
END:VCALENDAR
'''
        .replaceAll('\n', '\r\n');

FakeMailServer withInvite(String ics) => FakeMailServer()
  ..add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa Cohen',
    subject: 'Invitation: Planning, part 2',
    messageIdHeader: '<inv@example.com>',
    text: 'You are invited.',
    invite: ics,
    date: DateTime(2026, 12, 1, 9),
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
  group('invites', () {
    test('what, when, where and who, in UTC', () {
      final i = Invite.parse(invite())!;
      expect(i.method, InviteMethod.request);
      expect(i.uid, 'abc123@google.com');
      expect(i.summary, 'Planning, part 2');
      expect(i.location, 'Room 4; second floor');
      expect(i.description, 'Bring the numbers.\nThanks!');
      // Winter in Berlin: UTC+1.
      expect(i.start!.at, DateTime.utc(2026, 12, 10, 9));
      expect(i.end!.at, DateTime.utc(2026, 12, 10, 10, 30));
      expect(i.organizer!.label, 'Noa Cohen');
      expect(i.attendees, hasLength(2));
      expect(i.attendee('DANA@example.com')!.partstat, 'NEEDS-ACTION');
      expect(i.sequence, 2);
    });

    test('summer time, UTC, all-day and a length instead of an end', () {
      final summer = Invite.parse(
        invite(
          start: 'DTSTART;TZID=Europe/Berlin:20260710T100000',
          end: 'DURATION:PT45M',
        ),
      )!;
      expect(summer.start!.at, DateTime.utc(2026, 7, 10, 8));
      expect(summer.end!.at, DateTime.utc(2026, 7, 10, 8, 45));
      final utc = Invite.parse(
        invite(
          start: 'DTSTART:20261210T100000Z',
          end: 'DTEND:20261210T110000Z',
        ),
      )!;
      expect(utc.start!.at, DateTime.utc(2026, 12, 10, 10));
      final day = Invite.parse(
        invite(
          start: 'DTSTART;VALUE=DATE:20261224',
          end: 'DTEND;VALUE=DATE:20261225',
        ),
      )!;
      expect(day.start!.allDay, isTrue);
      expect(day.start!.at, DateTime.utc(2026, 12, 24));
      // A zone the file doesn't describe but the time-zone database knows
      // is read in that zone (the core's IcsFile): winter in Jerusalem is
      // UTC+2.
      final named = Invite.parse(
        invite(
          start: 'DTSTART;TZID=Asia/Jerusalem:20261210T100000',
          end: 'DTEND;TZID=Asia/Jerusalem:20261210T110000',
        ),
      )!;
      expect(named.start!.zone, isNull);
      expect(named.start!.at, DateTime.utc(2026, 12, 10, 8));
      expect(named.end!.at, DateTime.utc(2026, 12, 10, 9));
      // A zone neither describes keeps its own clock and name.
      final custom = Invite.parse(
        invite(
          start: 'DTSTART;TZID=Customized Time Zone:20261210T100000',
          end: 'DTEND;TZID=Customized Time Zone:20261210T110000',
        ),
      )!;
      expect(custom.start!.zone, 'Customized Time Zone');
      expect(custom.start!.at, DateTime.utc(2026, 12, 10, 10));
      expect(Invite.parse('BEGIN:VCALENDAR\r\nEND:VCALENDAR'), isNull);
    });

    test('the reply the organizer\'s calendar reads', () {
      final reply = Invite.parse(invite())!.reply(
        me: 'dana@example.com',
        myName: 'Dana Levi',
        answer: InviteAnswer.accepted,
        now: DateTime.utc(2026, 12, 6, 12),
      );
      final lines = icsLines(reply).map((l) => l.raw).toList();
      expect(lines, contains('METHOD:REPLY'));
      expect(lines, contains('UID:abc123@google.com'));
      expect(lines, contains('SEQUENCE:2'));
      expect(lines, contains('DTSTAMP:20261206T120000Z'));
      expect(lines, contains('DTSTART;TZID=Europe/Berlin:20261210T100000'));
      expect(
        lines,
        contains(
          'ATTENDEE;PARTSTAT=ACCEPTED;CN="Dana Levi":mailto:dana@example.com',
        ),
      );
      expect(
        lines,
        contains('ORGANIZER;CN="Noa Cohen":mailto:noa@example.com'),
      );
      expect(reply, contains('\r\n'));
      for (final l in reply.split('\r\n')) {
        expect(utf8.encode(l).length, lessThanOrEqualTo(75));
      }
    });

    test('found inside the mail', () {
      final raw =
          'From: Noa <noa@example.com>\r\n'
          'To: dana@example.com\r\n'
          'Subject: Invitation\r\n'
          'MIME-Version: 1.0\r\n'
          'Content-Type: multipart/alternative; boundary="b1"\r\n'
          '\r\n'
          '--b1\r\n'
          'Content-Type: text/plain; charset=UTF-8\r\n'
          '\r\n'
          'You are invited.\r\n'
          '--b1\r\n'
          'Content-Type: text/calendar; charset=UTF-8; method=REQUEST\r\n'
          'Content-Transfer-Encoding: base64\r\n'
          '\r\n'
          '${base64.encode(utf8.encode(invite()))}\r\n'
          '--b1--\r\n';
      final body = bodyOf(em.MimeMessage.parseFromText(raw));
      expect(body.text, contains('You are invited.'));
      expect(Invite.parse(body.invite!)!.summary, 'Planning, part 2');
    });

    testWidgets('answered from the message, and added to ZT Calendar', (
      tester,
    ) async {
      final mail = withInvite(invite());
      await openHome(tester, mail);
      await tester.tap(find.text('Invitation: Planning, part 2'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('invite-card')), findsOneWidget);
      expect(find.text('Planning, part 2'), findsOneWidget);
      expect(find.text('Room 4; second floor'), findsOneWidget);
      expect(find.text('Organizer: Noa Cohen'), findsOneWidget);
      expect(find.text('Going?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('invite-accepted')));
      await tester.pumpAndSettle();
      expect(find.text('Answer sent'), findsOneWidget);
      expect(find.text('You answered: Yes'), findsOneWidget);
      // Past Undo, the outbox sends it.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      final sent = mail.sent.single;
      expect(sent.to.single.email, 'noa@example.com');
      expect(sent.subject, 'Accepted: Planning, part 2');
      expect(sent.inReplyTo, '<inv@example.com>');
      final ics = sent.attachments.single;
      expect(ics.mimeType, 'text/calendar; method=REPLY');
      expect(utf8.decode(ics.bytes), contains('PARTSTAT=ACCEPTED'));

      await tester.tap(find.byKey(const Key('invite-add')));
      await tester.pumpAndSettle();
      final (name, type, text) = files.opened.single;
      expect((name, type), ('invite.ics', 'text/calendar'));
      expect(text, contains('UID:abc123@google.com'));
    });

    testWidgets('a canceled event says so and asks nothing', (tester) async {
      await openHome(tester, withInvite(invite(method: 'CANCEL')));
      await tester.tap(find.text('Invitation: Planning, part 2'));
      await tester.pumpAndSettle();
      expect(find.text('This event was canceled'), findsOneWidget);
      expect(find.byKey(const Key('invite-accepted')), findsNothing);
      expect(find.text('Open in calendar'), findsOneWidget);
    });
  });

  group('tasks', () {
    test('subject as the title, sender and text below', () {
      final t = taskFromMessage(
        MessageSummary(
          id: '1',
          folderId: 'INBOX',
          from: const MailAddress('noa@example.com', 'Noa'),
          subject: '  Send the report ',
          date: DateTime(2026),
          preview: 'By Friday please',
        ),
        noSubject: '(no subject)',
      );
      expect(t.title, 'Send the report');
      expect(t.text, 'Noa <noa@example.com>\n\nBy Friday please');
    });

    testWidgets('a message turns into a task in ZT Tasks', (tester) async {
      await openHome(tester, withInvite(invite()));
      await tester.tap(find.text('Invitation: Planning, part 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn into task'));
      await tester.pumpAndSettle();
      final (package, title, text) = suite.shared.single;
      expect(package, ztTasksPackage);
      expect(title, 'Invitation: Planning, part 2');
      expect(text, contains('Noa Cohen <noa@example.com>'));
      expect(text, contains('You are invited.'));

      suite.installed = false;
      await tester.tap(find.byType(PopupMenuButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn into task'));
      await tester.pumpAndSettle();
      expect(
        find.text('Install ZT Tasks to make tasks from mail'),
        findsOneWidget,
      );
    });
  });

  group('addresses', () {
    testWidgets('typed names find people from mail and from ZT Contacts', (
      tester,
    ) async {
      final mail = FakeMailServer()
        ..add(
          'INBOX',
          from: 'noa@example.com',
          fromName: 'Noa Cohen',
          subject: 'Lunch?',
        )
        ..add('INBOX', from: 'noam@work.example', subject: 'Report');
      await openHome(tester, mail);
      suite.contacts.add(const MailAddress('nora@family.example', 'Nora'));

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      final to = find.byKey(const Key('compose-to'));
      await tester.enterText(to, 'no');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('suggest-noa@example.com')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('suggest-noam@work.example')),
        findsOneWidget,
      );
      // Contacts only once switched on.
      expect(
        find.byKey(const ValueKey('suggest-nora@family.example')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('suggest-noa@example.com')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(to).controller!.text,
        'Noa Cohen <noa@example.com>, ',
      );
      expect(find.byKey(const Key('address-suggestions')), findsNothing);

      // Switched on (Android allows it), contacts come first.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage, skipOffstage: false)),
      );
      suite.allowed = true;
      await container
          .read(mailPrefsProvider.notifier)
          .change((p) => p.copyWith(contactsLookup: true));
      await tester.enterText(to, 'Noa Cohen <noa@example.com>, no');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('suggest-nora@family.example')),
        findsOneWidget,
      );
      // Already a recipient: not offered again.
      expect(
        find.byKey(const ValueKey('suggest-noa@example.com')),
        findsNothing,
      );
    });

    testWidgets('the setting asks Android first', (tester) async {
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: SingleChildScrollView(child: MailViewSwitches()),
          ),
          accounts: const [work],
        ),
      );
      await tester.pumpAndSettle();
      suite.grants = false;
      await tester.tap(find.byKey(const Key('contacts-lookup')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining("can't read the phone's contacts"),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('contacts-lookup')))
            .value,
        isFalse,
      );
      suite.grants = true;
      await tester.tap(find.byKey(const Key('contacts-lookup')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('contacts-lookup')))
            .value,
        isTrue,
      );
    });
  });
}
