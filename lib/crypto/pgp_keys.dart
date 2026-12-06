import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../accounts/mail_account.dart';
import '../protocol/imap_backend.dart';
import '../protocol/mail_backend.dart';
import 'autocrypt.dart';
import 'pgp.dart';
import 'wkd.dart';

/// Where a contact's public key came from.
enum PeerKeySource { autocrypt, wkd, manual }

/// Someone else's public key.
class PeerKey {
  const PeerKey({
    required this.email,
    required this.publicKey,
    required this.fingerprint,
    required this.source,
    required this.updated,
    this.mutual = false,
  });

  /// Lower case.
  final String email;

  /// Armored.
  final String publicKey;
  final String fingerprint;
  final PeerKeySource source;

  /// When it was last seen (the date of the mail that carried it).
  final DateTime updated;

  /// They asked for encrypted replies (Autocrypt `prefer-encrypt=mutual`).
  final bool mutual;

  Map<String, Object?> toJson() => {
    'email': email,
    'pub': publicKey,
    'fpr': fingerprint,
    'src': source.name,
    'at': updated.toUtc().toIso8601String(),
    if (mutual) 'mutual': true,
  };

  static PeerKey? fromJson(Map<String, Object?> json) {
    final email = json['email'], pub = json['pub'], fpr = json['fpr'];
    if (email is! String || pub is! String || fpr is! String) return null;
    return PeerKey(
      email: email,
      publicKey: pub,
      fingerprint: fpr,
      source:
          PeerKeySource.values
              .where((s) => s.name == json['src'])
              .firstOrNull ??
          PeerKeySource.manual,
      updated: DateTime.tryParse('${json['at']}') ?? DateTime.utc(2026),
      mutual: json['mutual'] == true,
    );
  }
}

const _uuid = Uuid();
String _idOf(String prefix, String email) =>
    _uuid.v5(Namespace.url.value, 'zt-mail:$prefix:${email.toLowerCase()}');

/// The user's own key pairs, one per address: items of the Mail app,
/// end-to-end encrypted like everything in the vault, so every device of
/// the account opens the same mail.
final ownKeysCollection = ZtCollection<PgpKeyPair?>(
  kind: 'mail_pgp_key',
  fromJson: (id, json, _) => PgpKeyPair.fromJson(json),
  toJson: (k) => k!.toJson(),
  idOf: (k) => _idOf('own', k!.email),
);

/// Other people's public keys, learned from their mail or looked up.
final peerKeysCollection = ZtCollection<PeerKey?>(
  kind: 'mail_peer_key',
  fromJson: (id, json, _) => PeerKey.fromJson(json),
  toJson: (k) => k!.toJson(),
  idOf: (k) => _idOf('peer', k!.email),
);

/// Looks a key up in a Web Key Directory. Tests replace it.
final wkdLookupProvider = Provider<Future<Uint8List?> Function(String email)>(
  (ref) => fetchWkdKey,
);

/// Where keys are kept.
abstract interface class PgpKeyStore {
  Future<List<PgpKeyPair>> own();
  Future<void> saveOwn(PgpKeyPair pair);
  Stream<List<PgpKeyPair>> watchOwn();
  Future<Map<String, PeerKey>> peers();
  Future<void> savePeer(PeerKey key);
  Future<void> deletePeer(String email);
  Stream<Map<String, PeerKey>> watchPeers();
}

Map<String, PeerKey> _byEmail(Iterable<PeerKey?> all) => {
  for (final k in all.whereType<PeerKey>()) k.email: k,
};

/// In the vault, synced to the account's other devices.
class VaultPgpKeyStore implements PgpKeyStore {
  VaultPgpKeyStore(this._ref);
  final Ref _ref;

  SyncController get _sync => _ref.read(ztSyncControllerProvider.notifier);
  Future<LocalItemStore> get _store => _ref.read(ztLocalStoreProvider.future);

  @override
  Future<List<PgpKeyPair>> own() async => (await ownKeysCollection.list(
    await _store,
  )).whereType<PgpKeyPair>().toList();

  @override
  Future<void> saveOwn(PgpKeyPair pair) async =>
      ownKeysCollection.save(_sync, await _store, pair);

  @override
  Stream<List<PgpKeyPair>> watchOwn() async* {
    final store = await _store;
    if (store is ZtLocalStore) {
      yield* ownKeysCollection
          .watch(store)
          .map((all) => all.whereType<PgpKeyPair>().toList());
    } else {
      yield await own();
    }
  }

  @override
  Future<Map<String, PeerKey>> peers() async =>
      _byEmail(await peerKeysCollection.list(await _store));

