import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/credential_store.dart';
import 'package:zerotrust_mail/notify/new_mail_check.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/notify/notify_host.dart';
import 'package:zerotrust_mail/notify/notify_providers.dart';
import 'package:zerotrust_mail/ui/settings_page.dart';

import 'support/app.dart';

class FakeNotifyHost implements NotifyHost {
  bool allowed = true;
  bool userAgrees = true;
  var scheduled = false;
  final posted = <({int slot, String channel, String title, String text})>[];

  @override
  Future<void> schedule() async => scheduled = true;

  @override
  Future<void> cancel() async => scheduled = false;

  @override
  Future<bool> notificationsAllowed() async => allowed;

  @override
  Future<bool> askNotifications() async => allowed = allowed || userAgrees;

  @override
  Future<bool> notify({
    required int slot,
    required String channel,
    required String title,
    required String text,
  }) async {
    if (!allowed) return false;
    posted.add((slot: slot, channel: channel, title: title, text: text));
    return true;
  }

  @override
  Future<void> finish() async {}
}

void main() {
  group('the check', () {
    late InMemoryPreferencesStore store;
    late InMemoryCredentialStore secrets;
    late FakeMailServer mail;
    late FakeNotifyHost host;
    var clock = DateTime(2026, 12, 2, 9);

    DateTime later() => clock = clock.add(const Duration(minutes: 5));

    Future<int> check() => runNewMailCheck(
      store: store,
      credentials: secrets,
      connect: (account, secret) => FakeBackend(mail, account, secret),
      host: host,
    );

    Future<void> switchOn({bool details = false, String language = 'en'}) =>
        NotifySettings(
          on: true,
          details: details,
          language: language,
        ).withAccounts(const [work]).save(store);

    setUp(() {
      store = InMemoryPreferencesStore();
      secrets = InMemoryCredentialStore()..secrets['a1'] = 'pw';
      mail = FakeMailServer()
        ..add('INBOX', from: 'old@example.com', date: later(), seen: true);
      host = FakeNotifyHost();
    });

    test('does nothing while off', () async {
      expect(await check(), 0);
      expect(mail.secretsUsed, isEmpty);
    });

    test('the first look only notes where things stand', () async {
      await switchOn();
      mail.add('INBOX', from: 'noa@example.com', date: later());
      expect(await check(), 0);
      expect(host.posted, isEmpty);
      final saved = (await NotifySettings.load(store)).accounts.single;
      expect(saved.known, hasLength(2));
      expect(saved.checked, isTrue);
      expect(saved.top, isNotNull);
    });

    test('new unread mail: says only how many, by default', () async {
      await switchOn();
      await check();
      mail
        ..add(
          'INBOX',
          from: 'noa@example.com',
          fromName: 'Noa',
          subject: 'Lunch?',
          date: later(),
        )
        ..add(
          'INBOX',
          from: 'avi@example.com',
          subject: 'Read',
          date: later(),
          seen: true,
        )
        ..add('Receipts', from: 'shop@example.com', date: later());
      expect(await check(), 1);
      final n = host.posted.single;
      expect(n.title, 'New mail');
      expect(n.text, '1 new message · dana@example.com');
      expect(n.text, isNot(contains('Noa')));
      expect(n.channel, 'New mail');

      // Told once only.
      expect(await check(), 0);
      expect(host.posted, hasLength(1));
    });

    test('with details: sender and subject', () async {
      await switchOn(details: true);
      await check();
      mail.add(
        'INBOX',
        from: 'noa@example.com',
        fromName: 'Noa',
        subject: 'Lunch?',
        date: later(),
      );
      await check();
      expect(host.posted.last.title, 'Noa');
      expect(host.posted.last.text, 'Lunch?');

      mail
        ..add('INBOX', from: 'avi@example.com', fromName: 'Avi', date: later())
        ..add('INBOX', from: 'bank@example.com', date: later());
      expect(await check(), 2);
      expect(host.posted.last.title, '2 new messages');
      expect(host.posted.last.text, 'bank@example.com, Avi');
    });

    test('arrival counts, not the date the sender wrote', () async {
      await switchOn();
      await check();
      // Delayed, or the sender's clock is wrong: still new.
      mail.add('INBOX', from: 'noa@example.com', date: DateTime(2020));
      expect(await check(), 1);
      // Dated in the future: later mail is still told.
      mail.add('INBOX', from: 'avi@example.com', date: DateTime(2030));
      expect(await check(), 1);
      mail.add('INBOX', from: 'bank@example.com', date: later());
      expect(await check(), 1);
    });

    test(
      'a change of the Settings screen keeps the check\'s markers',
      () async {
        await switchOn();
        await check();
        final container = ProviderContainer(
          overrides: [
            notifyStoreProvider.overrideWithValue(store),
            notifyHostProvider.overrideWithValue(host),
          ],
        );
        addTearDown(container.dispose);
        // The screen reads the settings, then the check moves on.
        await container.read(newMailNotifyProvider.future);
        mail.add('INBOX', from: 'noa@example.com', date: later());
        await check();
        final moved = (await NotifySettings.load(store)).accounts.single.top;
        await container.read(newMailNotifyProvider.notifier).setDetails(true);
        await container.read(newMailNotifyProvider.notifier).accountsChanged(
          const [work],
          'en',
        );
        final after = (await NotifySettings.load(store)).accounts.single;
        expect(after.top, moved);
        expect((await NotifySettings.load(store)).details, isTrue);
      },
    );

    test('offline: nothing lost, told at the next check', () async {
      await switchOn();
      await check();
      mail.add('INBOX', from: 'noa@example.com', date: later());
      mail.failWith = MailFailure.offline;
      expect(await check(), 0);
      mail.failWith = null;
      expect(await check(), 1);
    });

    test('an account without its password here is skipped', () async {
      secrets.secrets.clear();
      await switchOn();
      expect(await check(), 0);
      expect(mail.secretsUsed, isEmpty);
    });

    test('in Hebrew', () async {
      await switchOn(language: 'he');
      await check();
      mail.add('INBOX', from: 'noa@example.com', date: later());
      mail.add('INBOX', from: 'avi@example.com', date: later());
      await check();
      expect(host.posted.single.title, 'דואר חדש');
      expect(host.posted.single.text, startsWith('2 הודעות חדשות'));
    });

    test('notifications blocked: nothing posted, nothing told twice', () async {
      await switchOn();
      await check();
      host.allowed = false;
      mail.add('INBOX', from: 'noa@example.com', date: later());
      expect(await check(), 0);
      host.allowed = true;
      expect(await check(), 0);
    });

    test('keeps what was seen when accounts are saved again', () async {
      await switchOn();
      await check();
      final before = (await NotifySettings.load(store)).accounts.single;
      final again = (await NotifySettings.load(
        store,
      )).withAccounts(const [work]);
      expect(again.accounts.single.known, before.known);
      expect(again.accounts.single.top, before.top);
      expect(again.accounts.single.checked, isTrue);
      expect(
        (await NotifySettings.load(store)).withAccounts(const []).accounts,
        isEmpty,
      );
    });
  });

  group('the Settings switches', () {
    late InMemoryPreferencesStore store;
    late FakeNotifyHost host;

    Future<void> open(WidgetTester tester) async {
      store = InMemoryPreferencesStore();
      host = FakeNotifyHost();
      await tester.pumpWidget(
        app(
          const Scaffold(body: NewMailSwitches()),
          accounts: const [work],
          secrets: const {'a1': 'pw'},
          notifyHost: host,
          notifyStore: store,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('switching on asks, schedules and keeps the accounts', (
      tester,
    ) async {
      await open(tester);
      host.allowed = false;
      await tester.tap(find.text('New mail notifications'));
      await tester.pumpAndSettle();
      expect(host.scheduled, isTrue);
      final saved = await NotifySettings.load(store);
      expect(saved.on, isTrue);
      expect(saved.accounts.single.account.email, 'dana@example.com');

      await tester.tap(find.text('Show sender and subject'));
      await tester.pumpAndSettle();
      expect((await NotifySettings.load(store)).details, isTrue);

      await tester.tap(find.text('New mail notifications'));
      await tester.pumpAndSettle();
      expect(host.scheduled, isFalse);
      final off = await NotifySettings.load(store);
      expect(off.on, isFalse);
      expect(off.accounts, isEmpty, reason: 'server settings removed');
    });

    testWidgets('refused by the user: stays off and says how', (tester) async {
      await open(tester);
      host
        ..allowed = false
        ..userAgrees = false;
      await tester.tap(find.text('New mail notifications'));
      await tester.pumpAndSettle();
      expect(host.scheduled, isFalse);
      expect((await NotifySettings.load(store)).on, isFalse);
      expect(find.textContaining('Notifications are off'), findsOneWidget);
    });
  });
}
