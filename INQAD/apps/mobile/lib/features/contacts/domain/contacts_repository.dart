class EmergencyContact {
  const EmergencyContact({
    required this.id,
    required this.name,
    required this.phone,
    this.relationship = '',
    required this.createdAt,
  });

  final String id;
  final String name;
  final String phone; // E.164
  final String relationship; // '' = not given
  final DateTime createdAt;

  EmergencyContact copyWith(
          {String? name, String? phone, String? relationship}) =>
      EmergencyContact(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        relationship: relationship ?? this.relationship,
        createdAt: createdAt,
      );
}

/// The user's personal emergency contacts, stored on this device only.
/// SENSITIVE (names and phone numbers): never log the values.
abstract class ContactsRepository {
  /// Oldest first.
  Future<List<EmergencyContact>> list();
  Future<EmergencyContact> add(
      {required String name, required String phone, String relationship = ''});
  Future<void> update(EmergencyContact contact);
  Future<void> delete(String id);
}
