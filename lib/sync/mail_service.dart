import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/accounts_store.dart';
import '../accounts/credential_store.dart';
import '../accounts/mail_account.dart';
import '../protocol/imap_backend.dart';
import '../protocol/mail_backend.dart';
import '../spam/spam_providers.dart';
import '../crypto/pgp_keys.dart';
import '../notify/notify_providers.dart';
import '../rules/rules.dart';
import '../snooze/snooze.dart';
import '../store/disk_mail_cache.dart';
import '../store/item_list.dart';
import '../store/mail_cache.dart';
import '../widget/home_widget.dart';

typedef MailBackendFactory =
    MailBackend Function(MailAccount account, String secret);

/// Makes the connection for an account. Tests put a fake server here.
final mailBackendFactoryProvider = Provider<MailBackendFactory>(
  (ref) =>
      (account, secret) => ImapBackend(account: account, secret: secret),
);

/// The phone's copy of mail: an encrypted file while the vault is open, so
/// mail shows at once and offline after a restart. In memory while locked
/// or signed out, and when the file can't be opened.
final mailCacheProvider = Provider<MailCache>((ref) {
  final key = ref.watch(
    vaultControllerProvider.select((s) => s is VaultUnlocked ? s.appKey : null),
  );
  if (key == null) return MemoryMailCache();
  String? userId;
  try {
    userId = ref.read(accountServiceProvider).currentUserId;
  } catch (_) {
    // No account backend (tests): memory only.
  }
  if (userId == null) return MemoryMailCache();
  // Copied before any await: locking zeroes the vault's key.
  final cache = OpeningMailCache(
    openDiskMailCache(Uint8List.fromList(key), userId),
  );
  ref.onDispose(cache.close);
  return cache;
});

/// One open connection per account, reused by every screen.
final mailBackendsProvider = Provider<MailBackends>((ref) {
  final backends = MailBackends(ref);
  ref.onDispose(backends.closeAll);
  return backends;
});

class MailBackends {
  MailBackends(this._ref);
  final Ref _ref;
  final _open = <String, ({String fingerprint, MailBackend backend})>{};

  /// The account with [accountId], as last synced.
  Future<MailAccount> account(String accountId) async {
    final accounts = await _ref.read(accountsProvider.future);
    for (final a in accounts) {
      if (a.id == accountId) return a;
    }
    throw const MailException(MailFailure.server, 'Account not found');
  }

  /// The connection for [accountId]. A changed account or password gets a
  /// new one.
  Future<MailBackend> of(String accountId) async {
    final account = await this.account(accountId);
    final secret = await _ref.read(credentialStoreProvider).read(accountId);
    if (secret == null || secret.isEmpty) {
      throw const MailException(MailFailure.signIn, 'No password');
    }
    // The secret is part of the fingerprint only as a hash,
    // which never leave this object.
    final fingerprint = '${account.toJson()}#${secret.hashCode}';
    final open = _open[accountId];
    if (open != null && open.fingerprint == fingerprint) return open.backend;
    if (open != null) unawaited(open.backend.close().catchError((_) {}));
    final backend = _ref.read(mailBackendFactoryProvider)(account, secret);
    _open[accountId] = (fingerprint: fingerprint, backend: backend);
    return backend;
  }

  /// A connection of its own for [accountId], for long work (an import)
  /// that must not hold up the screens. The caller closes it.
  Future<MailBackend> separate(String accountId) async {
    final account = await this.account(accountId);
    final secret = await _ref.read(credentialStoreProvider).read(accountId);
    if (secret == null || secret.isEmpty) {
      throw const MailException(MailFailure.signIn, 'No password');
    }
    return _ref.read(mailBackendFactoryProvider)(account, secret);
  }

  Future<void> closeAll() async {
    final all = _open.values.toList();
    _open.clear();
    for (final o in all) {
      try {
        await o.backend.close();
      } catch (_) {}
    }
  }
}

MailFailure _failureOf(Object e) =>
    e is MailException ? e.failure : MailFailure.server;

/// Folders of one account: from the phone's copy first, then the server.
final foldersProvider =
    AsyncNotifierProvider.family<FoldersNotifier, List<MailFolder>, String>(
      FoldersNotifier.new,
    );

