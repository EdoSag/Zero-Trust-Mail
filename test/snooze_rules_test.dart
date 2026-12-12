import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/credential_store.dart';
import 'package:zerotrust_mail/notify/new_mail_check.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/rules/rules.dart';
import 'package:zerotrust_mail/snooze/snooze.dart';
import 'package:zerotrust_mail/sync/mail_service.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/rules_page.dart';

import 'notify_test.dart' show FakeNotifyHost;
import 'support/app.dart';

MessageSummary summary({
  String from = 'noa@example.com',
  String name = 'Noa',
  String subject = 'Hello',
  List<MailAddress> to = const [MailAddress('dana@example.com', 'Dana')],
}) => MessageSummary(
  id: '1',
  folderId: 'INBOX',
  from: MailAddress(from, name),
  to: to,
  subject: subject,
  date: DateTime(2026, 12, 6),
);

SnoozeAlarm alarm(String header, DateTime until) => SnoozeAlarm(
  accountId: 'a1',
  folderId: 'Snoozed',
  messageIdHeader: header,
  returnTo: 'INBOX',
  until: until,
);

void main() {
  group('snooze', () {
    test('kept as JSON, and the phone copy has no subject', () {
      final s = Snooze.create(
        alarm('<a@x>', DateTime(2026, 12, 7, 8)),
        subject: 'Plans',
        from: 'Noa',
      ).wokeAt(DateTime(2026, 12, 7, 8, 1));
      final back = Snooze.fromJson(s.id, s.toJson())!;
      expect(back.subject, 'Plans');
      expect(back.from, 'Noa');
      expect(back.until, DateTime(2026, 12, 7, 8));
      expect(back.back, DateTime(2026, 12, 7, 8, 1));
      expect(back.alarm.toJson().values, isNot(contains('Plans')));
    });

    test('the phone copy of alarms adds, replaces and forgets', () async {
      final alarms = SnoozeAlarms(InMemoryPreferencesStore());
      await alarms.add(alarm('<a@x>', DateTime(2026, 12, 7)));
      await alarms.add(alarm('<b@x>', DateTime(2026, 12, 8)));
      await alarms.add(alarm('<a@x>', DateTime(2026, 12, 9)));
      expect([for (final a in await alarms.all()) a.until.day], [8, 9]);
      await alarms.remove('a1', ['<b@x>']);
      await alarms.remove('other', ['<a@x>']);
      expect(
        [for (final a in await alarms.all()) a.messageIdHeader],
        ['<a@x>'],
      );
    });

    test('today\'s choices', () {
      final morning = snoozeTodayChoices(DateTime(2026, 12, 6, 9, 40));
      expect(morning.laterToday, DateTime(2026, 12, 6, 12));
      expect(morning.thisEvening, DateTime(2026, 12, 6, 18));
      final late = snoozeTodayChoices(DateTime(2026, 12, 6, 18, 30));
      expect(late.laterToday, isNull);
      expect(late.thisEvening, isNull);
    });

    test('waking moves mail back unread; gone mail counts as done', () async {
      final mail = FakeMailServer();
      mail.folders.add(const MailFolder(id: 'Snoozed', name: 'Snoozed'));
      final m = mail.add(
        'Snoozed',
        from: 'noa@example.com',
        messageIdHeader: '<a@x>',
        seen: true,
      );
      final done = await wakeSnoozed(FakeBackend(mail, work, 'pw'), [
        alarm('<a@x>', DateTime(2026)),
        alarm('<gone@x>', DateTime(2026)),
      ]);
      expect(done, {'<a@x>', '<gone@x>'});
      expect(mail.inFolder('Snoozed'), isEmpty);
      final back = mail.inFolder('INBOX').single;
      expect(back.id, m.id);
      expect(back.seen, isFalse);
    });

    test('the background check wakes what is due, then forgets it', () async {
      final store = InMemoryPreferencesStore();
      final secrets = InMemoryCredentialStore()..secrets['a1'] = 'pw';
      final mail = FakeMailServer();
      mail.add('Snoozed', from: 'noa@example.com', messageIdHeader: '<a@x>');
      mail.add('Snoozed', from: 'omer@example.com', messageIdHeader: '<b@x>');
      await NotifySettings(on: true).withAccounts(const [work]).save(store);
      final alarms = SnoozeAlarms(store);
      await alarms.add(alarm('<a@x>', DateTime(2020)));
      await alarms.add(alarm('<b@x>', DateTime(2999)));
      await runNewMailCheck(
        store: store,
        credentials: secrets,
        connect: (account, secret) => FakeBackend(mail, account, secret),
        host: FakeNotifyHost(),
      );
      expect(mail.inFolder('INBOX').single.messageIdHeader, '<a@x>');
      expect(mail.inFolder('Snoozed').single.messageIdHeader, '<b@x>');
      expect(
        [for (final a in await alarms.all()) a.messageIdHeader],
        ['<b@x>'],
      );
    });

    testWidgets('snoozed mail leaves, then comes back on top, unread', (
      tester,
    ) async {
      // The app reads the time of day, and "This evening" is only offered
      // before 17:00. Start at 09:00 whatever the real time is; pumps still
      // move this clock on.
      final fake = tester.binding.clock;
      final started = fake.now();
      final morning = DateTime(2026, 12, 6, 9);
      await withClock(
        Clock(() => morning.add(fake.now().difference(started))),
        () async {
          final mail = FakeMailServer()
            ..add(
              'INBOX',
              from: 'noa@example.com',
              subject: 'Trip plans',
              messageIdHeader: '<trip@x>',
              date: DateTime(2014, 12, 20),
              seen: true,
            )
            ..add(
              'INBOX',
              from: 'omer@example.com',
              subject: 'Newer one',
              messageIdHeader: '<new@x>',
              date: DateTime(2014, 12, 30),
            );
          await tester.pumpWidget(
            app(
              const HomePage(),
              accounts: const [work],
              secrets: const {'a1': 'pw'},
              mail: mail,
            ),
          );
          await tester.pumpAndSettle();
          await tester.longPress(find.text('Trip plans'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Snooze'));
          await tester.pumpAndSettle();
          expect(find.text('Snooze until'), findsOneWidget);
          await tester.tap(find.text('This evening'));
          await tester.pumpAndSettle();

          expect(find.textContaining('Snoozed until'), findsOneWidget);
          expect(find.text('Trip plans'), findsNothing);
          expect(mail.calls, contains('create Snoozed'));
          expect(mail.inFolder('Snoozed').single.subject, 'Trip plans');
          final kept = (await snoozeList.all()).single;
          expect(kept.subject, 'Trip plans');
          expect(kept.until.hour, 18);
          expect(
            (await SnoozeAlarms(notifyPrefs).all()).single.messageIdHeader,
            '<trip@x>',
          );

          // Evening comes, with the app open.
          await tester.pump(const Duration(hours: 18, seconds: 2));
          await tester.pumpAndSettle();
          expect(mail.inFolder('Snoozed'), isEmpty);
          expect(
            mail.inFolder('INBOX').map((m) => m.subject),
            contains('Trip plans'),
          );
          expect(
            mail
                .inFolder('INBOX')
                .firstWhere((m) => m.subject == 'Trip plans')
                .seen,
            isFalse,
          );
          expect(find.text('Back from snooze'), findsOneWidget);
          expect(
            tester.getTopLeft(find.text('Trip plans')).dy,
            lessThan(tester.getTopLeft(find.text('Newer one')).dy),
          );
          expect((await snoozeList.all()).single.back, isNotNull);
          expect(await SnoozeAlarms(notifyPrefs).all(), isEmpty);

          // Read, it goes back among the rest.
          final container = ProviderScope.containerOf(
            tester.element(find.byType(HomePage)),
          );
          final inbox = container.read(
            folderProvider(const FolderRef('a1', 'INBOX')).notifier,
          );
          final trip = container
              .read(folderProvider(const FolderRef('a1', 'INBOX')))
              .back
              .single;
          await inbox.setSeen([trip], true);
          await tester.pumpAndSettle();
          expect(find.text('Back from snooze'), findsNothing);
          expect(
            tester.getTopLeft(find.text('Trip plans')).dy,
            greaterThan(tester.getTopLeft(find.text('Newer one')).dy),
          );
        },
      );
    });

    testWidgets('unsnooze brings it back at once, and the alarm goes', (
      tester,
    ) async {
      final mail = FakeMailServer()
        ..add(
          'INBOX',
          from: 'noa@example.com',
          subject: 'Trip plans',
          messageIdHeader: '<trip@x>',
        );
      await tester.pumpWidget(
        app(
          const HomePage(),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
          mail: mail,
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      final inbox = container.read(
        folderProvider(const FolderRef('a1', 'INBOX')).notifier,
      );
      final m = mail.inFolder('INBOX').single;
      expect(await inbox.snooze([m], DateTime(2015, 2, 1)), isTrue);
      await tester.pumpAndSettle();
      expect(mail.inFolder('INBOX'), isEmpty);
      final snoozed = container.read(
        folderProvider(const FolderRef('a1', 'Snoozed')).notifier,
      );
      await snoozed.refresh();
      await snoozed.unsnooze([mail.inFolder('Snoozed').single]);
      await tester.pumpAndSettle();
      expect(mail.inFolder('INBOX').single.subject, 'Trip plans');
      expect(await snoozeList.all(), isEmpty);
      expect(await SnoozeAlarms(notifyPrefs).all(), isEmpty);
    });
  });

  group('rules', () {
    test('every filled condition must match', () {
      final r = MailRule.create(
        from: 'NEWSLETTER@',
        subject: 'weekly',
        markRead: true,
      );
      expect(
        r.matches(
          'a1',
          summary(
            from: 'newsletter@shop.example',
            subject: 'Your Weekly deals',
          ),
        ),
        isTrue,
      );
      expect(
        r.matches(
          'a1',
          summary(from: 'newsletter@shop.example', subject: 'Receipt'),
        ),
        isFalse,
      );
      expect(
        MailRule.create(to: 'team', star: true).matches(
          'a1',
          summary(to: const [MailAddress('team@work.example', '')]),
        ),
        isTrue,
      );
      // Names count too, in any script.
      expect(
        MailRule.create(
          from: 'נועה',
          star: true,
        ).matches('a1', summary(name: 'נועה כהן')),
        isTrue,
      );
    });

    test('no condition, no action, switched off or another account', () {
      expect(MailRule.create(markRead: true).matches('a1', summary()), isFalse);
      expect(MailRule.create(from: 'noa').matches('a1', summary()), isFalse);
      final r = MailRule.create(from: 'noa', accountId: 'a2', star: true);
      expect(r.matches('a1', summary()), isFalse);
      expect(r.matches('a2', summary()), isTrue);
      expect(r.copyWith(on: false).matches('a2', summary()), isFalse);
    });

    test('kept as JSON, with where it moves mail', () {
      final r = MailRule.create(
        name: 'Shop',
        accountId: 'a1',
        from: 'shop',
        moveTo: const FolderTarget('Receipts'),
      );
      final back = MailRule.fromJson(r.id, r.toJson())!;
      expect(back.name, 'Shop');
      expect(back.accountId, 'a1');
      expect(back.moveTo, const FolderTarget('Receipts'));
      expect(
        RuleTarget.parse(const RoleTarget(FolderRole.archive).encode()),
        const RoleTarget(FolderRole.archive),
      );
      expect(MailRule.fromJson('x', {'name': 'empty'}), isNull);
    });

    testWidgets('new inbox mail is sorted by the rules on the phone', (
      tester,
    ) async {
      final mail = FakeMailServer();
      await tester.pumpWidget(
        app(
          const HomePage(),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
          mail: mail,
        ),
      );
      await tester.pumpAndSettle();
      await ruleList.save(
        MailRule.create(
          from: 'shop.example',
          markRead: true,
          moveTo: const RoleTarget(FolderRole.archive),
        ),
      );
      await ruleList.save(
        MailRule.create(
          accountId: 'a1',
          subject: 'invoice',
          star: true,
          moveTo: const FolderTarget('Receipts'),
        ),
      );
      mail
        ..add('INBOX', from: 'deals@shop.example', subject: 'Sale')
        ..add('INBOX', from: 'billing@power.example', subject: 'Invoice 12')
        ..add('INBOX', from: 'noa@example.com', subject: 'Lunch?');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      await container
          .read(folderProvider(const FolderRef('a1', 'INBOX')).notifier)
          .refresh();
      await tester.pumpAndSettle();
      expect(find.text('Lunch?'), findsOneWidget);
      expect(find.text('Sale'), findsNothing);
      expect(find.text('Invoice 12'), findsNothing);
      final sale = mail.inFolder('Archive').single;
      expect((sale.subject, sale.seen), ('Sale', true));
      final invoice = mail.inFolder('Receipts').single;
      expect((invoice.subject, invoice.flagged), ('Invoice 12', true));
    });

    testWidgets('a rule is made in Settings and listed', (tester) async {
      await tester.pumpWidget(
        app(
          const Scaffold(body: RulesTile()),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rules'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No rules yet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('rule-add')));
      await tester.pumpAndSettle();

      // Nothing to match yet.
      final save = find.byKey(const Key('rule-save'));
      final editor = find
          .descendant(
            of: find.byType(RuleEditorPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(save, 200, scrollable: editor);
      await tester.tap(save);
      await tester.pump();
      expect(
        find.text('Fill in a sender, recipient or subject'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(tester.element(save)).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('rule-from')),
        -200,
        scrollable: editor,
      );
      await tester.enterText(find.byKey(const Key('rule-from')), 'news@');
      await tester.scrollUntilVisible(
        find.byKey(const Key('rule-move')),
        200,
        scrollable: editor,
      );
      await tester.tap(find.byKey(const Key('rule-move')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(save, 200, scrollable: editor);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final saved = (await ruleList.all()).single;
      expect(saved.from, 'news@');
      expect(saved.moveTo, const RoleTarget(FolderRole.archive));
      expect(find.text('From: news@'), findsOneWidget);
      expect(find.text('To Archive'), findsOneWidget);

      // Switched off from the list.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect((await ruleList.all()).single.on, isFalse);
    });
  });
}
