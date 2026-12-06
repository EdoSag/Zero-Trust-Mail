import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../notify/notify_providers.dart';
import '../protocol/mail_backend.dart';

/// How many messages the home screen widget lists at most.
const widgetRows = 8;

/// How many of the newest inbox messages the widget counts from, in the
/// app and in the background check alike, so both give the same number.
/// When all of them are unread the widget says "20+".
const widgetWindow = 20;

/// One line on the home screen widget.
class WidgetRow {
  const WidgetRow({
    required this.from,
    required this.subject,
    required this.at,
  });

  final String from;
  final String subject;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'from': from,
    'subject': subject,
    'at': at.millisecondsSinceEpoch,
  };
}

/// The Android side of the home screen widget (MailWidget.kt, channel
/// `zt_mail/widget`). What it is given is kept unencrypted on the phone
/// for the launcher, so only the count goes unless the user switched
/// details on. Tests put a made-up one here.
abstract class WidgetHost {
  /// What one account's inbox shows now: how many unread ([more]: at
  /// least that many), and [rows] (empty unless details are on).
  Future<void> show(
    String accountId,
    int unread,
    List<WidgetRow> rows, {
    bool more = false,
  });

  /// Drops every account but [keep].
  Future<void> keepOnly(Set<String> keep);

  /// Drops everything (signed out).
  Future<void> clear();
}

class ChannelWidgetHost implements WidgetHost {
  const ChannelWidgetHost();

  static const _channel = MethodChannel('zt_mail/widget');

  /// Not on Android (tests, a desktop run): there is no home screen.
  Future<void> _call(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Nothing to show it on.
    } on PlatformException {
      // The next change tries again.
    }
  }

  @override
  Future<void> show(
    String accountId,
    int unread,
    List<WidgetRow> rows, {
    bool more = false,
  }) => _call('show', {
    'account': accountId,
    'unread': unread,
    'more': more,
    'rows': [for (final r in rows) r.toJson()],
  });

  @override
  Future<void> keepOnly(Set<String> keep) =>
      _call('keepOnly', {'accounts': keep.toList()});

  @override
  Future<void> clear() => _call('clear');
}

final widgetHostProvider = Provider<WidgetHost>(
  (ref) => const ChannelWidgetHost(),
);

/// Whether the widget may show who wrote and the subject (the W3 switch,
/// off by default). Kept in the Keystore store so the background check,
/// which runs while the vault is locked, reads it too.
const widgetDetailsKey = 'mail_widget_details';

Future<bool> widgetDetails(PreferencesStore store) async =>
    await store.read(widgetDetailsKey) == 'true';

/// Tells the widget about one account's inbox, from its newest
/// [messages]: the unread among the newest [widgetWindow] are counted, and
/// listed when [details].
Future<void> showInboxOnWidget(
  WidgetHost host,
  String accountId,
  List<MessageSummary> messages, {
  required bool details,
}) {
  final newest = [...messages]..sort((a, b) => b.date.compareTo(a.date));
  final window = newest.take(widgetWindow).toList();
  final unread = [
    for (final m in window)
      if (!m.seen) m,
  ];
  return host.show(accountId, unread.length, [
    if (details)
      for (final m in unread.take(widgetRows))
        WidgetRow(from: m.from.label, subject: m.subject, at: m.date),
  ], more: window.length >= widgetWindow && unread.length == window.length);
}

final widgetDetailsProvider = AsyncNotifierProvider<WidgetDetails, bool>(
  WidgetDetails.new,
);

/// The Settings switch "Show details on the home screen".
class WidgetDetails extends AsyncNotifier<bool> {
  PreferencesStore get _store => ref.read(notifyStoreProvider);

  @override
  Future<bool> build() => widgetDetails(_store);

  /// Turning it off removes what the widget kept at once: the counts come
  /// back with the next look at each inbox.
  Future<void> set(bool on) async {
    await _store.write(widgetDetailsKey, on ? 'true' : 'false');
    if (!on) await ref.read(widgetHostProvider).clear();
    if (ref.mounted) state = AsyncData(on);
  }
}