class FoldersNotifier extends AsyncNotifier<List<MailFolder>> {
  FoldersNotifier(this.accountId);
  final String accountId;

  MailCache get _cache => ref.read(mailCacheProvider);

  @override
  Future<List<MailFolder>> build() async {
    final cached = await _cache.folders(accountId);
    if (cached.isNotEmpty) {
      unawaited(Future.microtask(refresh));
      return _ordered(cached);
    }
    return _fetch();
  }

  Future<List<MailFolder>> _fetch() async {
    final backend = await ref.read(mailBackendsProvider).of(accountId);
    final folders = await backend.folders();
    await _cache.putFolders(accountId, folders);
    return _ordered(folders);
  }

  /// Asks the server again; keeps the list shown if that fails.
  Future<void> refresh() async {
    try {
      final folders = await _fetch();
      if (ref.mounted) state = AsyncData(folders);
    } catch (_) {
      // The folder list on screen stays; the message list shows the error.
    }
  }

  static const _roleOrder = [
    FolderRole.inbox,
    FolderRole.drafts,
    FolderRole.sent,
    FolderRole.archive,
    FolderRole.all,
    FolderRole.junk,
    FolderRole.trash,
    FolderRole.other,
  ];

  static List<MailFolder> _ordered(List<MailFolder> folders) {
    final seen = <FolderRole>{};
    final ordered = [...folders]
      ..sort((a, b) {
        final byRole = _roleOrder
            .indexOf(a.role)
            .compareTo(_roleOrder.indexOf(b.role));
        return byRole != 0
            ? byRole
            : a.id.toLowerCase().compareTo(b.id.toLowerCase());
      });
    // A second folder claiming a role (two "Sent" folders) is shown as an
    // ordinary folder, so the menu has one of each.
    return [
      for (final f in ordered)
        if (f.role == FolderRole.other || seen.add(f.role))
          f
        else
          MailFolder(
            id: f.id,
            name: f.name,
            parentId: f.parentId,
            unread: f.unread,
            total: f.total,
          ),
    ];
  }
}

@immutable
class FolderRef {
  const FolderRef(this.accountId, this.folderId);
  final String accountId;
  final String folderId;

  @override
  bool operator ==(Object other) =>
      other is FolderRef &&
      other.accountId == accountId &&
      other.folderId == folderId;

  @override
  int get hashCode => Object.hash(accountId, folderId);
}

/// What the message list shows.
@immutable
class FolderView {
  const FolderView({
    this.messages = const [],
    this.loading = false,
    this.loadingOlder = false,
    this.failure,
    this.loaded = false,
    this.noOlder = false,
    this.restored = 0,
    this.mayHaveOlder = false,
    this.back = const [],
  });

  final List<MessageSummary> messages;

  /// Inbox only: unread mail back from snooze, shown first.
  final List<MessageSummary> back;

  /// Asking the server for news.
  final bool loading;
  final bool loadingOlder;

  /// Why the last server call failed; the list shows the phone's copy.
  final MailFailure? failure;

  /// The server answered at least once since the app started.
  final bool loaded;

  /// Nothing older left on the server.
  final bool noOlder;

  /// The server sent a full page, so older messages may exist. Unlike the
  /// number of rows, archiving a row doesn't change it.
  final bool mayHaveOlder;

  /// How many times a swiped-away row came back because the server refused
  /// the move. Part of the swipe's key, so the row can be swiped again.
  final int restored;

  FolderView copyWith({
    List<MessageSummary>? messages,
    bool? loading,
    bool? loadingOlder,
    MailFailure? failure,
    bool clearFailure = false,
    bool? loaded,
    bool? noOlder,
    int? restored,
    bool? mayHaveOlder,
    List<MessageSummary>? back,
  }) => FolderView(
    messages: messages ?? this.messages,
    loading: loading ?? this.loading,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    failure: clearFailure ? null : failure ?? this.failure,
    loaded: loaded ?? this.loaded,
    noOlder: noOlder ?? this.noOlder,
    restored: restored ?? this.restored,
    mayHaveOlder: mayHaveOlder ?? this.mayHaveOlder,
    back: back ?? this.back,
  );
}

final folderProvider =
    NotifierProvider.family<FolderNotifier, FolderView, FolderRef>(
      FolderNotifier.new,
    );

