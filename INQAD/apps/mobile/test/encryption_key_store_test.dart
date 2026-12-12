import 'package:connected_relief/core/security/encryption_key_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('creates a 32-byte key and stores it', () async {
    final store = SecureEncryptionKeyStore();
    final key = await store.getOrCreateKey();
    expect(key.length, SecureEncryptionKeyStore.keyLength);
    final stored = await const FlutterSecureStorage()
        .read(key: SecureEncryptionKeyStore.storageKey);
    expect(stored, isNotNull);
  });

  test('a new instance reads back the same key', () async {
    final first = await SecureEncryptionKeyStore().getOrCreateKey();
    final second = await SecureEncryptionKeyStore().getOrCreateKey();
    expect(second, first);
  });

  test('concurrent first calls produce one key', () async {
    final store = SecureEncryptionKeyStore();
    final keys = await Future.wait(
        [store.getOrCreateKey(), store.getOrCreateKey(), store.getOrCreateKey()]);
    expect(keys[1], keys[0]);
    expect(keys[2], keys[0]);
  });

  test('deleteKey removes it and the next key is different', () async {
    final store = SecureEncryptionKeyStore();
    final first = await store.getOrCreateKey();
    await store.deleteKey();
    expect(
        await const FlutterSecureStorage()
            .read(key: SecureEncryptionKeyStore.storageKey),
        isNull);
    expect(await store.getOrCreateKey(), isNot(equals(first)));
  });

  test('a malformed stored key is replaced by a valid one', () async {
    FlutterSecureStorage.setMockInitialValues(
        {SecureEncryptionKeyStore.storageKey: 'not-a-valid-key!!'});
    final key = await SecureEncryptionKeyStore().getOrCreateKey();
    expect(key.length, SecureEncryptionKeyStore.keyLength);
  });
}
