import 'dart:convert';
import 'dart:typed_data';

import 'package:connected_relief/core/security/medical_cipher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cipher = MedicalCipher();
  final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
  final otherKey = Uint8List.fromList(List<int>.generate(32, (i) => 100 + i));
  final aad = utf8.encode('record-1');
  final clear = Uint8List.fromList(utf8.encode('Blood O+, Penicillin allergy'));

  test('round trip returns the original bytes', () async {
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    expect(await cipher.decrypt(blob, key: key, aad: aad), clear);
  });

  test('blob has version byte, nonce and tag and hides the plaintext',
      () async {
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    expect(blob[0], MedicalCipher.formatVersion);
    expect(blob.length,
        1 + MedicalCipher.nonceLength + clear.length + MedicalCipher.macLength);
    expect(latin1.decode(blob).contains('Penicillin'), isFalse);
  });

  test('the same input encrypts differently each time (random nonce)',
      () async {
    final a = await cipher.encrypt(clear, key: key, aad: aad);
    final b = await cipher.encrypt(clear, key: key, aad: aad);
    expect(a, isNot(equals(b)));
  });

  test('wrong key is rejected', () async {
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    await expectLater(cipher.decrypt(blob, key: otherKey, aad: aad),
        throwsA(isA<MedicalDecryptionException>()));
  });

  test('wrong associated data is rejected', () async {
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    await expectLater(
        cipher.decrypt(blob, key: key, aad: utf8.encode('record-2')),
        throwsA(isA<MedicalDecryptionException>()));
  });

  test('a modified byte is detected', () async {
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    blob[blob.length ~/ 2] ^= 0x01;
    await expectLater(cipher.decrypt(blob, key: key, aad: aad),
        throwsA(isA<MedicalDecryptionException>()));
  });

  test('too-short and unknown-version data are rejected', () async {
    await expectLater(
        cipher.decrypt(Uint8List(5), key: key, aad: aad),
        throwsA(isA<MedicalDecryptionException>()));
    final blob = await cipher.encrypt(clear, key: key, aad: aad);
    blob[0] = 99;
    await expectLater(cipher.decrypt(blob, key: key, aad: aad),
        throwsA(isA<MedicalDecryptionException>()));
  });

  test('exception text never contains the data', () {
    expect(const MedicalDecryptionException('x').toString(),
        isNot(contains('Penicillin')));
  });
}