/// One folder's messages: the phone's copy at once, then what the server
/// says, and the changes the user makes (read, star, archive, delete).
class FolderNotifier extends Notifier<FolderView> {
  FolderNotifier(this.folder);
  final FolderRef folder;

  static const pageSize = 50;

  MailCache get _cache => ref.read(mailCacheProvider);
  String get _accountId => folder.accountId;
  String get _folderId => folder.folderId;

  Future<MailBackend> get _backend =>
      ref.read(mailBackendsProvider).of(_accountId);

  Timer? _wakeTimer;

  /// Whether this is the account's inbox; null until the folders are known.
  bool? _inbox;

  /// Message-ID headers of mail back from snooze, kept first while unread.
  Set<String> _backHeaders = const {};

  @override
  FolderView build() {
    ref.onDispose(() => _wakeTimer?.cancel());
    // The details switch changed: the widget hears about this inbox again.
    ref.listen(widgetDetailsProvider, (before, next) {
      if (before?.value != null && before?.value != next.value) {
        _showOnWidget();
      }
    });
    Future.microtask(() async {
      await _showCached();
      await refresh();
    });
    return const FolderView(loading: true);
  }

  Future<List<MessageSummary>> _cached([int? atLeast]) => _cache.messages(
    _accountId,
    _folderId,
    limit: atLeast == null || atLeast < pageSize ? pageSize : atLeast,
  );

  Future<void> _showCached() async {
    // One more than a page, to know whether the phone has older ones too.
    final messages = await _cached(pageSize + 1);
    if (!ref.mounted) return;
    final more = messages.length > pageSize;
    state = state.copyWith(
      messages: more ? messages.sublist(0, pageSize) : messages,
      mayHaveOlder: state.mayHaveOlder || more,
    );
  }

  /// Asks the server what is new. In the inbox, also brings back snoozed
  /// mail that is due.
  Future<void> refresh() async {
    if (!await _pull()) return;
    if (!await _isInbox()) return;
    try {
      if (await _wakeDue()) await _pull();
    } on Object catch (e) {
      // Still snoozed; tried again at the next look.
      if (ref.mounted) state = state.copyWith(failure: _failureOf(e));
    }
    await _showBack();
    await _scheduleWake();
  }

  /// One look at the server. False when it failed.
  Future<bool> _pull() async {
    if (!ref.mounted) return false;
    state = state.copyWith(loading: true);
    try {
      final backend = await _backend;
      final changes = await backend.changes(
        _folderId,
        sinceState: await _cache.folderState(_accountId, _folderId),
        limit: pageSize,
      );
      await _cache.applyChanges(_accountId, _folderId, changes);
      final messages = await _cached(
        changes.resync ? pageSize : state.messages.length,
      );
      if (!ref.mounted) return false;
      final full = changes.upserted.length >= pageSize;
      state = state.copyWith(
        messages: messages,
        loading: false,
        loaded: true,
        clearFailure: true,
        // A fresh start pages back from the new window again.
        mayHaveOlder: changes.resync ? full : state.mayHaveOlder || full,
        noOlder: changes.resync ? false : null,
      );
      await _sweep(changes.upserted);
      await _showOnWidget();
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(loading: false, failure: _failureOf(e));
      return false;
    }
  }

  Future<bool> _isInbox() async {
    if (_inbox case final known?) return known;
    try {
      final folders = await ref.read(foldersProvider(_accountId).future);
      final here = folders.where((f) => f.id == _folderId).firstOrNull;
      return _inbox = here?.role == FolderRole.inbox;
    } on Object {
      return false;
    }
  }

  /// A list kept in the vault, or nothing when the vault can't be read.
  Future<List<T>> _kept<T>(ItemList<T> list) async {
    try {
      return await list.all().timeout(const Duration(seconds: 10));
    } on Object {
      return const [];
    }
  }

