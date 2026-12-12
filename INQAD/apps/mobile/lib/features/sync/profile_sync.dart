import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/network/api_client.dart';
import '../contacts/domain/contacts_repository.dart';
import '../profile/domain/profile_repository.dart';
import '../registration/domain/registration_models.dart';

/// Remembers what was last uploaded (a SHA-256 of the snapshot, never data).
abstract class SyncStateStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecureSyncStateStore implements SyncStateStore {
  SecureSyncStateStore([FlutterSecureStorage? storage])
      : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  static const _prefix = 'connected_relief.sync.';

  @override
  Future<String?> read(String key) => _s.read(key: '$_prefix$key');
  @override
  Future<void> write(String key, String value) =>
      _s.write(key: '$_prefix$key', value: value);
}

class MemorySyncStateStore implements SyncStateStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// Uploads the registration saved on this phone (profile, family members,
/// medical record, emergency contacts) to the INQAD server, so the APC sees
/// the beneficiary. The phone is the source of truth for its own user: the
/// server copy is overwritten when the local data changed since the last
/// successful upload. Medical data goes only to `/medical/me` (owner-only,
/// encrypted at rest on the server); it is never queued or logged.
class ProfileSync {
  ProfileSync({
    required ProfileRepository profiles,
    required ContactsRepository contacts,
    required ApiClient api,
    required SyncStateStore state,
  })  : _profiles = profiles,
        _contacts = contacts,
        _api = api,
        _state = state;

  final ProfileRepository _profiles;
  final ContactsRepository _contacts;
  final ApiClient _api;
  final SyncStateStore _state;

  static const _hashKey = 'profile_hash.v1';

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Free text -> list items for the server (comma / semicolon / new line).
  static List<String> items(String text) => [
        for (final part in text.split(RegExp(r'[,;\n]+')))
          if (part.trim().isNotEmpty)
            part.trim().length > 120
                ? part.trim().substring(0, 120)
                : part.trim(),
      ].take(50).toList();

  static Map<String, Object?> profileBody(RegistrationDraft d) {
    final p = d.personal, f = d.family;
    return {
      if (p.fullName.trim().length >= 2) 'full_name': p.fullName.trim(),
      if (p.dateOfBirth != null) 'birth_date': _date(p.dateOfBirth!),
      if (p.gender != null) 'gender': p.gender!.name,
      if (p.wilaya.trim().isNotEmpty) 'wilaya': p.wilaya.trim(),
      if (p.commune.trim().isNotEmpty) 'commune': p.commune.trim(),
      'family_count': f.membersCount,
      'household': 'Children: ${f.childrenCount} · Elderly: ${f.elderlyCount}'
          ' · Disabilities: ${f.disabilitiesCount}',
    };
  }

  static Map<String, Object?> memberBody(FamilyMember m) => {
        'id': m.id,
        'full_name': m.name.trim(),
        'relationship': m.relationship.name,
        'notes': ['Age ${m.age}', if (m.note.trim().isNotEmpty) m.note.trim()]
            .join(' · '),
      };

  static Map<String, Object?> medicalBody(MedicalInfo m) => {
        'blood_type': m.bloodType?.label,
        'allergies': items(m.allergies),
        'conditions': items(m.conditions),
        'medications': items(m.medications),
        'disabilities': items(m.specialNeeds),
      };

  static Map<String, Object?> contactBody(EmergencyContact c) => {
        'id': c.id,
        'name': c.name,
        'phone': c.phone,
        'relationship': c.relationship.isEmpty ? null : c.relationship,
      };

  /// True when the server copy was updated (or already current); false when
  /// there is no saved registration yet. Throws [ApiOffline]/[ApiException].
  Future<bool> push({bool force = false}) async {
    final draft = await _profiles.load();
    if (draft == null) return false;
    final contacts = await _contacts.list();
    final snapshot = jsonEncode({
      'p': profileBody(draft),
      'f': [for (final m in draft.family.members) memberBody(m)],
      'm': medicalBody(draft.medical),
      'c': [for (final c in contacts) contactBody(c)],
    });
    final hash = base64Encode(
        (await Sha256().hash(utf8.encode(snapshot))).bytes);
    if (!force && await _state.read(_hashKey) == hash) return true;

    await _api.patch('/profile', profileBody(draft));
    await _mirror('/family', [for (final m in draft.family.members) memberBody(m)]);
    if (draft.medical.hasContent) {
      await _api.put('/medical/me', medicalBody(draft.medical));
    } else {
      await _api.delete('/medical/me');
    }
    await _mirror('/contacts', [for (final c in contacts) contactBody(c)]);
    await _state.write(_hashKey, hash);
    return true;
  }

  /// Makes the server list at [path] equal to [local] (matched by id).
  Future<void> _mirror(String path, List<Map<String, Object?>> local) async {
    final remote = {
      for (final r in (await _api.get(path)).list.cast<Map<String, dynamic>>())
        if (r['deleted'] != true) r['id'] as String: r,
    };
    final keep = <String>{};
    for (final item in local) {
      final id = item['id']! as String;
      keep.add(id);
      final body = {...item}..remove('id');
      if (remote.containsKey(id)) {
        await _api.patch('$path/$id', body);
      } else {
        try {
          await _api.post(path, item);
        } on ApiException catch (e) {
          // Same person / phone already on the server under another id.
          if (e.status != 409) rethrow;
        }
      }
    }
    for (final id in remote.keys.where((id) => !keep.contains(id))) {
      final r = remote[id]!;
      // A same-person duplicate created by POST returns the existing row.
      final dupe = local.any((l) =>
          (l['phone'] != null && l['phone'] == r['phone']) ||
          (l['full_name'] != null &&
              l['full_name'] == r['full_name'] &&
              l['relationship'] == r['relationship']));
      if (!dupe) await _api.delete('$path/$id');
    }
  }
}
