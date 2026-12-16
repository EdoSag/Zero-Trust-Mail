import 'package:flutter/services.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// The Android side of new-mail notifications: the core's background jobs
/// (ZtJobs, on Android's JobScheduler) and its notifications
/// (ZtBackground), and MailCheck.kt for what is Mail's own (asking to
/// notify, clearing the notifications). Tests put a made-up one here.
abstract class NotifyHost {
  /// About every 15 minutes from now on, when there is a connection, also
  /// after the phone restarts.
  Future<void> schedule();
  Future<void> cancel();
  Future<bool> notificationsAllowed();

  /// Asks Android to let the app notify (Android 13 and newer ask the
  /// user). True when it may.
  Future<bool> askNotifications();

  /// From the check only. One notification per [slot] (an account),
  /// replaced by the next. False when Android did not show it.
  Future<bool> notify({
    required int slot,
    required String channel,
    required String title,
    required String text,
  });

  /// From the check only: it is done, Android may stop it.
  Future<void> finish();
}

class ChannelNotifyHost implements NotifyHost {
  const ChannelNotifyHost();

  static const _channel = MethodChannel('zt_mail/notify');

  /// The new-mail check as Android runs it: about every 15 minutes, when
  /// there is a connection, the entrypoint `newMailCheck` in lib/main.dart.
  /// The name, the conditions and the back-off are the ones the check had
  /// on WorkManager; [ZtExistingJob.keep] leaves a check that is already
  /// waiting alone, so opening the app does not push it back.
  static const newMailJob = ZtJob.periodic(
    name: 'zt_mail_new_mail_check',
    entrypoint: 'newMailCheck',
    every: Duration(minutes: 15),
    constraints: ZtJobConstraints(network: ZtJobNetwork.connected),
    backoff: ZtJobBackoff.linear,
    backoffDelay: Duration(minutes: 15),
    // Slow servers get a few minutes; Android gives a job ten.
    timeout: Duration(minutes: 5),
    existing: ZtExistingJob.keep,
  );

  /// The channel of new-mail (and "not sent") notifications, and the id of
  /// the first: one per account ([notify]'s slot) from there. The same as
  /// before, so a person's choices for the channel stay.
  static const notificationChannel = 'new_mail';
  static const firstNotificationId = 5100;

  /// What a tap on a notification opens: the app, as before.
  static const _activity = 'dev.sagron.zerotrustmail.MainActivity';

  /// Not on Android (tests, a desktop run): there are no notifications.
  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> schedule() async {
    // The check that WorkManager kept before this version, if Android
    // still has it: it can't run any more.
    await _call<void>('forgetOldWork');
    try {
      await ZtJobs.instance.schedule(newMailJob);
    } on PlatformException {
      // Android refused it; asked again when the app next opens.
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await ZtJobs.instance.cancel(newMailJob.name);
    } on PlatformException {
      // Nothing waiting.
    }
    // Takes the notifications away, and any check WorkManager kept.
    await _call<void>('cancel');
  }

  @override
  Future<bool> notificationsAllowed() async =>
      await _call<bool>('notificationsAllowed') ?? false;

  @override
  Future<bool> askNotifications() async =>
      await _call<bool>('askNotifications') ?? false;

  @override
  Future<bool> notify({
    required int slot,
    required String channel,
    required String title,
    required String text,
  }) async {
    if (title.isEmpty || channel.isEmpty) return false;
    try {
      return await ZtBackground.instance.notify(
        ZtNotification(
          channelId: notificationChannel,
          channelName: channel,
          id: firstNotificationId + slot,
          title: title,
          text: text,
          smallIcon: 'ic_notification',
          activity: _activity,
        ),
      );
    } on Object {
      return false;
    }
  }

  @override
  Future<void> finish() => ZtBackground.instance.finish();
}