  /// New unread inbox mail: the user's rules first, then mail from a
  /// blocked sender, or that the trained filter is sure is junk, goes to
  /// Junk. Mail back from snooze is left alone.
  Future<void> _sweep(List<MessageSummary> fresh) async {
    final unread = [
      for (final m in fresh)
        if (!m.seen && !_backHeaders.contains(m.messageIdHeader)) m,
    ];
    if (unread.isEmpty || !ref.mounted || !await _isInbox()) return;
    try {
      final folders = await ref.read(foldersProvider(_accountId).future);
      final rules = sortedRules(await _kept(ref.read(ruleListProvider)));
      final junk = folderWithRole(folders, FolderRole.junk)?.id;
      final model = junk == null ? null : await ref.read(spamProvider.future);
      for (final m in unread) {
        if (!ref.mounted) return;
        if (ruleFor(rules, _accountId, m) case final rule?) {
          await _applyRule(rule, m, folders);
        } else if (junk != null && model!.shouldMove(m)) {
          await moveOrDelete(m, junk);
        }
      }
    } on Object {
      // Left in the inbox; the next look tries again only for new mail.
    }
  }

  Future<void> _applyRule(
    MailRule rule,
    MessageSummary m,
    List<MailFolder> folders,
  ) async {
    var current = m;
    if (rule.markRead) {
      await setSeen([current], true);
      current = current.copyWith(seen: true);
    }
    if (rule.star) {
      await setFlagged(current, true);
      current = current.copyWith(flagged: true);
    }
    final target = rule.moveTo?.resolve(folders);
    if (target != null && target != _folderId) {
      await moveOrDelete(current, target);
    }
  }

  /// This account's snoozes.
  Future<List<Snooze>> _snoozes() async => [
    for (final s in await _kept(ref.read(snoozeListProvider)))
      if (s.accountId == _accountId) s,
  ];

  /// Brings back this account's snoozed mail that is due. True when some
  /// came back.
  Future<bool> _wakeDue() async {
    final list = ref.read(snoozeListProvider);
    final now = clock.now();
    final mine = await _snoozes();
    for (final s in mine) {
      if (s.back case final back? when now.difference(back) > snoozeBackFor) {
        await list.delete(s.id);
      }
    }
    final due = [
      for (final s in mine)
        if (s.back == null && !s.until.isAfter(now)) s,
    ];
    if (due.isEmpty) return false;
    final done = await wakeSnoozed(await _backend, [
      for (final s in due) s.alarm,
    ]);
    for (final s in due) {
      if (done.contains(s.messageIdHeader)) await list.save(s.wokeAt(now));
    }
    await SnoozeAlarms(ref.read(notifyStoreProvider)).remove(_accountId, done);
    _backHeaders = {..._backHeaders, ...done};
    for (final folderId in {for (final s in due) s.alarm.folderId}) {
      ref.invalidate(folderProvider(FolderRef(_accountId, folderId)));
    }
    return done.isNotEmpty;
  }

  /// Finds the unread mail back from snooze, to show it first.
  Future<void> _showBack() async {
    final now = clock.now();
    _backHeaders = {
      for (final s in await _snoozes())
        if (s.back case final back? when now.difference(back) <= snoozeBackFor)
          s.messageIdHeader,
    };
    await _refreshBack();
  }

  Future<void> _refreshBack() async {
    if (_backHeaders.isEmpty && state.back.isEmpty) return;
    final found = _backHeaders.isEmpty
        ? const <MessageSummary>[]
        : await _cache.withMessageIds(_accountId, _folderId, _backHeaders);
    if (!ref.mounted) return;
    state = state.copyWith(
      back: [
        for (final m in found)
          if (!m.seen) m,
      ]..sort((a, b) => b.date.compareTo(a.date)),
    );
  }

  /// Looks again when the next snoozed message is due, while the app is
  /// open (at most a day ahead; the next look sets it again).
  Future<void> _scheduleWake() async {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    if (!ref.mounted) return;
    final now = clock.now();
    DateTime? next;
    for (final s in await _snoozes()) {
      if (s.back == null && (next == null || s.until.isBefore(next))) {
        next = s.until;
      }
    }
    if (next == null || !ref.mounted) return;
    var wait = next.difference(now);
    if (wait.isNegative) wait = Duration.zero;
    if (wait > const Duration(days: 1)) wait = const Duration(days: 1);
    _wakeTimer = Timer(wait + const Duration(seconds: 1), refresh);
  }

