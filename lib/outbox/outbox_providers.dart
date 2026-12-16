import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../compose/mail_sender.dart';
import '../sync/mail_service.dart';
import 'outbox.dart';

/// Asks Android to run the outbox at a time, also while the app is
/// closed (the core's background jobs). Tests leave it out: without Android
/// it does nothing.
abstract interface class OutboxScheduler {
  /// Runs the outbox at about [at], once there is a connection; null
  /// cancels the run.
  Future<void> wakeAt(DateTime? at);
}

class ChannelOutboxScheduler implements OutboxScheduler {
  const ChannelOutboxScheduler();

  /// The name the outbox's run had on WorkManager.
  static const jobName = 'zt_mail_outbox';

  /// The outbox's run: once, [delay] from now at the earliest, when there
  /// is a connection, the entrypoint `outboxSend` in lib/main.dart. It
  /// replaces the run asked for before: the app asks again whenever the
  /// outbox changes, and the run asks for the next as it ends.
  static ZtJob job(Duration delay) => ZtJob.once(
    name: jobName,
    entrypoint: 'outboxSend',
    delay: delay,
    constraints: const ZtJobConstraints(network: ZtJobNetwork.connected),
    backoff: ZtJobBackoff.linear,
    backoffDelay: const Duration(minutes: 1),
    timeout: const Duration(minutes: 5),
    existing: ZtExistingJob.replace,
  );

  @override
  Future<void> wakeAt(DateTime? at) async {
    try {
      if (at == null) {
        await ZtJobs.instance.cancel(jobName);
      } else {
        final delay = at.difference(clock.now());
        await ZtJobs.instance.schedule(
          job(delay.isNegative ? Duration.zero : delay),
        );
      }
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Sent the next time the app is open.
    }
  }
}

final outboxStoreProvider = Provider<OutboxStore>(
  (ref) => FileOutboxStore.standard(),
);

final outboxSchedulerProvider = Provider<OutboxScheduler>(
  (ref) => const ChannelOutboxScheduler(),
);

/// Something the outbox did that the screen tells about.
sealed class OutboxEvent {
  const OutboxEvent(this.entry);
  final OutboxEntry entry;
}

class OutboxSent extends OutboxEvent {
  const OutboxSent(super.entry);
}

class OutboxFailed extends OutboxEvent {
  const OutboxFailed(super.entry);
}

final _outboxEvents = Provider<StreamController<OutboxEvent>>((ref) {
  final c = StreamController<OutboxEvent>.broadcast();
  ref.onDispose(c.close);
  return c;
});

final outboxEventsProvider = StreamProvider<OutboxEvent>(
  (ref) => ref.watch(_outboxEvents).stream,
);

final outboxProvider = AsyncNotifierProvider<Outbox, List<OutboxEntry>>(
  Outbox.new,
);

/// The messages waiting to go, soonest first. While the app is open it
/// sends each when its time comes; Android is asked to do the same while
/// it is closed.
class Outbox extends AsyncNotifier<List<OutboxEntry>> {
  /// Only what the signed-in Zero-Trust account queued.
  late OutboxStore _store;

  OutboxStore _storeOfUser() {
    final store = ref.read(outboxStoreProvider);
    String? user;
    try {
      user = ref.read(accountServiceProvider).currentUserId;
    } on Object {
      // No account backend (tests).
    }
    return user == null ? store : OwnedOutboxStore(store, user);
  }

  Timer? _timer;
  bool _running = false;
  bool _again = false;

  @override
  Future<List<OutboxEntry>> build() async {
    ref.onDispose(() => _timer?.cancel());
    // Built again at sign-out and sign-in (the vault locks between), so
    // the next account never sees this one's mail.
    ref.watch(vaultControllerProvider.select((s) => s is VaultUnlocked));
    _store = _storeOfUser();
    final all = await _store.all();
    _plan(all);
    return _sorted(all);
  }

  static List<OutboxEntry> _sorted(List<OutboxEntry> all) =>
      [...all]..sort((a, b) => a.sendAt.compareTo(b.sendAt));

  Future<void> _reload() async {
    final all = await _store.all();
    if (!ref.mounted) return;
    state = AsyncData(_sorted(all));
    _plan(all);
  }

  void _plan(List<OutboxEntry> all) {
    _timer?.cancel();
    _timer = null;
    final next = nextWake(all);
    unawaited(ref.read(outboxSchedulerProvider).wakeAt(next));
    if (next == null) return;
    final wait = next.difference(clock.now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      unawaited(flush());
    });
  }

  /// Adds [entry]; it goes at its time.
  Future<void> queue(OutboxEntry entry) async {
    await _store.put(entry);
    await _reload();
  }

  /// Takes [id] out before it goes. Null when it is already on its way or
  /// gone.
  Future<OutboxEntry?> takeBack(String id) async {
    // Held while it is taken out, so no sender starts on it meanwhile.
    if (!await _store.claim(id, clock.now())) return null;
    try {
      final e = await _store.get(id);
      if (e == null || e.sendingAt(clock.now())) return null;
      await _store.remove(id);
      await _reload();
      return e;
    } finally {
      await _store.unclaim(id);
    }
  }

  /// Sends [id] now, whatever its time or last failure.
  Future<void> sendNow(String id) async {
    final e = await _store.get(id);
    if (e == null) return;
    await _store.put(
      e.copyWith(sendAt: clock.now(), failure: () => null, attempts: 0),
    );
    await flush(ids: {id});
  }

  /// Sends what is due (with [ids], those).
  Future<void> flush({Set<String>? ids}) async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final backends = ref.read(mailBackendsProvider);
      final run = await runOutbox(
        store: _store,
        backendFor: (e) => backends.of(e.account.id),
        ids: ids,
      );
      if (!ref.mounted) return;
      final events = ref.read(_outboxEvents);
      for (final e in run.sent) {
        ref.read(mailSenderProvider).sentFrom(e.account.id);
        events.add(OutboxSent(e));
      }
      for (final e in run.failed) {
        events.add(OutboxFailed(e));
      }
    } finally {
      _running = false;
    }
    if (!ref.mounted) return;
    await _reload();
    if (_again) {
      _again = false;
      await flush();
    }
  }
}
