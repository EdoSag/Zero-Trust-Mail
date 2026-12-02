import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/accounts/accounts_store.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/store/mail_cache.dart';
import 'package:zerotrust_mail/sync/mail_service.dart';

void main() {
  test('offline, every message kept on the phone pages in', () async {
    final cache = MemoryMailCache();
    await cache.applyChanges(
      'a1',
      'INBOX',
      FolderChanges(
        state: 'x',
        upserted: [
          for (var i = 1; i <= 120; i++)
            MessageSummary(
              id: '$i',
              folderId: 'INBOX',
              from: const MailAddress('noa@example.com'),
              subject: 'Message $i',
              date: DateTime(2026, 1, 1).add(Duration(hours: i)),
            ),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [
        mailCacheProvider.overrideWithValue(cache),
        // No account: the server can't be reached.
        accountsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
    );
    addTearDown(container.dispose);
    const ref = FolderRef('a1', 'INBOX');
    final sub = container.listen(folderProvider(ref), (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    var view = container.read(folderProvider(ref));
    expect(view.messages, hasLength(50));
    expect(view.messages.first.subject, 'Message 120');
    expect(view.mayHaveOlder, isTrue);

    final notifier = container.read(folderProvider(ref).notifier);
    await notifier.loadOlder();
    await notifier.loadOlder();
    view = container.read(folderProvider(ref));
    expect(view.messages, hasLength(120));
    expect(view.messages.last.subject, 'Message 1');
  });
}
