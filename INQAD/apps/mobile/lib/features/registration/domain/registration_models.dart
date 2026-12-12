import '../../../core/utils/id_generator.dart';

enum Gender { female, male }

extension GenderLabel on Gender {
  String get label => switch (this) {
        Gender.female => 'Female',
        Gender.male => 'Male',
      };
}

enum Relationship {
  son,
  daughter,
  mother,
  father,
  brother,
  sister,
  spouse,
  grandparent,
  other
}

extension RelationshipLabel on Relationship {
  String get label => switch (this) {
        Relationship.son => 'Son',
        Relationship.daughter => 'Daughter',
        Relationship.mother => 'Mother',
        Relationship.father => 'Father',
        Relationship.brother => 'Brother',
        Relationship.sister => 'Sister',
        Relationship.spouse => 'Spouse',
        Relationship.grandparent => 'Grandparent',
        Relationship.other => 'Other',
      };
}

enum BloodType { oPos, oNeg, aPos, aNeg, bPos, bNeg, abPos, abNeg }

extension BloodTypeLabel on BloodType {
  String get label => switch (this) {
        BloodType.oPos => 'O+',
        BloodType.oNeg => 'O-',
        BloodType.aPos => 'A+',
        BloodType.aNeg => 'A-',
        BloodType.bPos => 'B+',
        BloodType.bNeg => 'B-',
        BloodType.abPos => 'AB+',
        BloodType.abNeg => 'AB-',
      };
}

class FamilyMember {
  const FamilyMember({
    required this.id,
    required this.name,
    required this.relationship,
    required this.age,
    this.note = '',
  });

  /// Local key (UUID v4). Reused as the primary key in SQLite.
  final String id;
  final String name;
  final Relationship relationship;
  final int age;
  final String note;

  static String newId() => _ids.newId();

  static final IdGenerator _ids = IdGenerator();
}

class PersonalInfo {
  const PersonalInfo({
    this.fullName = '',
    this.dateOfBirth,
    this.gender,
    this.nationality = '',
    this.phone = '',
    this.email = '', // '' = not provided
    this.idNumber = '', // '' = not provided
    this.wilaya = '', // '' = not provided; routes alerts to the right APC
    this.commune = '',
  });

  final String fullName;
  final DateTime? dateOfBirth;
  final Gender? gender;
  final String nationality;
  final String phone; // E.164, from the verified login phone
  final String email;
  final String idNumber;
  final String wilaya;
  final String commune;

  PersonalInfo withPhone(String phone) => PersonalInfo(
        fullName: fullName,
        dateOfBirth: dateOfBirth,
        gender: gender,
        nationality: nationality,
        phone: phone,
        email: email,
        idNumber: idNumber,
        wilaya: wilaya,
        commune: commune,
      );
}

class FamilyInfo {
  const FamilyInfo({
    this.membersCount = 1,
    this.childrenCount = 0,
    this.elderlyCount = 0,
    this.disabilitiesCount = 0,
    this.members = const [],
  });

  final int membersCount, childrenCount, elderlyCount, disabilitiesCount;
  final List<FamilyMember> members;
}

/// SENSITIVE. All fields optional. Never log or print this object.
class MedicalInfo {
  const MedicalInfo({
    this.bloodType,
    this.conditions = '',
    this.allergies = '',
    this.medications = '',
    this.specialNeeds = '',
    this.declinedToProvide = false,
  });

  final BloodType? bloodType;
  final String conditions, allergies, medications, specialNeeds;

  /// User ticked "I prefer not to provide certain medical information".
  final bool declinedToProvide;

  bool get hasContent =>
      bloodType != null ||
      conditions.isNotEmpty ||
      allergies.isNotEmpty ||
      medications.isNotEmpty ||
      specialNeeds.isNotEmpty;
}

/// Collected across the 4 registration steps.
class RegistrationDraft {
  const RegistrationDraft({
    this.personal = const PersonalInfo(),
    this.family = const FamilyInfo(),
    this.medical = const MedicalInfo(),
  });

  final PersonalInfo personal;
  final FamilyInfo family;
  final MedicalInfo medical;

  RegistrationDraft copyWith(
          {PersonalInfo? personal, FamilyInfo? family, MedicalInfo? medical}) =>
      RegistrationDraft(
        personal: personal ?? this.personal,
        family: family ?? this.family,
        medical: medical ?? this.medical,
      );
}