  @override
  Future<void> savePeer(PeerKey key) async =>
      peerKeysCollection.save(_sync, await _store, key);

  @override
  Future<void> deletePeer(String email) =>
      peerKeysCollection.delete(_sync, _idOf('peer', email));

  @override
  Stream<Map<String, PeerKey>> watchPeers() async* {
    final store = await _store;
    if (store is ZtLocalStore) {
      yield* peerKeysCollection.watch(store).map(_byEmail);
    } else {
      yield await peers();
    }
  }
}

/// For tests.
class MemoryPgpKeyStore implements PgpKeyStore {
  MemoryPgpKeyStore({Iterable<PgpKeyPair> own = const []})
    : ownKeys = {for (final k in own) k.email: k};

  final Map<String, PgpKeyPair> ownKeys;
  final peerKeys = <String, PeerKey>{};
  final _changes = StreamController<void>.broadcast();

  @override
  Future<List<PgpKeyPair>> own() async => ownKeys.values.toList();

  @override
  Future<void> saveOwn(PgpKeyPair pair) async {
    ownKeys[pair.email] = pair;
    _changes.add(null);
  }

  @override
  Stream<List<PgpKeyPair>> watchOwn() async* {
    yield await own();
    await for (final _ in _changes.stream) {
      yield await own();
    }
  }

  @override
  Future<Map<String, PeerKey>> peers() async => Map.of(peerKeys);

  @override
  Future<void> savePeer(PeerKey key) async {
    peerKeys[key.email] = key;
    _changes.add(null);
  }

  @override
  Future<void> deletePeer(String email) async {
    peerKeys.remove(email);
    _changes.add(null);
  }

  @override
  Stream<Map<String, PeerKey>> watchPeers() async* {
    yield await peers();
    await for (final _ in _changes.stream) {
      yield await peers();
    }
  }
}

final pgpKeyStoreProvider = Provider<PgpKeyStore>(
  (ref) => VaultPgpKeyStore(ref),
);

final ownKeysProvider = StreamProvider<List<PgpKeyPair>>(
  (ref) => ref.watch(pgpKeyStoreProvider).watchOwn(),
);

final peerKeysProvider = StreamProvider<Map<String, PeerKey>>(
  (ref) => ref.watch(pgpKeyStoreProvider).watchPeers(),
);

/// Runs slow work (key making, encrypting, opening) off the screen's
/// thread. Widget tests run it in place: their fake clock can't wait for
/// another isolate.
typedef OffThread = Future<R> Function<R>(FutureOr<R> Function() task);

final offThreadProvider = Provider<OffThread>((ref) => Isolate.run);

final pgpKeysProvider = Provider<PgpKeys>((ref) => PgpKeys(ref));

/// Keys, and opening encrypted mail with them.
class PgpKeys {
  PgpKeys(this._ref);
  final Ref _ref;

  OffThread get _run => _ref.read(offThreadProvider);
  PgpKeyStore get _keys => _ref.read(pgpKeyStoreProvider);

  /// Addresses with no key in their directory, and when that was found;
  /// not asked again for a day.
  final _noWkd = <String, DateTime>{};
  final _making = <String, Future<PgpKeyPair>>{};

  Future<List<PgpKeyPair>> own() => _keys.own();

  Future<Map<String, PeerKey>> peers() => _keys.peers();

  Future<PgpKeyPair?> ownFor(String email) async {
    final e = email.toLowerCase();
    return (await own()).where((k) => k.email == e).firstOrNull;
  }

  /// The key pair of [account]'s address, made the first time it is
  /// needed.
  Future<PgpKeyPair> ensureOwn(MailAccount account) async {
    final email = account.email.toLowerCase();
    if (await ownFor(email) case final k?) return k;
    return _making[email] ??= () async {
      try {
        final name = account.displayName;
        final passphrase = base64UrlEncode(Kdf.randomBytes(24));
        final now = clock.now();
        // Pure Dart and slow: off the screen's thread.
        final pair = await _run(
          () => generatePgpKey(
            email: email,
            name: name,
            passphrase: passphrase,
            now: now,
          ),
        );
        await _keys.saveOwn(pair);
        return pair;
      } finally {
        unawaited(Future(() => _making.remove(email)));
      }
    }();
  }

  /// The Autocrypt header that offers [pair] in mail from it.
  static String autocryptOf(PgpKeyPair pair) => AutocryptHeader(
    addr: pair.email,
    keydata: publicKeyBytes(pair.publicKey),
    mutual: true,
  ).format();

