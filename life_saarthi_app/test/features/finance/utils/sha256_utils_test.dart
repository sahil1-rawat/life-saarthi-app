import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';

// AT-06 sub-step 3 Phase 3B: the review module derives delivery identities
// and content fingerprints with SHA-256. No crypto dependency is authorized,
// so the pure-Dart implementation is pinned here against FIPS 180-4 /
// widely published known-answer vectors. Determinism across calls stands in
// for the native replay-verification protocol (§6.1) at this layer.
// Sub-step 3C (owner-directed security review, 2026-12-21) extends the
// pinning with multi-block padding-boundary transitions, long inputs and
// Unicode known-answer vectors, all independently cross-verified against
// the host .NET SHA-256 provider (Get-FileHash). Standard conformance is
// also the native interoperability contract: a platform MessageDigest
// ("SHA-256") over the same UTF-8 bytes must agree byte for byte.
void main() {
  final format = RegExp(r'^[0-9a-f]{64}$');

  test('empty message matches the FIPS 180-4 vector', () {
    expect(
      Sha256Utils.hexOfString(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });

  test('three-byte message matches the FIPS 180-4 vector', () {
    expect(
      Sha256Utils.hexOfString('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('35-byte message matches the published vector', () {
    expect(
      Sha256Utils.hexOfString('The quick brown fox jumps over the lazy dog'),
      // Independently confirmed against the host .NET SHA-256 provider.
      'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592',
    );
  });

  test('56-byte single-block boundary message matches the FIPS vector', () {
    // Exactly 56 bytes: the largest message sharing one block before the
    // length forces a second block.
    const message = 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq';
    expect(message.length, 56);
    expect(
      Sha256Utils.hexOfString(message),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
  });

  test('one million a messages match the FIPS multi-block vector', () {
    // Exercises many blocks and the length-padding boundary; deterministic
    // output also proves no hidden state accumulates between calls.
    expect(
      Sha256Utils.hexOfString('a' * 1000000),
      'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    );
  });

  test('digests are stable across repeated invocations', () {
    for (var i = 0; i < 3; i++) {
      expect(
        Sha256Utils.hexOfString('life-saarthi-review'),
        Sha256Utils.hexOfString('life-saarthi-review'),
      );
    }
    final first = Sha256Utils.hexOfString('stable');
    for (var i = 0; i < 5; i++) {
      expect(Sha256Utils.hexOfString('stable'), first);
    }
  });

  test('digests are lowercase 64-character hex', () {
    for (final message in ['', 'abc', 'x' * 63, 'x' * 64, 'x' * 65]) {
      expect(Sha256Utils.hexOfString(message), matches(format));
    }
  });

  test('distinct inputs produce distinct digests', () {
    final digests = <String>{
      Sha256Utils.hexOfString('source-a'),
      Sha256Utils.hexOfString('source-b'),
      Sha256Utils.hexOfString('paid'),
      Sha256Utils.hexOfString('Paid'),
      Sha256Utils.hexOfString('100'),
      Sha256Utils.hexOfString('1000'),
      // The review identity separators are NUL bytes; adjacent-field
      // concatenations must not collide: without the separator, 'a' + 'bc'
      // and 'ab' + 'c' would both be 'abc'.
      Sha256Utils.hexOfString('ab'),
      Sha256Utils.hexOfString('a\x00bc'),
      Sha256Utils.hexOfString('ab\x00c'),
    };
    expect(digests, hasLength(9));
  });

  test('byte and UTF-8 string paths agree, including multibyte text', () {
    final message = 'राम ₹ 100 \u{1F4B8}';
    expect(
      Sha256Utils.hexOf(utf8.encode(message)),
      Sha256Utils.hexOfString(message),
    );
    expect(
      Sha256Utils.hexOfString(message),
      isNot(Sha256Utils.hexOfString('$message ')),
    );
  });

  test('multi-block padding-boundary messages match host-verified digests', () {
    // Transitions around the 64-byte block boundary: 119 bytes (pads to
    // two blocks), 128 (exactly two), 1000 and 10000 (long inputs). All
    // digests independently confirmed against the host .NET SHA-256
    // provider (Get-FileHash) on 2026-12-21.
    expect(
      Sha256Utils.hexOfString('a' * 119),
      '31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb',
    );
    expect(
      Sha256Utils.hexOfString('a' * 128),
      '6836cf13bac400e9105071cd6af47084dfacad4e5e302c94bfed24e013afb73e',
    );
    expect(
      Sha256Utils.hexOfString('a' * 1000),
      '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
    );
    expect(
      Sha256Utils.hexOfString('a' * 10000),
      '27dd1f61b867b6a0f6e9d8a41c43231de52107e53ae424de8f847b821db4b711',
    );
  });

  test('Unicode messages match host-verified UTF-8 digests', () {
    // The contract is byte-exact: the UTF-8 encoding of the string is
    // hashed as-is. Confirmed against the host .NET SHA-256 provider
    // (Get-FileHash) on 2026-12-21.
    expect(
      Sha256Utils.hexOfString('转账 ₹100'),
      'febacd5ee6d612078eae381b54365c7a9028182e33e8b946902fd4d21e9752de',
    );
    // Precomposed U+00E9, built from code points so the exact byte
    // sequence cannot drift with editor or file normalization.
    final precomposed = String.fromCharCodes([0x63, 0x61, 0x66, 0x00E9]);
    expect(
      Sha256Utils.hexOfString(precomposed),
      '850f7dc43910ff890f8879c0ed26fe697c93a067ad93a7d50f466a7028a9bf4e',
    );
  });

  test('hashing is byte-exact without Unicode normalization', () {
    // Two visually identical strings with different Unicode encodings
    // must produce different digests: identity derivation never merges
    // distinct byte sequences (the fail-safe direction — under-merging
    // is recoverable, silent merging is not). Documented for the
    // sub-step 6 native delivery-key derivation, which must agree on
    // this contract.
    final precomposed = String.fromCharCodes([0x63, 0x61, 0x66, 0x00E9]);
    final decomposed = String.fromCharCodes([0x63, 0x61, 0x66, 0x0065, 0x0301]);
    expect(
      Sha256Utils.hexOfString(precomposed),
      isNot(Sha256Utils.hexOfString(decomposed)),
    );
    expect(Sha256Utils.hexOfString(precomposed), matches(format));
  });
}
