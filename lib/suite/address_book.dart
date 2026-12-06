import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../protocol/mail_backend.dart';
import '../sync/mail_service.dart';
import 'suite_host.dart';

/// Addresses to offer while the user types a recipient: from ZT Contacts'
/// copy on the phone (when switched on), then people in the account's mail
/// on the phone, most frequent first.
class AddressBook {
  AddressBook(this._ref);
  final Ref _ref;

  Future<List<MailAddress>> suggest(
    String accountId,
    String query, {
    bool contacts = false,
    Set<String> skip = const {},
    int limit = 6,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const [];
    final found = <String, MailAddress>{};
    bool take(MailAddress a) {
      final email = a.email.trim().toLowerCase();
      if (email.isEmpty || skip.contains(email) || found.containsKey(email)) {
        return false;
      }
      found[email] = a;
      return true;
    }

    if (contacts) {
      try {
        for (final a
            in await _ref
                .read(suiteHostProvider)
                .findContacts(q, limit: limit)) {
          take(a);
        }
      } on Object {
        // No contacts this time; mail still helps.
      }
    }
    if (found.length < limit) {
      final counts = <String, int>{};
      final byEmail = <String, MailAddress>{};
      for (final m
          in await _ref
              .read(mailCacheProvider)
              .search(accountId, q, limit: 100)) {
        for (final a in [m.from, ...m.to, ...m.cc]) {
          final email = a.email.trim().toLowerCase();
          if (!email.contains(q) && !a.name.toLowerCase().contains(q)) continue;
          counts[email] = (counts[email] ?? 0) + 1;
          // A name is better than none.
          final known = byEmail[email];
          if (known == null || (known.name.isEmpty && a.name.isNotEmpty)) {
            byEmail[email] = a;
          }
        }
      }
      final ranked = byEmail.keys.toList()
        ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
      for (final e in ranked) {
        if (found.length >= limit) break;
        take(byEmail[e]!);
      }
    }
    return found.values.take(limit).toList();
  }
}

final addressBookProvider = Provider<AddressBook>(AddressBook.new);
