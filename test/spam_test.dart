import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/protect/sender_check.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/spam/spam_filter.dart';
import 'package:zerotrust_mail/spam/spam_providers.dart';
import 'package:zerotrust_mail/sync/mail_service.dart';
import 'package:zerotrust_mail/ui/home_page.dart';
import 'package:zerotrust_mail/ui/settings_page.dart';

import 'support/app.dart';

MessageSummary from(
  String email, {
  String name = '',
  String subject = 'Hello',
  String preview = '',
  List<MailAddress> replyTo = const [],
}) => MessageSummary(
  id: '1',
  folderId: 'INBOX',
  from: MailAddress(email, name),
  subject: subject,
  preview: preview,
  replyTo: replyTo,
  date: DateTime(2026, 12, 1),
);

FakeMailServer withJunk() {
  final mail = FakeMailServer();
  mail.folders.add(
    const MailFolder(id: 'Junk', name: 'Junk', role: FolderRole.junk),
  );
  mail.add(
    'INBOX',
    from: 'prize@lucky.example',
    subject: 'You won a free cruise',
    date: DateTime(2026, 12, 1, 9),
  );
  mail.add(
    'INBOX',
    from: 'noa@example.com',
    fromName: 'Noa',
    subject: 'Lunch?',
    date: DateTime(2026, 12, 1, 8),
    seen: true,
  );
  return mail;
}

