/// Copyright 2024-present by Dart Privacy Guard project. All rights reserved.
/// For the full copyright and license information, please view the LICENSE
/// file that was distributed with this source code.

library;

import 'dart:typed_data';

import 'package:pinenacl/ed25519.dart' as nacl;
import 'package:pinenacl/tweetnacl.dart';

import '../../common/helpers.dart';
import '../../enum/ecc.dart';
import '../../enum/hash_algorithm.dart';
import '../../type/signing_key_material.dart';
import 'eddsa_legacy_public_material.dart';

/// EdDSA legacy secret key material
/// Author Nguyen Van Nguyen <nguyennv1981@gmail.com>
final class EdDSALegacySecretMaterial implements SigningKeyMaterialInterface {
  /// Ed's seed parameter
  final BigInt seed;

  @override
  final EdDSALegacyPublicMaterial publicMaterial;

  EdDSALegacySecretMaterial(this.seed, this.publicMaterial);

  factory EdDSALegacySecretMaterial.fromBytes(
    final Uint8List bytes,
    final EdDSALegacyPublicMaterial publicMaterial,
  ) =>
      EdDSALegacySecretMaterial(
        Helper.readMPI(bytes),
        publicMaterial,
      );

  factory EdDSALegacySecretMaterial.generate() {
    final seed = Helper.randomBytes(TweetNaCl.seedSize);
    return EdDSALegacySecretMaterial(
      seed.toUnsignedBigInt(),
      EdDSALegacyPublicMaterial(
          Ecc.ed25519.asn1Oid,
          Uint8List.fromList([
            0x40,
            ...nacl.SigningKey.fromSeed(seed).verifyKey.asTypedList,
          ]).toUnsignedBigInt()),
    );
  }

  @override
  get isValid {
    final signingKey = nacl.SigningKey.fromSeed(
      seed.toFixedBytes(32),
    );
    final dG = Uint8List.fromList([
      0x40,
      ...signingKey.verifyKey.asTypedList,
    ]);
    return publicMaterial.q.compareTo(dG.toUnsignedBigInt()) == 0;
  }

  @override
  get keyStrength => publicMaterial.keyStrength;

  @override
  sign(Uint8List message, HashAlgorithm hash) {
    final signed = nacl.SigningKey.fromSeed(
      seed.toFixedBytes(32),
    ).sign(
      Helper.hashDigest(message, hash),
    );
    // Zero-Trust patch: r and s as proper MPIs (leading zero bytes left
    // out, their real bit length), as RFC 4880 and other apps expect.
    const half = nacl.SignedMessage.signatureLength ~/ 2;
    return Uint8List.fromList([
      ..._mpi(signed.signature.sublist(0, half)),
      ..._mpi(signed.signature.sublist(half)),
    ]);
  }

  static List<int> _mpi(final List<int> bytes) {
    var start = 0;
    while (start < bytes.length - 1 && bytes[start] == 0) {
      start++;
    }
    final value = bytes.sublist(start);
    final first = value.first;
    final bits = (value.length - 1) * 8 + (first == 0 ? 0 : first.bitLength);
    return [...bits.pack16(), ...value];
  }

  @override
  get toBytes => Uint8List.fromList([
        ...seed.bitLength.pack16(),
        ...seed.toUnsignedBytes(),
      ]);
}
