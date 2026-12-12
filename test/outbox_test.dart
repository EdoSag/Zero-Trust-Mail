import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/credential_store.dart';
import 'package:zerotrust_mail/app/mail_prefs.dart';
import 'package:zerotrust_mail/notify/new_mail_check.dart';
import 'package:zerotrust_mail/outbox/outbox.dart';
import 'package:zerotrust_mail/outbox/outbox_background.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/compose_page.dart';

import 'notify_test.dart' show FakeNotifyHost;
import 'support/app.dart';

final t0 = DateTime.utc(2026, 12, 6, 9);

OutboxEntry entry(
  String id, {
  DateTime? at,
  String subject = 'Hi',
  List<OutgoingAttachment> files = const [],
}) => OutboxEntry(
  id: id,
  account: work,
  message: OutgoingMessage(
    from: const MailAddress('dana@example.com', 'Dana Levi'),
    to: const [MailAddress('noa@example.com', 'Noa')],
    subject: subject,
    text: 'Body of $id',
    messageIdHeader: '<$id@example.com>',
    attachments: files,
  ),
  sendAt: at ?? t0,
  queuedAt: t0,
);

void main() {
  late MemoryOutboxStore store;
  late FakeMailServer mail;
  var now = t0;

  Future<OutboxRun> run({Set<String>? ids}) => runOutbox(
    store: store,
    backendFor: (e) async => FakeBackend(mail, e.account, 'pw'),
    clockNow: () => now,
    ids: ids,
  );

  setUp(() {
    store = MemoryOutboxStore();
    mail = FakeMailServer();
    now = t0;
  });

  test('sends what is due, oldest first, and leaves the rest', () async {
    await store.put(entry('b', at: t0.subtract(const Duration(minutes: 1))));
    await store.put(entry('a', at: t0.subtract(const Duration(minutes: 2))));
    await store.put(entry('later', at: t0.add(const Duration(hours: 1))));
    final done = await run();
    expect([for (final e in done.sent) e.id], ['a', 'b']);
    expect([for (final m in mail.sent) m.text], ['Body of a', 'Body of b']);
    expect(store.entries.keys, ['later']);
    expect(nextWake(store.entries.values), t0.add(const Duration(hours: 1)));
  });

  test('offline: tried again later and later, never given up', () async {
    await store.put(entry('a'));
    mail.failWith = MailFailure.offline;
    final waits = <Duration>[];
    for (var i = 0; i < 5; i++) {
      final failed = (await run()).failed.single;
      waits.add(failed.sendAt.difference(now));
      expect(failed.held, isFalse);
      now = failed.sendAt;
    }
    expect(waits, const [
      Duration(minutes: 1),
      Duration(minutes: 5),
      Duration(minutes: 15),
      Duration(hours: 1),
      Duration(hours: 1),
    ]);
    mail.failWith = null;
    expect((await run()).sent.single.id, 'a');
    expect(store.entries, isEmpty);
  });

  test('a refused password waits for the user', () async {
    await store.put(entry('a'));
    mail.failWith = MailFailure.signIn;
    final failed = (await run()).failed.single;
    expect(failed.held, isTrue);
    expect(nextWake([failed]), isNull);
    now = now.add(const Duration(days: 1));
    expect((await run()).failed, isEmpty, reason: 'not tried on its own');
    mail.failWith = null;
    expect((await run(ids: {'a'})).sent, hasLength(1));
  });

  test('a server that keeps refusing holds it after a few tries', () async {
    await store.put(entry('a'));
    mail.failWith = MailFailure.server;
    OutboxEntry? last;
    for (var i = 0; i < maxServerAttempts; i++) {
      last = (await run()).failed.single;
      now = last.sendAt;
    }
    expect(last!.held, isTrue);
    expect(last.attempts, maxServerAttempts);
  });

  test('one being sent elsewhere is left alone', () async {
    final since = t0.subtract(const Duration(minutes: 1));
    await store.put(entry('a').copyWith(sendingSince: () => since));
    expect(await store.claim('a', since), isTrue);
    expect((await run()).sent, isEmpty);
    expect(nextWake(store.entries.values), t0.add(const Duration(minutes: 9)));
    // The other side died: tried again after the time-out.
    now = t0.add(sendingTimeout);
    expect((await run(ids: {'a'})).sent, hasLength(1));
  });

  test(
    'another Zero-Trust account never sees or takes back the mail',
    () async {
      final dana = OwnedOutboxStore(store, 'user-dana');
      final omer = OwnedOutboxStore(store, 'user-omer');
      await dana.put(entry('a'));
      expect(store.entries['a']!.owner, 'user-dana');
      expect(await omer.all(), isEmpty);
      expect(await omer.get('a'), isNull);
      await omer.remove('a');
      expect((await dana.all()).single.id, 'a');
      expect(
        OutboxEntry.fromJson(
          jsonDecode(jsonEncode(store.entries['a']!.toJson())),
        )!.owner,
        'user-dana',
      );
    },
  );

  test('every field survives the trip through JSON', () {
    final e = entry(
      'a',
      files: [
        OutgoingAttachment(
          fileName: 'menu.pdf',
          mimeType: 'application/pdf',
          bytes: Uint8List.fromList([0, 1, 2, 255]),
        ),
      ],
    ).copyWith(attempts: 2, failure: () => MailFailure.offline);
    final back = OutboxEntry.fromJson(jsonDecode(jsonEncode(e.toJson())))!;
    expect(back.account.email, 'dana@example.com');
    expect(back.message.to, e.message.to);
    expect(back.message.messageIdHeader, '<a@example.com>');
    expect(back.message.attachments.single.bytes, [0, 1, 2, 255]);
    expect(back.sendAt, e.sendAt);
    expect(back.attempts, 2);
    expect(back.failure, MailFailure.offline);
  });

  group('on disk', () {
    late Directory dir;
    late InMemoryPreferencesStore keys;

    FileOutboxStore open() =>
        FileOutboxStore(directory: () async => dir, keys: keys);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('outbox');
      keys = InMemoryPreferencesStore();
    });
    tearDown(() => dir.delete(recursive: true));

    test('sealed: the text is not in the file, and it reads back', () async {
      await open().put(entry('a', subject: 'Secret plans'));
      final file = dir.listSync().single as File;
      expect(
        utf8.decode(file.readAsBytesSync(), allowMalformed: true),
        isNot(contains('Secret plans')),
      );
      final back = await open().all();
      expect(back.single.message.subject, 'Secret plans');
      expect((await open().get('a'))!.id, 'a');
      await open().remove('a');
      expect(await open().all(), isEmpty);
    });

    test('a file moved under another name is not read', () async {
      await open().put(entry('a'));
      File('${dir.path}/a.ztout').renameSync('${dir.path}/b.ztout');
      expect(await open().all(), isEmpty);
    });

    test('only one sender holds an entry at a time', () async {
      final a = open(), b = open();
      expect(await a.claim('x', t0), isTrue);
      expect(await b.claim('x', t0.add(const Duration(minutes: 1))), isFalse);
      // The claim is not an entry.
      expect(await b.all(), isEmpty);
      await a.unclaim('x');
      expect(await b.claim('x', t0), isTrue);
      // Left by a sender that stopped: taken over after the time-out.
      expect(await a.claim('x', t0.add(sendingTimeout)), isTrue);
    });

    test('two runs at once send it once', () async {
      final store = open();
      await store.put(entry('a'));
      final runs = await Future.wait([
        for (var i = 0; i < 2; i++)
          runOutbox(
            store: open(),
            backendFor: (e) async => FakeBackend(mail, e.account, 'pw'),
            clockNow: () => t0,
          ),
      ]);
      expect([for (final r in runs) ...r.sent], hasLength(1));
      expect(mail.calls.where((c) => c == 'send'), hasLength(1));
      expect(await store.all(), isEmpty);
    });

    test('without its key, nothing reads, and nothing breaks', () async {
      await open().put(entry('a'));
      keys = InMemoryPreferencesStore();
      expect(await open().all(), isEmpty);
    });
  });

  test('the background run tells why, never what, and asks again', () async {
    final host = FakeNotifyHost();
    final scheduler = FakeOutboxScheduler();
    final secrets = InMemoryCredentialStore()..secrets['a1'] = 'pw';
    final prefs = InMemoryPreferencesStore();
    await const NotifySettings(language: 'he').save(prefs);
    await store.put(entry('a', subject: 'Private'));
    mail.failWith = MailFailure.offline;
    await runOutboxInBackground(
      store: store,
      credentials: secrets,
      connect: (account, secret) => FakeBackend(mail, account, secret),
      host: host,
      scheduler: scheduler,
      notifyStore: prefs,
    );
    expect(host.posted.single.title, 'הודעה לא נשלחה');
    expect(host.posted.single.text, isNot(contains('Private')));
    expect(scheduler.wakes.single, store.entries['a']!.sendAt);

    mail.failWith = null;
    await store.put(store.entries['a']!.copyWith(sendAt: DateTime(2000)));
    await runOutboxInBackground(
      store: store,
      credentials: secrets,
      connect: (account, secret) => FakeBackend(mail, account, secret),
      host: host,
      scheduler: scheduler,
      notifyStore: prefs,
    );
    expect(mail.sent.single.subject, 'Private');
    expect(mail.secretsUsed, contains('pw'));
    expect(scheduler.wakes.last, isNull);
  });

  test('send-later times', () {
    // Friday 4 December 2026, 21:30.
    final friday = DateTime(2026, 12, 4, 21, 30);
    final c = sendLaterChoices(friday);
    expect(c.tomorrowMorning, DateTime(2026, 12, 5, 8));
    expect(c.tomorrowAfternoon, DateTime(2026, 12, 5, 13));
    expect(c.nextWeek, DateTime(2026, 12, 7, 8));
    expect(
      sendLaterChoices(friday, weekStart: DateTime.sunday).nextWeek,
      DateTime(2026, 12, 6, 8),
    );
    // On the day itself: a week later.
    expect(
      sendLaterChoices(DateTime(2026, 12, 7, 7)).nextWeek,
      DateTime(2026, 12, 14, 8),
    );
  });

  test('undo time: kept, and only a choice offered', () {
    expect(MailPrefs.fromJson({'undoSeconds': 20}).undoSeconds, 20);
    expect(MailPrefs.fromJson({'undoSeconds': 7}).undoSeconds, 5);
    expect(MailPrefs.fromJson({}).undoSeconds, 5);
  });
}