  /// Snoozes [messages] until [until]: they wait in the Snoozed folder and
  /// come back here, unread. False when the server refused.
  Future<bool> snooze(List<MessageSummary> messages, DateTime until) async {
    final usable = [
      for (final m in messages)
        if (m.messageIdHeader != null) m,
    ];
    if (usable.isEmpty) return false;
    try {
      final backend = await _backend;
      final folders = await ref.read(foldersProvider(_accountId).future);
      final target = await snoozedFolder(backend, folders);
      if (!folders.any((f) => f.id == target.id)) {
        unawaited(ref.read(foldersProvider(_accountId).notifier).refresh());
      }
      final list = ref.read(snoozeListProvider);
      final alarms = SnoozeAlarms(ref.read(notifyStoreProvider));
      final earlier = await _snoozes();
      for (final m in usable) {
        final header = m.messageIdHeader!;
        for (final s in earlier) {
          if (s.messageIdHeader == header) await list.delete(s.id);
        }
        final alarm = SnoozeAlarm(
          accountId: _accountId,
          folderId: target.id,
          messageIdHeader: header,
          returnTo: _folderId,
          until: until,
        );
        await list.save(
          Snooze.create(alarm, subject: m.subject, from: m.from.label),
        );
        await alarms.add(alarm);
        await moveOrDelete(m, target.id);
      }
      // The inbox (whichever list is open) wakes them.
      final inbox = folderWithRole(folders, FolderRole.inbox)?.id;
      if (inbox == _folderId) {
        unawaited(_scheduleWake());
      } else if (inbox != null) {
        unawaited(
          ref
              .read(folderProvider(FolderRef(_accountId, inbox)).notifier)
              ._scheduleWake(),
        );
      }
      return true;
    } catch (e) {
      if (ref.mounted) state = state.copyWith(failure: _failureOf(e));
      return false;
    }
  }

  /// Brings [messages] back from the Snoozed folder now, to where they
  /// came from.
  Future<void> unsnooze(List<MessageSummary> messages) async {
    final list = ref.read(snoozeListProvider);
    final alarms = SnoozeAlarms(ref.read(notifyStoreProvider));
    final mine = await _snoozes();
    final headers = <String>{};
    for (final m in messages) {
      final s = mine.where((s) => s.messageIdHeader == m.messageIdHeader);
      if (s.isEmpty) continue;
      headers.add(s.first.messageIdHeader);
      for (final each in s) {
        await list.delete(each.id);
      }
      await moveOrDelete(m, s.first.alarm.returnTo);
    }
    await alarms.remove(_accountId, headers);
  }