void main() {
  group('sender checks', () {
    test('the receiving server\'s results are read', () {
      final a = MailAuth.parse(
        'mx1.ztmail.me; dkim=pass header.d=bank.example; '
        'spf=softfail smtp.mailfrom=bank.example; dmarc=pass',
      )!;
      expect((a.dmarc, a.dkim, a.spf), ('pass', 'pass', 'softfail'));
      expect(a.verified, isTrue);
      expect(MailAuth.parse('mx; dmarc=fail (p=reject)')!.failed, isTrue);
      expect(MailAuth.parse('mx; spf=fail; dkim=none')!.failed, isTrue);
      expect(MailAuth.parse('mx; spf=fail; dkim=pass')!.failed, isFalse);
      expect(MailAuth.parse(null), isNull);
    });

    test('look-alike domains, not real ones', () {
      expect(imitatedDomain('paypa1.com'), 'paypal.com');
      expect(imitatedDomain('rnicrosoft.com'), 'microsoft.com');
      expect(imitatedDomain('paypal.com.secure-login.example'), 'paypal.com');
      expect(imitatedDomain('paypal-security.example'), 'paypal.com');
      expect(imitatedDomain('xn--pypal-4ve.com'), isNotNull);
      expect(imitatedDomain('аpple.com'), isNotNull, reason: 'Cyrillic а');
      for (final ok in [
        'paypal.com',
        'mail.paypal.com',
        'mail.com',
        'example.com',
        'gov.il',
        'apple-pie.example',
      ]) {
        expect(
          imitatedDomain(ok),
          ok == 'apple-pie.example' ? isNotNull : isNull,
          reason: ok,
        );
      }
    });

    test('names that carry another address, replies that go elsewhere', () {
      expect(
        senderWarnings(
          from('x@cheap.example', name: 'service@paypal.com'),
          null,
        ),
        [SenderWarning.nameHasOtherAddress],
      );
      expect(
        senderWarnings(
          from(
            'news@shop.example',
            replyTo: const [MailAddress('a@collect.example')],
          ),
          null,
        ),
        [SenderWarning.replyToElsewhere],
      );
      expect(
        senderWarnings(
          from(
            'news@shop.example',
            replyTo: const [MailAddress('help@mail.shop.example')],
          ),
          const MailAuth(dmarc: 'pass'),
        ),
        isEmpty,
      );
    });
  });

  group('the junk filter', () {
    test('blocks addresses and whole domains', () {
      final model = SpamModel(blocked: {'a@x.example', '@spam.example'});
      expect(model.isBlocked('A@X.example'), isTrue);
      expect(model.isBlocked('b@spam.example'), isTrue);
      expect(model.isBlocked('b@x.example'), isFalse);
    });

    test('learns, and only moves mail on its own once well taught', () {
      final model = SpamModel();
      final junk = from(
        'deals@promo.example',
        subject: 'Cheap watches 90% off',
        preview: 'Buy now limited offer',
      );
      final wanted = from(
        'noa@example.com',
        subject: 'Lunch on Friday',
        preview: 'Shall we meet at 1',
      );
      for (var i = 0; i < 5; i++) {
        model
          ..learn(junk, spam: true)
          ..learn(wanted, spam: false);
      }
      expect(model.score(junk), greaterThan(0.9));
      expect(model.score(wanted), lessThan(0.1));
      expect(model.shouldMove(junk), isFalse, reason: 'not enough yet');
      for (var i = 0; i < 5; i++) {
        model
          ..learn(junk, spam: true)
          ..learn(wanted, spam: false);
      }
      expect(model.shouldMove(junk), isTrue);
      expect(model.shouldMove(wanted), isFalse);
      final back = SpamModel.fromJson(model.toJson());
      expect(back.score(junk), model.score(junk));
      expect(back.trained, isTrue);
    });

    test('keeps a bounded number of words', () {
      final model = SpamModel();
      for (var i = 0; i < SpamModel.maxWords + 50; i++) {
        model.learn(from('a$i@x.example', subject: 'w$i'), spam: i.isEven);
      }
      expect(model.counts.length, lessThanOrEqualTo(SpamModel.maxWords));
    });
  });

  testWidgets('report spam with block: later mail from them skips the inbox', (
    tester,
  ) async {
    final mail = withJunk();
    await tester.pumpWidget(
      app(
        const HomePage(),
        accounts: const [work],
        secrets: const {'a1': 'pw'},
        mail: mail,
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('You won a free cruise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report spam'));
    await tester.pumpAndSettle();
    expect(find.text('Report as spam?'), findsOneWidget);
    await tester.tap(find.text('Also block prize@lucky.example'));
    await tester.tap(find.widgetWithText(TextButton, 'Report spam'));
    await tester.pumpAndSettle();
    expect(find.text('Moved to Spam'), findsOneWidget);
    expect(mail.inFolder('Junk').single.subject, 'You won a free cruise');

    // New mail from the blocked sender arrives.
    mail.add(
      'INBOX',
      from: 'prize@lucky.example',
      subject: 'Last chance',
      date: DateTime(2026, 12, 2, 9),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    await container
        .read(folderProvider(const FolderRef('a1', 'INBOX')).notifier)
        .refresh();
    await tester.pumpAndSettle();
    expect(find.text('Last chance'), findsNothing);
    expect(
      mail.inFolder('Junk').map((m) => m.subject),
      contains('Last chance'),
    );
    expect(find.text('Lunch?'), findsOneWidget);

    // Not spam from Junk brings it back and unblocks.
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Last chance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not spam'));
    await tester.pumpAndSettle();
    expect(
      mail.inFolder('INBOX').map((m) => m.subject),
      contains('Last chance'),
    );
    expect(
      container.read(spamProvider).value!.isBlocked('prize@lucky.example'),
      isFalse,
    );
  });

  testWidgets('blocked senders can be unblocked in Settings', (tester) async {
    await tester.pumpWidget(
      app(
        const Scaffold(body: BlockedSendersTile()),
        accounts: const [work],
        secrets: const {'a1': 'pw'},
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BlockedSendersTile)),
    );
    await container.read(spamProvider.notifier).block('@spam.example');
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('Blocked senders'));
    await tester.pumpAndSettle();
    expect(find.text('@spam.example'), findsOneWidget);
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(find.text('No one is blocked.'), findsOneWidget);
  });

  testWidgets('a look-alike sender is flagged; a confirmed one says so', (
    tester,
  ) async {
    final mail = FakeMailServer()
      ..add(
        'INBOX',
        from: 'service@paypa1.com',
        fromName: 'PayPal',
        subject: 'Your account is locked',
        text: 'Sign in here',
        date: DateTime(2026, 12, 1, 9),
        auth: const MailAuth(dmarc: 'pass'),
      )
      ..add(
        'INBOX',
        from: 'alerts@bank.example',
        subject: 'Statement',
        text: 'Ready',
        date: DateTime(2026, 12, 1, 8),
        auth: const MailAuth(dmarc: 'pass', dkim: 'pass', spf: 'pass'),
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
    await tester.tap(find.text('Your account is locked'));
    await tester.pumpAndSettle();
    expect(find.text('Be careful with this message'), findsOneWidget);
    expect(
      find.text('paypa1.com looks like paypal.com but is not.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Statement'));
    await tester.pumpAndSettle();
    expect(find.text('Be careful with this message'), findsNothing);
    expect(find.text('Sender confirmed by bank.example'), findsOneWidget);
  });

  testWidgets('a reply from a look-alike sender warns in the conversation', (
    tester,
  ) async {
    final mail = FakeMailServer()
      ..add(
        'INBOX',
        from: 'service@paypa1.com',
        fromName: 'PayPal',
        subject: 'Re: Your account',
        references: const ['<old@paypal.com>'],
        text: 'Sign in here',
        date: DateTime(2026, 12, 1, 9),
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
    await tester.tap(find.text('Re: Your account'));
    await tester.pumpAndSettle();
    expect(find.text('Be careful with this message'), findsOneWidget);
  });
}
