import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';

// AT-06 sub-step 6 Phase 6B (owner-approved 2026-12-22, decision D14):
// native/Dart interoperability for the versioned SHA-256 delivery identity
// contract (proposal section 6.1):
//
//   delivery_key = hex(SHA-256("life-saarthi-review-v1" U+0000 source
//                              U+0000 notification_key))
//
// The constants below were computed by the Android platform MessageDigest
// ("SHA-256") via a standalone Java generator run in two separate JVM
// invocations (byte-identical stdout) and are asserted here against the
// pure-Dart Sha256Utils — a genuine cross-implementation interop proof,
// not circular. The same constants are asserted natively in
// ReviewAlertParserFixtures.java (129 checks, two-JVM byte-identical).
//
// Contract properties pinned here: byte-exact UTF-8 canonicalization
// without Unicode normalization, exactly 64 lowercase hex characters,
// determinism across calls (process-recreation determinism is proven on
// the native side by the two-JVM runner comparison), source and key
// scoping, and the section 6.3 extended identity formula for reused keys.
void main() {
  const nul = '\u0000';
  const tag = 'life-saarthi-review-v1';

  String deliveryKey(String source, String key) =>
      Sha256Utils.hexOfString('$tag$nul$source$nul$key');

  // Shared vectors: (source, notification key, platform-computed digest).
  // The Unicode vector is 'key-' + U+20B9 (rupee sign) + '-' + Devanagari
  // 'rupee' (U+0930 U+0941 U+092A U+092F) + '-' + U+1F389 (party popper).
  const vectors = <(String, String, String)>[
    (
      'com.phonepe.app',
      '0|com.phonepe.app|12345|null|1735689600000',
      '96646e7631d782802d1bcead7130faf16c6e711a96a635893df3b372ed3d3ad7',
    ),
    (
      'com.google.android.apps.nbu.paisa.user',
      '0|com.phonepe.app|12345|null|1735689600000',
      '3b048f14c20031bbbb72a5c3e703ac89bbe70279769fcd6cd01c67b48fb3da10',
    ),
    (
      'com.phonepe.app',
      '0|com.phonepe.app|54321|null|1735689600000',
      'c00efb97ac06d28433ffbdf7e6b9699d020ab156ac4bbfb9b590a04edfbbbc4e',
    ),
    (
      'com.sbi.lotusintouch',
      '0|com.sbi.lotusintouch|777|null|1735689600000',
      'cad5f2dbd6bcbe024a06344bb522dd5fec54c19b9a6b35105d5d884b6cbd09b3',
    ),
    (
      'com.phonepe.app',
      'key-\u20B9-\u0930\u0941\u092A\u092F-\u{1F389}',
      '0a1efb6c4d1b7167ee58d5705cc4332080d71cb11e93fb202f2a2b813e042ce8',
    ),
    (
      'com.phonepe.app',
      '',
      'b68eeeda74c10c8e9504dbafd89c2b35b47d8328bf09e6db5894ddf8d8653430',
    ),
  ];

  test('every shared vector matches the platform-computed constant', () {
    for (final (source, key, expected) in vectors) {
      expect(deliveryKey(source, key), expected, reason: '$source / $key');
    }
  });

  test('derived keys are exactly 64 lowercase hex characters', () {
    final format = RegExp(r'^[0-9a-f]{64}$');
    for (final (source, key, _) in vectors) {
      expect(
        deliveryKey(source, key),
        matches(format),
        reason: '$source / $key',
      );
    }
  });

  test('derivation is deterministic across calls', () {
    for (final (source, key, _) in vectors) {
      expect(deliveryKey(source, key), deliveryKey(source, key));
    }
  });

  test('identity is source-scoped, key-scoped and pairwise distinct', () {
    final digests = {
      for (final (source, key, _) in vectors) deliveryKey(source, key),
    };
    expect(digests, hasLength(vectors.length));
    // The same key string under two publishers differs (source-scoped).
    expect(
      deliveryKey(vectors[0].$1, vectors[0].$2),
      isNot(deliveryKey(vectors[1].$1, vectors[0].$2)),
    );
    // The same publisher under two keys differs (key-scoped).
    expect(
      deliveryKey(vectors[0].$1, vectors[0].$2),
      isNot(deliveryKey(vectors[0].$1, vectors[2].$2)),
    );
  });

  test('raw notification keys never appear in derived keys', () {
    for (final (source, key, _) in vectors) {
      if (key.isEmpty) continue;
      expect(deliveryKey(source, key), isNot(contains(key)));
    }
  });

  test(
    'UTF-8 canonicalization is byte-exact without Unicode normalization',
    () {
      // The rupee sign is three UTF-8 bytes; the platform digest above was
      // computed over exactly these bytes.
      expect(utf8.encode('\u20B9'), [0xE2, 0x82, 0xB9]);
      // No normalization: the composed and decomposed forms of the same
      // visual character are different byte sequences and yield different
      // identities.
      const composed = '\u00E9';
      const decomposed = 'e\u0301';
      expect(utf8.encode(composed), isNot(utf8.encode(decomposed)));
      expect(
        deliveryKey('com.phonepe.app', composed),
        isNot(deliveryKey('com.phonepe.app', decomposed)),
      );
    },
  );

  test('NUL-separated canonicalization stays deterministic for odd keys', () {
    // The approved contract fixes the NUL separator. Platform notification
    // keys do not carry NUL in practice; a key that did remains a pure,
    // deterministic function of its exact bytes (no partial-identity
    // derivation, no crash).
    const oddKey = 'a${nul}b';
    expect(
      deliveryKey('com.phonepe.app', oddKey),
      deliveryKey('com.phonepe.app', oddKey),
    );
    expect(
      deliveryKey('com.phonepe.app', oddKey),
      isNot(deliveryKey('com.phonepe.app', 'a')),
    );
  });

  test(
    'the extended identity for a reused key matches the shared constant',
    () {
      // Section 6.3 formula as implemented by ReviewInboxRepository
      // _reusedKeyOf: hex(SHA-256(delivery_key U+0000 fingerprint)). The
      // constant is the platform MessageDigest over the same UTF-8 bytes
      // (both operands are lowercase hex ASCII), pinning the Dart-side
      // formula for interop.
      const fingerprint =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final deliveryKey = vectors[0].$3;
      final extended = Sha256Utils.hexOfString('$deliveryKey$nul$fingerprint');
      expect(
        extended,
        '09342b55b13837a41ccc0f806d6258a8887291a99688bcbea6bf228cd3d54029',
      );
      // Deterministic, and sensitive to the fingerprint: a changed content
      // identity under a reused key yields a different extended identity.
      expect(extended, Sha256Utils.hexOfString('$deliveryKey$nul$fingerprint'));
      expect(
        extended,
        isNot(
          Sha256Utils.hexOfString(
            '$deliveryKey$nul${fingerprint.replaceFirst('0', '1')}',
          ),
        ),
      );
    },
  );
}
