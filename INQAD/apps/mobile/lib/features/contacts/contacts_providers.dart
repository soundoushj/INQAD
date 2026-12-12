import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/storage_providers.dart';
import 'data/local_contacts_repository.dart';
import 'domain/contacts_repository.dart';

final localContactsRepositoryProvider =
    FutureProvider<ContactsRepository>((ref) async {
  final database = await ref.watch(appDatabaseProvider.future);
  return LocalContactsRepository(
      db: database.db, ids: ref.watch(idGeneratorProvider));
});

/// Opens the database lazily, on the first call.
final contactsRepositoryProvider = Provider<ContactsRepository>(
    (ref) => _Deferred(() => ref.read(localContactsRepositoryProvider.future)));

final contactsListProvider =
    FutureProvider.autoDispose<List<EmergencyContact>>(
  (ref) => ref.read(contactsRepositoryProvider).list(),
  retry: (_, __) => null,
);

class _Deferred implements ContactsRepository {
  _Deferred(this._resolve);
  final Future<ContactsRepository> Function() _resolve;

  @override
  Future<List<EmergencyContact>> list() async => (await _resolve()).list();
  @override
  Future<EmergencyContact> add(
          {required String name,
          required String phone,
          String relationship = ''}) async =>
      (await _resolve())
          .add(name: name, phone: phone, relationship: relationship);
  @override
  Future<void> update(EmergencyContact contact) async =>
      (await _resolve()).update(contact);
  @override
  Future<void> delete(String id) async => (await _resolve()).delete(id);
}
