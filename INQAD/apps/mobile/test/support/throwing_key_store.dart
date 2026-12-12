import 'dart:typed_data';

import 'package:connected_relief/core/security/encryption_key_store.dart';

/// Test double: the key is unavailable, so encryption fails.
class ThrowingKeyStore implements EncryptionKeyStore {
  @override
  Future<Uint8List> getOrCreateKey() async =>
      throw StateError('key unavailable');

  @override
  Future<void> deleteKey() async {}
}
