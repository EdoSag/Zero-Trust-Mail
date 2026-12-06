import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// Mail's own choices on this phone.
@immutable
class MailPrefs {
  const MailPrefs({
    this.conversations = true,
    this.undoSeconds = 5,
    this.formatted = true,
    this.imageSenders = const {},
    this.contactsLookup = false,
  });

  /// Messages of one conversation share a row in the list.
  final bool conversations;

  /// How long Undo is offered after Send; 0 sends at once.
  final int undoSeconds;

  /// Mail written in HTML shows formatted (pictures from the internet
  /// hidden), rather than as plain text.
  final bool formatted;

  /// Senders (lower-case addresses) whose pictures from the internet show.
  final Set<String> imageSenders;

  /// Suggest addresses from the copy ZT Contacts keeps on the phone
  /// (needs Android's contacts permission).
  final bool contactsLookup;

  bool showsImagesFrom(String email) =>
      imageSenders.contains(email.trim().toLowerCase());

  /// The choices offered for [undoSeconds].
  static const undoChoices = [0, 5, 10, 20, 30];

  MailPrefs copyWith({
    bool? conversations,
    int? undoSeconds,
    bool? formatted,
    Set<String>? imageSenders,
    bool? contactsLookup,
  }) => MailPrefs(
    conversations: conversations ?? this.conversations,
    undoSeconds: undoSeconds ?? this.undoSeconds,
    formatted: formatted ?? this.formatted,
    imageSenders: imageSenders ?? this.imageSenders,
    contactsLookup: contactsLookup ?? this.contactsLookup,
  );

  Map<String, Object?> toJson() => {
    'conversations': conversations,
    'undoSeconds': undoSeconds,
    'formatted': formatted,
    'imageSenders': [...imageSenders],
    'contactsLookup': contactsLookup,
  };

  factory MailPrefs.fromJson(Map<String, Object?> j) => MailPrefs(
    conversations: j['conversations'] as bool? ?? true,
    undoSeconds: switch (j['undoSeconds']) {
      final int s when undoChoices.contains(s) => s,
      _ => 5,
    },
    formatted: j['formatted'] as bool? ?? true,
    imageSenders: {
      for (final e in (j['imageSenders'] as List<Object?>?) ?? const [])
        if (e is String) e,
    },
    contactsLookup: j['contactsLookup'] == true,
  );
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
