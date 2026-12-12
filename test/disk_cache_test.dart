import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/store/disk_mail_cache.dart';

final key = Uint8List.fromList(List.generate(32, (i) => i));

MessageSummary msg(String id, int day, {String subject = 'Secret plans'}) =>
    MessageSummary(
      id: id,
      folderId: 'INBOX',
      from: const MailAddress('noa@example.com', 'Noa'),
      to: const [MailAddress('dana@example.com')],
      bcc: const [MailAddress('boss@example.com', 'Boss')],
      replyTo: const [MailAddress('reply@example.com')],
      subject: subject,
      date: DateTime.utc(2026, 11, day, 9),
      preview: 'Shall we?',
      messageIdHeader: '<$id@example.com>',
      references: const ['<a@example.com>'],
      seen: true,
      flagged: true,
      hasAttachments: true,
      size: 1234,
    );

void main() {
  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mail_cache');
    path = '${dir.path}/cache.db';
  });
  tearDown(() => dir.delete(recursive: true));

  test('keeps folders, lists and bodies across a restart', () async {
    var cache = await DiskMailCache.open(appKey: key, path: path);
    await cache.putFolders('a1', const [
      MailFolder(id: 'INBOX', name: 'Inbox', role: FolderRole.inbox, unread: 2),
      MailFolder(id: 'Work/Plans', name: 'Plans', parentId: 'Work'),
    ]);
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '7:42', upserted: [msg('1', 1), msg('2', 3)]),
    );
    await cache.putBody(
      'a1',
      'INBOX',
      '2',
      const MessageBody(
        text: 'Hello',
        html: '<p>Hello</p>',
        attachments: [
          AttachmentInfo(
            partId: '2',
            fileName: 'plan.pdf',
            mimeType: 'application/pdf',
            size: 10,
          ),
        ],
      ),
    );
    cache.close();

    cache = await DiskMailCache.open(appKey: key, path: path);
    final folders = await cache.folders('a1');
    expect(folders.map((f) => f.id), ['INBOX', 'Work/Plans']);
    expect(folders.first.role, FolderRole.inbox);
    expect(folders.first.unread, 2);
    expect(folders.last.parentId, 'Work');

    final list = await cache.messages('a1', 'INBOX');
    expect(list.map((m) => m.id), ['2', '1'], reason: 'newest first');
    final m = list.first;
    expect(m.subject, 'Secret plans');
    expect(m.from, const MailAddress('noa@example.com', 'Noa'));
    expect(m.bcc, const [MailAddress('boss@example.com', 'Boss')]);
    expect(m.replyTo.single.email, 'reply@example.com');
    expect(m.date.isAtSameMomentAs(DateTime.utc(2026, 11, 3, 9)), isTrue);
    expect(m.messageIdHeader, '<2@example.com>');
    expect(m.references, ['<a@example.com>']);
    expect(
      (m.seen, m.flagged, m.answered, m.hasAttachments, m.size),
      (true, true, false, true, 1234),
    );
    expect(await cache.folderState('a1', 'INBOX'), '7:42');
    expect(
      await cache.messages('a1', 'INBOX', limit: 1, offset: 1),
      hasLength(1),
    );

    final body = (await cache.body('a1', 'INBOX', '2'))!;
    expect(body.text, 'Hello');
    expect(body.html, '<p>Hello</p>');
    expect(body.attachments.single.fileName, 'plan.pdf');
    expect(await cache.body('a1', 'INBOX', '1'), isNull);
    cache.close();
  });

  test('the file is encrypted and needs the right key', () async {
    final cache = await DiskMailCache.open(appKey: key, path: path);
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '1', upserted: [msg('1', 1)]),
    );
    cache.close();
    final bytes = await File(path).readAsBytes();
    final asText = String.fromCharCodes(bytes);
    expect(asText, isNot(contains('Secret plans')));
    expect(asText, isNot(contains('noa@example.com')));
    expect(asText, isNot(contains('SQLite format 3')));

    final other = Uint8List.fromList(List.filled(32, 7));
    await expectLater(
      DiskMailCache.open(appKey: other, path: path),
      throwsA(isA<MailCacheUnreadable>()),
    );
    await DiskMailCache.deleteFiles(path);
    final fresh = await DiskMailCache.open(appKey: other, path: path);
    expect(await fresh.messages('a1', 'INBOX'), isEmpty);
    fresh.close();
  });

  test('finds messages by Message-ID, only in that folder', () async {
    final cache = await DiskMailCache.open(appKey: key, path: path);
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '1', upserted: [msg('1', 1), msg('2', 2)]),
    );
    await cache.applyChanges(
      'a1',
      'Archive',
      FolderChanges(state: '1', upserted: [msg('3', 3)]),
    );
    final found = await cache.withMessageIds('a1', 'INBOX', {
      '<2@example.com>',
      '<3@example.com>',
      '<"quoted"@example.com>',
    });
    expect(found.map((m) => m.id), ['2']);
    cache.close();
  });

  test('changes remove, update and resync', () async {
    final cache = await DiskMailCache.open(appKey: key, path: path);
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '1', upserted: [msg('1', 1), msg('2', 2)]),
    );
    await cache.putBody('a1', 'INBOX', '1', const MessageBody(text: 'x'));
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(
        state: '2',
        upserted: [msg('2', 2, subject: 'Renamed')],
        removedIds: const ['1'],
      ),
    );
    expect((await cache.messages('a1', 'INBOX')).single.subject, 'Renamed');
    expect(await cache.body('a1', 'INBOX', '1'), isNull);

    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '9', resync: true, upserted: [msg('5', 5)]),
    );
    expect((await cache.messages('a1', 'INBOX')).map((m) => m.id), ['5']);
    expect(await cache.folderState('a1', 'INBOX'), '9');
    cache.close();
  });

  test('keeps only the most recent bodies, and forgets an account', () async {
    final cache = await DiskMailCache.open(
      appKey: key,
      path: path,
      maxBodies: 3,
    );
    for (var i = 1; i <= 5; i++) {
      await cache.putBody('a1', 'INBOX', '$i', MessageBody(text: '$i'));
    }
    await cache.putBody('a2', 'INBOX', '1', const MessageBody(text: 'other'));
    for (var i = 1; i <= 2; i++) {
      expect(await cache.body('a1', 'INBOX', '$i'), isNull);
    }
    for (var i = 3; i <= 5; i++) {
      expect((await cache.body('a1', 'INBOX', '$i'))!.text, '$i');
    }

    await cache.putFolders('a1', const [
      MailFolder(id: 'INBOX', name: 'Inbox'),
    ]);
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(state: '1', upserted: [msg('1', 1)]),
    );
    await cache.clearAccount('a1');
    expect(await cache.folders('a1'), isEmpty);
    expect(await cache.messages('a1', 'INBOX'), isEmpty);
    expect(await cache.folderState('a1', 'INBOX'), isNull);
    expect(await cache.body('a1', 'INBOX', '5'), isNull);
    expect((await cache.body('a2', 'INBOX', '1'))!.text, 'other');
    cache.close();
  });

  test('a very large body is not kept', () async {
    final cache = await DiskMailCache.open(appKey: key, path: path);
    await cache.putBody(
      'a1',
      'INBOX',
      '1',
      MessageBody(text: 'x' * (DiskMailCache.maxBodyChars + 1)),
    );
    expect(await cache.body('a1', 'INBOX', '1'), isNull);
    cache.close();
  });

  test('a cache that fails to open falls back to memory', () async {
    final cache = OpeningMailCache(Future.error(StateError('no')));
    await cache.putFolders('a1', const [
      MailFolder(id: 'INBOX', name: 'Inbox'),
    ]);
    expect((await cache.folders('a1')).single.id, 'INBOX');
  });
}
