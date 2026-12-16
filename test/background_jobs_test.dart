import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/notify/notify_host.dart';
import 'package:zerotrust_mail/outbox/outbox_providers.dart';

/// The new-mail check and the outbox run on the core's background jobs
/// (ZtJobs) and post through its notifications (ZtBackground), with the
/// names, conditions, channel and ids they had on WorkManager.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const jobs = MethodChannel('bz.zerotrust.core/jobs');
  const background = MethodChannel('bz.zerotrust.core/background');
  const notify = MethodChannel('zt_mail/notify');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    Future<Object?> record(MethodCall call) async {
      calls.add(call);
      return switch (call.method) {
        'schedule' => 'scheduled',
        'cancel' => call.arguments is Map ? true : null,
        'notify' => true,
        _ => null,
      };
    }

    messenger.setMockMethodCallHandler(jobs, record);
    messenger.setMockMethodCallHandler(background, record);
    messenger.setMockMethodCallHandler(notify, record);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(jobs, null);
    messenger.setMockMethodCallHandler(background, null);
    messenger.setMockMethodCallHandler(notify, null);
  });

  test('the new-mail check keeps its name, schedule and conditions', () {
    const job = ChannelNotifyHost.newMailJob;
    expect(job.name, 'zt_mail_new_mail_check');
    expect(job.entrypoint, 'newMailCheck');
    expect(job.every, const Duration(minutes: 15));
    expect(job.constraints.network, ZtJobNetwork.connected);
    expect(job.backoff, ZtJobBackoff.linear);
    expect(job.backoffDelay, const Duration(minutes: 15));
    expect(job.timeout, const Duration(minutes: 5));
    expect(job.existing, ZtExistingJob.keep);
    job.check();
  });

  test('the outbox keeps its name and conditions', () {
    final job = ChannelOutboxScheduler.job(const Duration(minutes: 3));
    expect(job.name, 'zt_mail_outbox');
    expect(job.entrypoint, 'outboxSend');
    expect(job.periodic, isFalse);
    expect(job.delay, const Duration(minutes: 3));
    expect(job.constraints.network, ZtJobNetwork.connected);
    expect(job.backoff, ZtJobBackoff.linear);
    expect(job.backoffDelay, const Duration(minutes: 1));
    expect(job.existing, ZtExistingJob.replace);
    job.check();
  });

  test('switching on forgets WorkManager\'s check, then schedules', () async {
    await const ChannelNotifyHost().schedule();
    expect(calls.map((c) => c.method), ['forgetOldWork', 'schedule']);
    final args = calls.last.arguments as Map;
    expect(args['name'], 'zt_mail_new_mail_check');
    expect(args['existing'], 'keep');
    expect(args['network'], 'connected');
  });

  test(
    'switching off cancels the check and clears the notifications',
    () async {
      await const ChannelNotifyHost().cancel();
      expect(calls.map((c) => c.method), ['cancel', 'cancel']);
      expect(calls.first.arguments, {'name': 'zt_mail_new_mail_check'});
    },
  );

  test('a notification keeps the channel and the id of its slot', () async {
    final shown = await const ChannelNotifyHost().notify(
      slot: 2,
      channel: 'New mail',
      title: 'Noa Cohen',
      text: 'Planning',
    );
    expect(shown, isTrue);
    final args = calls.single.arguments as Map;
    expect(calls.single.method, 'notify');
    expect(args['channelId'], 'new_mail');
    expect(args['channelName'], 'New mail');
    expect(args['id'], 5102);
    expect(args['smallIcon'], 'ic_notification');
    expect(args['activity'], 'dev.sagron.zerotrustmail.MainActivity');
  });

  test('the outbox asks for its run, or cancels it', () async {
    const scheduler = ChannelOutboxScheduler();
    await scheduler.wakeAt(DateTime.now().subtract(const Duration(hours: 1)));
    await scheduler.wakeAt(null);
    expect(calls.map((c) => c.method), ['schedule', 'cancel']);
    final args = calls.first.arguments as Map;
    expect(args['name'], 'zt_mail_outbox');
    expect(args['delayMs'], 0);
    expect(args['existing'], 'replace');
    expect(calls.last.arguments, {'name': 'zt_mail_outbox'});
  });
}
