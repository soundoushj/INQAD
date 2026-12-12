import 'package:connected_relief/features/contacts/domain/contacts_repository.dart';

class FakeContactsRepository implements ContactsRepository {
  FakeContactsRepository([List<EmergencyContact>? initial])
      : items = [...?initial];

  final List<EmergencyContact> items;
  int _n = 0;

  @override
  Future<List<EmergencyContact>> list() async => [...items];

  @override
  Future<EmergencyContact> add(
      {required String name,
      required String phone,
      String relationship = ''}) async {
    final c = EmergencyContact(
        id: 'c${_n++}',
        name: name,
        phone: phone,
        relationship: relationship,
        createdAt: DateTime.utc(2026, 1, 1));
    items.add(c);
    return c;
  }

  @override
  Future<void> update(EmergencyContact c) async {
    final i = items.indexWhere((e) => e.id == c.id);
    items[i] = c;
  }

  @override
  Future<void> delete(String id) async => items.removeWhere((e) => e.id == id);
}
