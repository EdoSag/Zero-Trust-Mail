# Changes to dart_pg 2.1.0 for Zero-Trust Mail

This is dart_pg 2.1.0 (BSD-3-Clause, see LICENSE) from pub.dev, with the
fixes below. Without them, about 1 key in 32 could not open mail sent to it,
and about 1 signature in 128 failed to check, here and in other apps.

The `example/` and `test/` folders were left out.

- `common/extensions.dart`: new `BigInt.toFixedBytes(length)`, which gives
  big-endian bytes left-padded to a fixed length.
- `packet/key/ecdh_secret_material.dart` and
  `packet/key/ecdh_session_key_cryptor.dart`:
  - A Curve25519 secret is padded to 32 bytes before it is reversed.
  - The ECDH shared secret on NIST and Brainpool curves is padded to the
    field size, as RFC 6637 requires.
- `packet/key/eddsa_legacy_secret_material.dart`:
  - The Ed25519 seed is padded to 32 bytes before signing.
  - Signatures write r and s as proper MPIs, with leading zero bytes
    dropped and their real bit length.
- `packet/key/eddsa_legacy_public_material.dart`: verifying steps over r by
  its declared length, and pads r and s to 32 bytes.
