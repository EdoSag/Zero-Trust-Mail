import 'package:flutter/services.dart';

/// The Android side of new-mail notifications (MailCheck.kt): the job
/// scheduler and the notifications themselves. Tests put a made-up one
/// here.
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
  Future<void> schedule() => _call<void>('schedule');

  @override
  Future<void> cancel() => _call<void>('cancel');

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
  }) async =>
      await _call<bool>('notify', {
        'slot': slot,
        'channel': channel,
        'title': title,
        'text': text,
      }) ??
      false;

  @override
  Future<void> finish() => _call<void>('finish');
}