  /// The next page of older messages.
  Future<void> loadOlder() async {
    final current = state.messages;
    if (current.isEmpty || state.loadingOlder || state.noOlder) return;
    state = state.copyWith(loadingOlder: true);
    // Older messages already on the phone come first: they show offline
    // too. The server is asked once the phone has no more.
    final kept = await _cached(current.length + pageSize);
    if (kept.length > current.length) {
      if (!ref.mounted) return;
      state = state.copyWith(messages: kept, loadingOlder: false);
      return;
    }
    try {
      final backend = await _backend;
      final older = await backend.older(
        _folderId,
        beforeId: _oldestId(current),
        limit: pageSize,
      );
      await _apply(upserted: older);
      final messages = await _cached(current.length + older.length);
      if (!ref.mounted) return;
      state = state.copyWith(
        messages: messages,
        loadingOlder: false,
        noOlder: older.isEmpty,
        clearFailure: true,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(loadingOlder: false, failure: _failureOf(e));
    }
  }

  /// Where to continue paging back. The list is sorted by date, which
  /// need not follow arrival order; IMAP UIDs do, so the lowest one is the
  /// cursor. Ids that aren't numbers (JMAP) fall back to the last row.
  static String _oldestId(List<MessageSummary> messages) {
    int? lowest;
    for (final m in messages) {
      final uid = int.tryParse(m.id);
      if (uid == null) return messages.last.id;
      if (lowest == null || uid < lowest) lowest = uid;
    }
    return '$lowest';
  }

  /// Writes to the phone's copy without changing the sync marker.
  Future<void> _apply({
    List<MessageSummary> upserted = const [],
    List<String> removedIds = const [],
  }) async {
    final marker = await _cache.folderState(_accountId, _folderId);
    await _cache.applyChanges(
      _accountId,
      _folderId,
      FolderChanges(
        state: marker ?? '',
        upserted: upserted,
        removedIds: removedIds,
      ),
    );
  }

  Future<void> _showChanged() async {
    final messages = await _cached(state.messages.length);
    if (ref.mounted) state = state.copyWith(messages: messages);
    await _refreshBack();
    await _showOnWidget();
  }

  /// Inbox only: tells the home screen widget how many are unread (and,
  /// when the user allowed it, who from and the subjects).
  Future<void> _showOnWidget() async {
    if (!ref.mounted || !await _isInbox()) return;
    try {
      final host = ref.read(widgetHostProvider);
      final details = await widgetDetails(ref.read(notifyStoreProvider));
      final newest = await _cache.messages(
        _accountId,
        _folderId,
        limit: widgetWindow,
      );
      await showInboxOnWidget(host, _accountId, newest, details: details);
    } on Object {
      // The widget keeps what it had; the next change tries again.
    }
  }

  /// Changes the phone's copy first, so the screen answers at once, then
  /// the server. If the server refuses, the [original] rows are put back.
  Future<void> _change(
    List<MessageSummary> original,
    List<MessageSummary> changed,
    Future<void> Function(MailBackend backend) remote,
  ) async {
    await _apply(upserted: changed);
    await _showChanged();
    try {
      await remote(await _backend);
    } catch (e) {
      if (!ref.mounted) return;
      await _apply(upserted: original);
      await _showChanged();
      if (ref.mounted) state = state.copyWith(failure: _failureOf(e));
    }
  }

  Future<void> setSeen(List<MessageSummary> messages, bool seen) {
    final original = [
      for (final m in messages)
        if (m.seen != seen) m,
    ];
    if (original.isEmpty) return Future.value();
    final changed = [for (final m in original) m.copyWith(seen: seen)];
    return _change(
      original,
      changed,
      (b) => b.setSeen(_folderId, [for (final m in changed) m.id], seen),
    );
  }

  Future<void> setFlagged(MessageSummary message, bool flagged) => _change(
    [message],
    [message.copyWith(flagged: flagged)],
    (b) => b.setFlagged(_folderId, [message.id], flagged),
  );

  /// Moves [message] to [toFolderId]; with null, deletes it for good.
  Future<void> moveOrDelete(MessageSummary message, String? toFolderId) async {
    // Off the list in this frame: a swiped row must leave at once.
    state = state.copyWith(
      messages: [
        for (final m in state.messages)
          if (m.id != message.id) m,
      ],
      back: [
        for (final m in state.back)
          if (m.id != message.id) m,
      ],
    );
    await _apply(removedIds: [message.id]);
    await _showChanged();
    try {
      final backend = await _backend;
      if (toFolderId == null) {
        await backend.expunge(_folderId, [message.id]);
      } else {
        await backend.move(_folderId, [message.id], toFolderId);
        // The target folder fetches the message under its new id.
        ref.invalidate(folderProvider(FolderRef(_accountId, toFolderId)));
      }
    } catch (e) {
      if (!ref.mounted) return;
      // Still on the server: back on the list, wherever it was paged in.
      await _apply(upserted: [message]);
      await _showChanged();
      if (ref.mounted) {
        state = state.copyWith(
          failure: _failureOf(e),
          restored: state.restored + 1,
        );
      }
    }
  }
}

@immutable
class MessageRef {
  const MessageRef(this.accountId, this.folderId, this.id);
  final String accountId;
  final String folderId;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is MessageRef &&
      other.accountId == accountId &&
      other.folderId == folderId &&
      other.id == id;

  @override
  int get hashCode => Object.hash(accountId, folderId, id);
}

/// A message's text and attachment list: the phone's copy, or the server's.
/// Dropped when no screen shows it, so a renumbered folder (new UID
/// validity) never shows an old body under a reused id.
final messageBodyProvider = FutureProvider.autoDispose
    .family<MessageBody, MessageRef>((ref, m) async {
      final cache = ref.read(mailCacheProvider);
      final keys = ref.read(pgpKeysProvider);
      final cached = await cache.body(m.accountId, m.folderId, m.id);
      // Kept as it came (an encrypted mail stays encrypted on disk), and
      // opened each time it is shown.
      if (cached != null) return keys.open(cached);
      final backend = await ref.read(mailBackendsProvider).of(m.accountId);
      final body = await backend.body(m.folderId, m.id);
      await cache.putBody(m.accountId, m.folderId, m.id, body);
      return keys.open(body);
    });
