import 'dart:math' as math;

import '../protect/sender_check.dart';
import '../protocol/mail_backend.dart';

/// The words of [m] the filter looks at: subject, preview, the sender's
/// address and domain. Lower case; Hebrew and other letters kept.
List<String> spamTokens(MessageSummary m) {
  final from = m.from.email.trim().toLowerCase();
  final words = RegExp(r'[\p{L}\p{N}$€₪%!]{2,24}', unicode: true)
      .allMatches('${m.subject} ${m.preview}'.toLowerCase())
      .map((w) => w[0]!)
      .toSet();
  return [
    ...words,
    'a:$from',
    'd:${domainOf(from)}',
    if (m.hasAttachments) 'x:files',
  ];
}

/// What the user taught the phone about junk mail: blocked senders and a
/// small word-counting (naive Bayes) model. Kept only on this phone, in
/// the Keystore-backed store.
class SpamModel {
  SpamModel({
    Set<String>? blocked,
    Map<String, (int spam, int ham)>? counts,
    this.spamMessages = 0,
    this.hamMessages = 0,
  }) : blocked = blocked ?? {},
       counts = counts ?? {};

  /// Addresses (`a@b.c`) and whole domains (`@b.c`), lower case.
  final Set<String> blocked;
  final Map<String, (int spam, int ham)> counts;
  int spamMessages;
  int hamMessages;

  /// Words kept at most; the rarest go first.
  static const maxWords = 3000;

  /// Messages of each kind needed before it moves mail on its own.
  static const minTraining = 10;

  /// How sure it must be to move a message on its own.
  static const autoThreshold = 0.97;

  /// A copy to change, so watchers see a new value.
  SpamModel copy() => SpamModel(
    blocked: {...blocked},
    counts: {...counts},
    spamMessages: spamMessages,
    hamMessages: hamMessages,
  );

  bool isBlocked(String email) {
    final e = email.trim().toLowerCase();
    return blocked.contains(e) || blocked.contains('@${domainOf(e)}');
  }

  bool get trained => spamMessages >= minTraining && hamMessages >= minTraining;

  void learn(MessageSummary m, {required bool spam}) {
    for (final t in spamTokens(m)) {
      final (s, h) = counts[t] ?? (0, 0);
      counts[t] = spam ? (s + 1, h) : (s, h + 1);
    }
    if (spam) {
      spamMessages++;
    } else {
      hamMessages++;
    }
    _prune();
  }

  void _prune() {
    if (counts.length <= maxWords) return;
    final sorted = counts.entries.toList()
      ..sort(
        (a, b) => (b.value.$1 + b.value.$2).compareTo(a.value.$1 + a.value.$2),
      );
    counts
      ..clear()
      ..addEntries(sorted.take(maxWords * 9 ~/ 10));
  }

  /// How likely [m] is junk, 0 to 1; 0.5 when it can't tell.
  double score(MessageSummary m) {
    if (spamMessages == 0 || hamMessages == 0) return 0.5;
    final prior = math.log(spamMessages / hamMessages);
    var logOdds = prior;
    var seen = 0;
    for (final t in spamTokens(m)) {
      final c = counts[t];
      if (c == null) continue;
      seen++;
      final pSpam = (c.$1 + 1) / (spamMessages + 2);
      final pHam = (c.$2 + 1) / (hamMessages + 2);
      logOdds += math.log(pSpam / pHam);
    }
    if (seen == 0) return 0.5;
    return 1 / (1 + math.exp(-logOdds));
  }

  /// Whether [m] goes to Junk without asking: a blocked sender, or a
  /// trained model that is sure.
  bool shouldMove(MessageSummary m) =>
      isBlocked(m.from.email) || (trained && score(m) >= autoThreshold);

  Map<String, Object?> toJson() => {
    'v': 1,
    'blocked': blocked.toList()..sort(),
    'spam': spamMessages,
    'ham': hamMessages,
    'words': {
      for (final e in counts.entries) e.key: [e.value.$1, e.value.$2],
    },
  };

  static SpamModel fromJson(Object? json) {
    if (json is! Map<String, Object?>) return SpamModel();
    final words = json['words'];
    return SpamModel(
      blocked: {
        for (final b in (json['blocked'] as List<Object?>?) ?? const [])
          if (b is String) b,
      },
      spamMessages: (json['spam'] as num?)?.toInt() ?? 0,
      hamMessages: (json['ham'] as num?)?.toInt() ?? 0,
      counts: {
        if (words is Map<String, Object?>)
          for (final e in words.entries)
            if (e.value case [final num s, final num h])
              e.key: (s.toInt(), h.toInt()),
      },
    );
  }
}
