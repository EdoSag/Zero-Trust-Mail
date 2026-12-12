import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'spam_filter.dart';

const _key = 'mail_spam';

final spamProvider = AsyncNotifierProvider<Spam, SpamModel>(Spam.new);

/// Blocked senders and what Report spam / Not spam taught, on this phone.
class Spam extends AsyncNotifier<SpamModel> {
  PreferencesStore get _store => ref.read(ztPreferencesStoreProvider);

  @override
  Future<SpamModel> build() async {
    try {
      final raw = await _store.read(_key);
      return raw == null ? SpamModel() : SpamModel.fromJson(jsonDecode(raw));
    } on Object {
      return SpamModel();
    }
  }

  Future<void> _save(SpamModel model) async {
    state = AsyncData(model);
    await _store.write(_key, jsonEncode(model.toJson()));
  }

  Future<void> _edit(void Function(SpamModel model) change) async {
    final model = (state.value ?? await future).copy();
    change(model);
    await _save(model);
  }

  /// The Junk folder of [accountId], when the server has one.
  String? junkOf(String accountId) => folderWithRole(
    ref.read(foldersProvider(accountId)).value ?? const [],
    FolderRole.junk,
  )?.id;

  /// Moves [messages] to Junk (when there is one) and learns from them;
  /// with [block], their senders' mail goes there from now on.
  Future<void> reportSpam(
    FolderRef folder,
    List<MessageSummary> messages, {
    bool block = false,
  }) async {
    await _edit((model) {
      for (final m in messages) {
        model.learn(m, spam: true);
        if (block) model.blocked.add(m.from.email.trim().toLowerCase());
      }
    });
    final junk = junkOf(folder.accountId);
    if (junk == null || junk == folder.folderId) return;
    final notifier = ref.read(folderProvider(folder).notifier);
    for (final m in messages) {
      await notifier.moveOrDelete(m, junk);
    }
  }

  /// Moves [messages] back to the inbox, learns they are wanted, and
  /// unblocks their senders.
  Future<void> notSpam(FolderRef folder, List<MessageSummary> messages) async {
    await _edit((model) {
      for (final m in messages) {
        model.learn(m, spam: false);
        model.blocked.remove(m.from.email.trim().toLowerCase());
      }
    });
    final inbox = folderWithRole(
      ref.read(foldersProvider(folder.accountId)).value ?? const [],
      FolderRole.inbox,
    )?.id;
    if (inbox == null || inbox == folder.folderId) return;
    final notifier = ref.read(folderProvider(folder).notifier);
    for (final m in messages) {
      await notifier.moveOrDelete(m, inbox);
    }
  }

  /// A message the user answered or starred: clearly wanted.
  Future<void> learnWanted(MessageSummary m) =>
      _edit((model) => model.learn(m, spam: false));

  Future<void> block(String entry) =>
      _edit((model) => model.blocked.add(entry.trim().toLowerCase()));

  Future<void> unblock(String entry) =>
      _edit((model) => model.blocked.remove(entry));
}
