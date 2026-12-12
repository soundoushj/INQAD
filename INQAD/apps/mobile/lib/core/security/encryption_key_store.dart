import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Holds the 256-bit key that encrypts medical data.
abstract class EncryptionKeyStore {
  /// Returns the key, creating and persisting a new one on first use.
  Future<Uint8List> getOrCreateKey();

  /// Deletes the key. Anything encrypted with it becomes unreadable forever.
  Future<void> deleteKey();
}

/// Keeps the key in `flutter_secure_storage` (Android Keystore backed).
class SecureEncryptionKeyStore implements EncryptionKeyStore {
  SecureEncryptionKeyStore({FlutterSecureStorage? storage, Random? random})
      : _storage = storage ?? const FlutterSecureStorage(),
        _random = random ?? Random.secure();

  static const String storageKey = 'connected_relief.medical_key.v1';
  static const int keyLength = 32; // AES-256

  final FlutterSecureStorage _storage;
  final Random _random;
  Future<Uint8List>? _pending;

  @override
  Future<Uint8List> getOrCreateKey() async {
    // Share one in-flight load so two callers can never create two keys.
    final future = _pending ??= _load();
    try {
      return await future;
    } catch (_) {
      if (identical(_pending, future)) _pending = null; // allow a retry
      rethrow;
    }
  }

  Future<Uint8List> _load() async {
    // A read error is NOT treated as "no key": overwriting a key that is
    // merely temporarily unreadable would destroy the user's data.
    final stored = await _storage.read(key: storageKey);
    final existing = _decode(stored);
    if (existing != null) return existing;

    // Missing (first run) or malformed (unusable anyway): create a new key.
    final key = Uint8List.fromList(
        List<int>.generate(keyLength, (_) => _random.nextInt(256)));
    await _storage.write(key: storageKey, value: base64Encode(key));
    return key;
  }

  Uint8List? _decode(String? value) {
    if (value == null) return null;
    try {
      final bytes = base64Decode(value);
      return bytes.length == keyLength ? Uint8List.fromList(bytes) : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> deleteKey() async {
    _pending = null;
    await _storage.delete(key: storageKey);
  }
}
