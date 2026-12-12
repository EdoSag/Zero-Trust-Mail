import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_pg/dart_pg.dart';

import '../protocol/mail_backend.dart';

/// An OpenPGP key pair of one mail address: Ed25519 to sign, Curve25519
/// to receive, the kind every mail app reads (RFC 4880 v4 keys).
class PgpKeyPair {
  const PgpKeyPair({
    required this.email,
    required this.fingerprint,
    required this.publicKey,
    required this.privateKey,
    required this.passphrase,
    required this.created,
  });

  final String email;

  /// Upper-case hex.
  final String fingerprint;

  /// Armored.
  final String publicKey;

  /// Armored, locked with [passphrase]. Both are kept together in the
  /// end-to-end encrypted vault; the lock only matters to other apps the
  /// key is exported to.
  final String privateKey;
  final String passphrase;
  final DateTime created;

  Map<String, Object?> toJson() => {
    'email': email,
    'fpr': fingerprint,
    'pub': publicKey,
    'sec': privateKey,
    'pass': passphrase,
    'created': created.toUtc().toIso8601String(),
  };

  static PgpKeyPair? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final email = json['email'], fpr = json['fpr'];
    final pub = json['pub'], sec = json['sec'], pass = json['pass'];
    if (email is! String || fpr is! String || pub is! String) return null;
    if (sec is! String || pass is! String) return null;
    return PgpKeyPair(
      email: email,
      fingerprint: fpr,
      publicKey: pub,
      privateKey: sec,
      passphrase: pass,
      created: DateTime.tryParse('${json['created']}') ?? DateTime.utc(2026),
    );
  }
}

/// Without the library's Version and Comment lines: they say nothing
/// useful and tell which app wrote the mail.
String _plainArmor(String armored) => armored
    .split('\n')
    .where((l) => !l.startsWith('Version: ') && !l.startsWith('Comment: '))
    .join('\n');

/// Armor as mail delivers it (CRLF lines, text around the block) made
/// readable to the library.
String _cleanArmor(String text) {
  final unix = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final block = RegExp(
    r'-----BEGIN PGP [A-Z ]+-----[\s\S]*?-----END PGP [A-Z ]+-----',
  ).firstMatch(unix);
  return (block?[0] ?? unix.trim());
}

String _hex(Uint8List bytes) => [
  for (final b in bytes) b.toRadixString(16).padLeft(2, '0'),
].join().toUpperCase();

/// A new key pair for [email]. Pure Dart; a few hundred milliseconds, so
/// call it off the screen's thread.
PgpKeyPair generatePgpKey({
  required String email,
  required String name,
  required String passphrase,
  DateTime? now,
}) {
  final userId = name.trim().isEmpty ? '<$email>' : '${name.trim()} <$email>';
  final key = OpenPGP.generateKey(
    [userId],
    passphrase,
    type: KeyType.ecc,
    curve: Ecc.ed25519,
    time: now,
  );
  return PgpKeyPair(
    email: email.toLowerCase(),
    fingerprint: _hex(key.fingerprint),
    publicKey: _plainArmor(key.publicKey.armor()),
    privateKey: _plainArmor(key.armor()),
    passphrase: passphrase,
    created: key.creationTime,
  );
}

/// What a public key says about itself; null when [armored] is no key.
({String fingerprint, List<String> emails})? describePublicKey(String armored) {
  try {
    final key = OpenPGP.readPublicKey(_cleanArmor(armored));
    return (
      fingerprint: _hex(key.fingerprint),
      emails: [
        for (final u in key.users)
          if (_emailIn(u.userID) case final e?) e,
      ],
    );
  } on Object {
    return null;
  }
}

String? _emailIn(String userId) {
  final m =
      RegExp(r'<([^<>\s]+@[^<>\s]+)>').firstMatch(userId) ??
      RegExp(r'^([^<>\s]+@[^<>\s]+)$').firstMatch(userId.trim());
  return m?[1]?.toLowerCase();
}

/// [bytes], an unarmored public key (Autocrypt `keydata`, WKD), armored;
/// null when it is no usable key.
String? armorPublicKey(Uint8List bytes) {
  try {
    final key = PublicKey(PacketList.decode(bytes));
    if (key.getEncryptionKeyPacket() == null) return null;
    return _plainArmor(key.armor());
  } on Object {
    return null;
  }
}

/// The unarmored bytes of [armored], for an Autocrypt header.
Uint8List publicKeyBytes(String armored) =>
    OpenPGP.readPublicKey(armored).publicKey.packetList.encode();

/// [content] encrypted to [recipients] (armored public keys) and signed
/// with [signer]; armored.
String pgpEncrypt(
  String content, {
  required List<String> recipients,
  required PgpKeyPair signer,
}) {
  final signing = OpenPGP.decryptPrivateKey(
    signer.privateKey,
    signer.passphrase,
  );
  final message = OpenPGP.encryptBinaryData(
    Uint8List.fromList(utf8.encode(content)),
    encryptionKeys: [for (final r in recipients) OpenPGP.readPublicKey(r)],
    signingKeys: [signing],
  );
  return _plainArmor(message.armor());
}

/// The content of an encrypted message, and what its signature says.
class PgpOpened {
  const PgpOpened(this.content, this.signature);
  final String content;
  final PgpSignature signature;
}

/// Opens [armored] with whichever of [keys] it was sent to, and checks its
/// signature against [senderKeys]. Throws when none of [keys] opens it.
PgpOpened pgpDecrypt(
  String armored, {
  required List<PgpKeyPair> keys,
  List<String> senderKeys = const [],
}) {
  final message = OpenPGP.decrypt(
    _cleanArmor(armored),
    decryptionKeys: [
      for (final k in keys)
        OpenPGP.decryptPrivateKey(k.privateKey, k.passphrase),
    ],
  );
  final content = utf8.decode(message.literalData.binary, allowMalformed: true);
  final hasSignature =
      message is LiteralMessage && message.signature.packets.isNotEmpty;
  if (!hasSignature) return PgpOpened(content, PgpSignature.none);
  if (senderKeys.isEmpty) return PgpOpened(content, PgpSignature.unknownKey);
  try {
    final results = message.verify([
      for (final k in senderKeys) OpenPGP.readPublicKey(k),
    ]).toList();
    if (results.any((v) => v.isVerified)) {
      return PgpOpened(content, PgpSignature.verified);
    }
    final known = results.any((v) => v.verificationError.isEmpty);
    return PgpOpened(
      content,
      known ? PgpSignature.bad : PgpSignature.unknownKey,
    );
  } on Object {
    return PgpOpened(content, PgpSignature.unknownKey);
  }
}
