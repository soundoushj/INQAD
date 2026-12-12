import 'package:sqflite/sqflite.dart';

import '../../../core/storage/db_schema.dart';
import '../../../core/utils/id_generator.dart';
import '../../medical/data/encrypted_medical_store.dart';
import '../../registration/domain/registration_models.dart';
import '../domain/profile_repository.dart';

/// SQLite implementation. Personal info and family members are plain columns
/// (not medical); medical data goes through [EncryptedMedicalStore] and is
/// only ever written as ciphertext.
class LocalProfileRepository implements ProfileRepository {
  LocalProfileRepository({
    required Database db,
    required EncryptedMedicalStore medicalStore,
    IdGenerator? ids,
    DateTime Function()? clock,
  })  : _db = db,
        _medical = medicalStore,
        _ids = ids ?? IdGenerator(),
        _clock = clock ?? DateTime.now;

  final Database _db;
  final EncryptedMedicalStore _medical;
  final IdGenerator _ids;
  final DateTime Function() _clock;

  static String _dateToDb(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  Future<void> saveRegistration(RegistrationDraft draft) async {
    final p = draft.personal;
    final dob = p.dateOfBirth;
    final gender = p.gender;
    if (dob == null ||
        gender == null ||
        p.fullName.trim().isEmpty ||
        p.nationality.trim().isEmpty ||
        p.phone.isEmpty) {
      throw ArgumentError('Registration is incomplete.');
    }
    final now = _clock().toUtc().millisecondsSinceEpoch;

    // One transaction for profile + family + encrypted medical data. If any
    // step throws (including encryption), sqflite rolls everything back, so
    // the previous registration survives untouched.
    await _db.transaction((txn) async {
      final existing = await txn.query(
        DbSchema.profileTable,
        columns: ['id'],
        orderBy: 'created_at ASC',
        limit: 1,
      );
      final isNew = existing.isEmpty;
      final id = isNew ? _ids.newId() : existing.first['id']! as String;

      final values = <String, Object?>{
        'phone': p.phone,
        'full_name': p.fullName.trim(),
        'date_of_birth': _dateToDb(dob),
        'gender': gender.name,
        'nationality': p.nationality.trim(),
        'email': p.email,
        'id_number': p.idNumber,
        'wilaya': p.wilaya.trim(),
        'commune': p.commune.trim(),
        'members_count': draft.family.membersCount,
        'children_count': draft.family.childrenCount,
        'elderly_count': draft.family.elderlyCount,
        'disabilities_count': draft.family.disabilitiesCount,
        'updated_at': now,
      };
      if (isNew) {
        await txn.insert(
            DbSchema.profileTable, {'id': id, ...values, 'created_at': now});
      } else {
        // UPDATE, never "INSERT OR REPLACE": a replace would delete the row
        // and cascade-delete the family and medical data first.
        await txn.update(DbSchema.profileTable, values,
            where: 'id = ?', whereArgs: [id]);
      }

      await txn.delete(DbSchema.familyMembersTable,
          where: 'profile_id = ?', whereArgs: [id]);
      for (final m in draft.family.members) {
        await txn.insert(DbSchema.familyMembersTable, {
          'id': m.id,
          'profile_id': id,
          'name': m.name,
          'relationship': m.relationship.name,
          'age': m.age,
          'note': m.note,
          'created_at': now,
        });
      }

      await _medical.saveWith(txn, id, draft.medical);
    });
  }

  @override
  Future<RegistrationDraft?> load() async {
    final rows = await _db.query(DbSchema.profileTable,
        orderBy: 'created_at ASC', limit: 1);
    if (rows.isEmpty) return null;
    final r = rows.first;
    final id = r['id']! as String;

    final memberRows = await _db.query(DbSchema.familyMembersTable,
        where: 'profile_id = ?', whereArgs: [id], orderBy: 'rowid ASC');
    final members = [
      for (final m in memberRows)
        FamilyMember(
          id: m['id']! as String,
          name: m['name']! as String,
          relationship: Relationship.values.firstWhere(
            (x) => x.name == m['relationship'],
            orElse: () => Relationship.other,
          ),
          age: m['age']! as int,
          note: m['note']! as String,
        ),
    ];

    final medical = await _medical.load(id) ?? const MedicalInfo();

    return RegistrationDraft(
      personal: PersonalInfo(
        fullName: r['full_name']! as String,
        dateOfBirth: DateTime.parse(r['date_of_birth']! as String),
        gender: Gender.values.byName(r['gender']! as String),
        nationality: r['nationality']! as String,
        phone: r['phone']! as String,
        email: r['email']! as String,
        idNumber: r['id_number']! as String,
        wilaya: r['wilaya'] as String? ?? '',
        commune: r['commune'] as String? ?? '',
      ),
      family: FamilyInfo(
        membersCount: r['members_count']! as int,
        childrenCount: r['children_count']! as int,
        elderlyCount: r['elderly_count']! as int,
        disabilitiesCount: r['disabilities_count']! as int,
        members: members,
      ),
      medical: medical,
    );
  }

  @override
  Future<bool> exists() async {
    final rows =
        await _db.query(DbSchema.profileTable, columns: ['id'], limit: 1);
    return rows.isNotEmpty;
  }

  @override
  Future<String?> savedPhone() async {
    final rows =
        await _db.query(DbSchema.profileTable, columns: ['phone'], limit: 1);
    return rows.isEmpty ? null : rows.first['phone'] as String?;
  }

  @override
  Future<void> delete() async {
    await _db.transaction((txn) async {
      // Children first, explicitly: do not depend only on ON DELETE CASCADE.
      await txn.delete(DbSchema.medicalProfileTable);
      await txn.delete(DbSchema.familyMembersTable);
      await txn.delete(DbSchema.profileTable);
    });
  }
}
