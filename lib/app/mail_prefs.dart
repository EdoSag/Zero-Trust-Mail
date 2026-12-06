import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// Mail's own choices on this phone.
@immutable
class MailPrefs {
  const MailPrefs({this.conversations = true});

  /// Messages of one conversation share a row in the list.
  final bool conversations;

  MailPrefs copyWith({bool? conversations}) =>
      MailPrefs(conversations: conversations ?? this.conversations);

  Map<String, Object?> toJson() => {'conversations': conversations};

  factory MailPrefs.fromJson(Map<String, Object?> j) =>
      MailPrefs(conversations: j['conversations'] as bool? ?? true);
}

const _key = 'mail_prefs';

final mailPrefsProvider = AsyncNotifierProvider<MailPrefsNotifier, MailPrefs>(
  MailPrefsNotifier.new,
);

class MailPrefsNotifier extends AsyncNotifier<MailPrefs> {
  PreferencesStore get _store => ref.read(ztPreferencesStoreProvider);

  @override
  Future<MailPrefs> build() async {
    try {
      final text = await _store.read(_key);
      if (text == null) return const MailPrefs();
      return MailPrefs.fromJson(
        (jsonDecode(text) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const MailPrefs();
    }
  }

  Future<void> change(MailPrefs Function(MailPrefs) edit) async {
    final next = edit(state.value ?? await future);
    state = AsyncData(next);
    await _store.write(_key, jsonEncode(next.toJson()));
  }
}
