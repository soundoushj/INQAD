import 'dart:typed_data';

import 'package:connected_relief/core/security/encryption_key_store.dart';

/// Test double: a fixed key (or a fresh one after [deleteKey]), no platform.
class InMemoryKeyStore implements EncryptionKeyStore {
  InMemoryKeyStore([int fill = 7]) : _fill = fill;

  int _fill;
  Uint8List? _key;

  @override
  Future<Uint8List> getOrCreateKey() async =>
      _key ??= Uint8List.fromList(List<int>.filled(32, _fill));

  @override
  Future<void> deleteKey() async {
    _key = null;
    _fill += 1; // the next key differs from the deleted one
  }
}
