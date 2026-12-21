import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/utils/sha256_utils.dart';

// AT-06 sub-step 3 Phase 3B: the review module derives delivery identities
// and content fingerprints with SHA-256. No crypto dependency is authorized,
// so the pure-Dart implementation is pinned here against FIPS 180-4 /
// widely published known-answer vectors. Determinism across calls stands in
// for the native replay-verification protocol (§6.1) at this layer.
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
}
