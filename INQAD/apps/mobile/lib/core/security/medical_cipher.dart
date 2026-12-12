import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Thrown when data cannot be decrypted: wrong key, tampered or truncated
/// data, wrong context, or an unknown format. The message never contains data.
class MedicalDecryptionException implements Exception {
  const MedicalDecryptionException(this.message);
  final String message;

  @override
  String toString() => 'MedicalDecryptionException: $message';
}

/// AES-256-GCM with a random 96-bit nonce per message.
///
/// Output layout: `[format version (1 byte)] [nonce (12)] [ciphertext] [tag (16)]`.
/// [aad] (associated data) is authenticated but not stored: pass a value that
/// identifies where the blob belongs so it cannot be moved to another record.
class MedicalCipher {
  MedicalCipher({AesGcm? algorithm})
      : _algorithm = algorithm ?? AesGcm.with256bits();

  static const int formatVersion = 1;
  static const int nonceLength = 12;
  static const int macLength = 16;

  final AesGcm _algorithm;

  Future<Uint8List> encrypt(
    Uint8List plaintext, {
    required Uint8List key,
    required List<int> aad,
  }) async {
    final box = await _algorithm.encrypt(
      plaintext,
      secretKey: SecretKey(key),
      aad: aad,
    );
    return Uint8List.fromList([formatVersion, ...box.concatenation()]);
  }

  Future<Uint8List> decrypt(
    Uint8List data, {
    required Uint8List key,
    required List<int> aad,
  }) async {
    if (data.length < 1 + nonceLength + macLength) {
      throw const MedicalDecryptionException('Encrypted data is too short.');
    }
    if (data[0] != formatVersion) {
      throw const MedicalDecryptionException('Unknown encryption format.');
    }
    try {
      final box = SecretBox.fromConcatenation(
        data.sublist(1),
        nonceLength: nonceLength,
        macLength: macLength,
      );
      final clear = await _algorithm.decrypt(
        box,
        secretKey: SecretKey(key),
        aad: aad,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const MedicalDecryptionException(
          'Wrong key, wrong record, or data was modified.');
    } on ArgumentError {
      throw const MedicalDecryptionException('Invalid key or data.');
    }
  }
}
