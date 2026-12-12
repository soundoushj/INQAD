import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/emergency_message.dart';
import 'rescue_public_key.dart';

/// Ed25519 signatures, and X25519 + HKDF + AES-256-GCM encryption to the
/// rescue phone. Private keys never leave the phone that created them.
class EncryptionService {
  static final _storage = FlutterSecureStorage();
  static final _signer = Ed25519();
  static final _exchange = X25519();
  static final _cipher = AesGcm.with256bits();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _seeds = <String, Future<List<int>>>{};

  static bool get isConfigured => rescueKey.split('.').length == 2;

  /// 32 random bytes in secure storage, created on first use.
  ///
  /// A key is only used once it is persisted: a new seed is written, read
  /// back and compared, so a storage failure can never hand out a key that
  /// changes on the next start (new sender ID, lost rescue identity). Failures
  /// are not cached, so a later call retries. A seed that exists but cannot
  /// be read is never replaced.
  static Future<List<int>> _seed(String name) {
    final cached = _seeds[name];
    if (cached != null) return cached;
    final loading = _loadOrCreateSeed(name);
    _seeds[name] = loading;
    loading.catchError((Object _) {
      _seeds.remove(name);
      return const <int>[];
    });
    return loading;
  }

  static Future<List<int>> _loadOrCreateSeed(String name) async {
    final saved = await _storage.read(key: name);
    if (saved != null) {
      final seed = base64Decode(saved);
      if (seed.length != 32) throw StateError('Stored key $name is invalid');
      return seed;
    }
    final random = Random.secure();
    final seed = List<int>.generate(32, (_) => random.nextInt(256));
    final encoded = base64Encode(seed);
    await _storage.write(key: name, value: encoded);
    if (await _storage.read(key: name) != encoded) {
      throw StateError('Key $name could not be saved');
    }
    return seed;
  }

  /// True only on the phone whose keys match the pinned [rescueKey].
  static Future<bool> isRescuePhone() async =>
      isConfigured && await rescueKeyOfThisPhone() == rescueKey;

  static Future<SimpleKeyPair> _signingKey(String name) async =>
      _signer.newKeyPairFromSeed(await _seed(name));

  static Future<SimpleKeyPair> _rescueEncryptionKey() async =>
      _exchange.newKeyPairFromSeed(await _seed('rescueEncryption'));

  static Future<String> _publicText(SimpleKeyPair pair) async =>
      base64Encode((await pair.extractPublicKey()).bytes);

  /// The sender ID is this phone's public signing key.
  static Future<String> deviceId() async =>
      _publicText(await _signingKey('deviceSigning'));

  /// Proves to the INQAD server that this phone holds the private key behind
  /// [deviceId], so its mesh messages are attributed to account [userId].
  static Future<String> signDeviceChallenge(String userId) async {
    final signature = await _signer.sign(utf8.encode('INQAD-DEVICE:$userId'),
        keyPair: await _signingKey('deviceSigning'));
    return base64Encode(signature.bytes);
  }

  /// The rescue phone's receipt for [id], or null on any other phone.
  static Future<String?> receiptIfRescue(String id) async =>
      await isRescuePhone() ? signReceipt(id) : null;

  static Future<String> rescueKeyOfThisPhone() async {
    final encryption = await _publicText(await _rescueEncryptionKey());
    final signing = await _publicText(await _signingKey('rescueSigning'));
    return '$encryption.$signing';
  }

  static List<int> _pinned(int index) {
    if (!isConfigured) throw Exception('Rescue key is not configured');
    return base64Decode(rescueKey.split('.')[index]);
  }

  static Future<SecretKey> _messageKey(SecretKey shared, String id) =>
      _hkdf.deriveKey(
          secretKey: shared, info: utf8.encode('connected-relief:$id'));

  static List<int> _signedBytes(EmergencyMessage m) => utf8.encode(jsonEncode([
        m.id,
        m.senderId,
        m.type.name,
        m.severity.name,
        m.createdAt.millisecondsSinceEpoch,
        m.expiresAt.millisecondsSinceEpoch,
        m.sealed,
      ]));

  /// Encrypts location and needs for the rescue phone, then signs.
  static Future<EmergencyMessage> protect(EmergencyMessage message) async {
    final ephemeral = await _exchange.newKeyPair();
    final key = await _messageKey(
      await _exchange.sharedSecretKey(
        keyPair: ephemeral,
        remotePublicKey:
            SimplePublicKey(_pinned(0), type: KeyPairType.x25519),
      ),
      message.id,
    );
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode({
        'latitude': message.latitude,
        'longitude': message.longitude,
        'needs': [for (final need in message.needs) need.name],
      })),
      secretKey: key,
    );
    final hidden = message.hide(base64Encode([
      ...(await ephemeral.extractPublicKey()).bytes,
      ...box.concatenation(),
    ]));
    final signature = await _signer.sign(_signedBytes(hidden),
        keyPair: await _signingKey('deviceSigning'));
    return hidden.copyWith(signature: base64Encode(signature.bytes));
  }

  /// True if the message is unchanged and signed by its sender ID.
  static Future<bool> verify(EmergencyMessage message) async {
    final signature = message.signature;
    if (signature == null || message.sealed == null) return false;
    try {
      return await _signer.verify(
        _signedBytes(message),
        signature: Signature(
          base64Decode(signature),
          publicKey: SimplePublicKey(base64Decode(message.senderId),
              type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  /// Decrypts the details. Returns null on any phone but the rescue one.
  static Future<EmergencyMessage?> reveal(EmergencyMessage message) async {
    try {
      final bytes = base64Decode(message.sealed!);
      final key = await _messageKey(
        await _exchange.sharedSecretKey(
          keyPair: await _rescueEncryptionKey(),
          remotePublicKey: SimplePublicKey(bytes.sublist(0, 32),
              type: KeyPairType.x25519),
        ),
        message.id,
      );
      final clear = await _cipher.decrypt(
        SecretBox.fromConcatenation(bytes.sublist(32),
            nonceLength: 12, macLength: 16),
        secretKey: key,
      );
      return message.reveal(
          jsonDecode(utf8.decode(clear)) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Proof from the rescue phone that it saved the message.
  static Future<String> signReceipt(String id) async {
    final signature = await _signer.sign(utf8.encode('DELIVERED $id'),
        keyPair: await _signingKey('rescueSigning'));
    return base64Encode(signature.bytes);
  }

  static Future<bool> verifyReceipt(String id, String receipt) async {
    try {
      return await _signer.verify(
        utf8.encode('DELIVERED $id'),
        signature: Signature(
          base64Decode(receipt),
          publicKey:
              SimplePublicKey(_pinned(1), type: KeyPairType.ed25519),
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