  /// Keeps the key [header] carries, when it is [sender]'s own and newer
  /// than the one known.
  Future<void> learnAutocrypt(
    String sender,
    String? header, {
    DateTime? date,
  }) async {
    final parsed = AutocryptHeader.parse(header);
    final email = sender.toLowerCase();
    if (parsed == null || parsed.addr != email) return;
    if (await ownFor(email) != null) return;
    final seen = date ?? clock.now();
    final known = (await peers())[email];
    if (known != null && known.source == PeerKeySource.manual) return;
    if (known != null && known.updated.isAfter(seen)) return;
    final armored = armorPublicKey(parsed.keydata);
    if (armored == null) return;
    final info = describePublicKey(armored);
    if (info == null) return;
    if (known != null &&
        known.fingerprint == info.fingerprint &&
        known.mutual == parsed.mutual &&
        known.source == PeerKeySource.autocrypt) {
      return;
    }
    await _keys.savePeer(
      PeerKey(
        email: email,
        publicKey: armored,
        fingerprint: info.fingerprint,
        source: PeerKeySource.autocrypt,
        updated: seen,
        mutual: parsed.mutual,
      ),
    );
  }

  /// The public key to encrypt to [email]: the user's own, one learned,
  /// or (with [lookup]) one from the address's Web Key Directory.
  Future<String?> keyFor(String email, {bool lookup = true}) async {
    final e = email.toLowerCase();
    if (await ownFor(e) case final k?) return k.publicKey;
    if ((await peers())[e] case final k?) return k.publicKey;
    if (!lookup) return null;
    final missed = _noWkd[e];
    if (missed != null &&
        clock.now().difference(missed) < const Duration(days: 1)) {
      return null;
    }
    final bytes = await _ref.read(wkdLookupProvider)(e);
    final armored = bytes == null ? null : armorPublicKey(bytes);
    final info = armored == null ? null : describePublicKey(armored);
    // A directory key must be for this address.
    if (armored == null || info == null || !info.emails.contains(e)) {
      _noWkd[e] = clock.now();
      return null;
    }
    await _keys.savePeer(
      PeerKey(
        email: e,
        publicKey: armored,
        fingerprint: info.fingerprint,
        source: PeerKeySource.wkd,
        updated: clock.now(),
        mutual: true,
      ),
    );
    return armored;
  }

  /// Encrypts [message] to [recipients] (armored keys; the sender's own
  /// is added, so Sent stays readable) and signs it with [sender].
  Future<OutgoingMessage> encrypt(
    OutgoingMessage message, {
    required List<String> recipients,
    required PgpKeyPair sender,
  }) async {
    final armored = await _run(
      () => pgpEncrypt(
        pgpInnerMime(message),
        recipients: [...recipients, sender.publicKey],
        signer: sender,
      ),
    );
    return message.withPgp(pgp: armored);
  }

  Future<void> forget(String email) => _keys.deletePeer(email);

  /// Adds a key the user pasted; null when it is not a key.
  Future<PeerKey?> addManual(String armored) async {
    final info = describePublicKey(armored);
    if (info == null || info.emails.isEmpty) return null;
    final key = PeerKey(
      email: info.emails.first,
      publicKey: armored.trim(),
      fingerprint: info.fingerprint,
      source: PeerKeySource.manual,
      updated: clock.now(),
    );
    await _keys.savePeer(key);
    return key;
  }

  /// [body] with its sender's key learned and, when it came encrypted,
  /// opened with the user's keys. Unchanged when no key opens it.
  Future<MessageBody> open(MessageBody body, {DateTime? date}) async {
    if (body.sender case final sender?) {
      if (body.autocrypt != null) {
        try {
          await learnAutocrypt(sender, body.autocrypt, date: date);
        } on Object {
          // A bad header only means no key learned.
        }
      }
    }
    final armored = body.pgp;
    if (armored == null || body.decrypted) return body;
    final keys = await own();
    if (keys.isEmpty) return body;
    final senderKey = body.sender == null
        ? null
        : await keyFor(body.sender!, lookup: false);
    final auth = body.auth;
    final autocrypt = body.autocrypt;
    final sender = body.sender;
    try {
      // Decrypting and reading the inside take a moment: off the screen's
      // thread.
      return await _run(() {
        final opened = pgpDecrypt(
          armored,
          keys: keys,
          senderKeys: [?senderKey],
        );
        return openedBodyOf(
          opened.content,
          signature: opened.signature,
          auth: auth,
          autocrypt: autocrypt,
          sender: sender,
        );
      });
    } on Object {
      return body;
    }
  }
}
