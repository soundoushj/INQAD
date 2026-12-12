// Cross-project end-to-end test: this app's real code against a running INQAD
// server, plus the offline mesh module. Skipped unless both are given:
//   flutter test test/backend_e2e_test.dart \
//     --dart-define=E2E_API=http://127.0.0.1:8000/api/v1 \
//     --dart-define=E2E_SMS_LOG=/path/to/uvicorn.log   (SMS_PROVIDER=console)
import 'dart:io';
import 'dart:math';

import 'package:connected_relief/core/network/api_client.dart';
import 'package:connected_relief/core/storage/app_database.dart';
import 'package:connected_relief/core/storage/db_schema.dart';
import 'package:connected_relief/features/authentication/data/backend_auth_service.dart';
import 'package:connected_relief/features/authentication/domain/auth_mode.dart';
import 'package:connected_relief/features/authentication/domain/auth_service.dart';
import 'package:connected_relief/features/authentication/domain/session_manager.dart';
import 'package:connected_relief/features/contacts/data/local_contacts_repository.dart';
import 'package:connected_relief/features/medical/data/encrypted_medical_store.dart';
import 'package:connected_relief/features/offline/data/local_request_queue_repository.dart';
import 'package:connected_relief/features/profile/data/local_profile_repository.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:connected_relief/features/sos/sos_service.dart';
import 'package:connected_relief/features/sync/mesh_bridge.dart';
import 'package:connected_relief/features/sync/outbox_sender.dart';
import 'package:connected_relief/features/sync/profile_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_communication/database/message_dao.dart';
import 'package:offline_communication/models/emergency_message.dart'
    as mesh_model;
import 'package:offline_communication/sync/backend_gateway.dart';
import 'package:offline_communication/services/location_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/in_memory_key_store.dart';
import 'support/in_memory_session_store.dart';

const api = String.fromEnvironment('E2E_API');
const smsLog = String.fromEnvironment('E2E_SMS_LOG');

/// The console SMS provider logs "DEV SMS to +213...: INQAD code: 123456".
Future<String> lastCode(String phone) async {
  for (var i = 0; i < 50; i++) {
    final lines = (await File(smsLog).readAsLines())
        .where((l) => l.contains('DEV SMS to $phone'));
    if (lines.isNotEmpty) {
      return RegExp(r'code: (\d{6})').firstMatch(lines.last)!.group(1)!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('no SMS for $phone');
}

void main() {
  final skip = api.isEmpty || smsLog.isEmpty
      ? 'needs --dart-define=E2E_API and E2E_SMS_LOG'
      : null;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // real network for this test only
    FlutterSecureStorage.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi; // used by the mesh module's DB
  });

  test('mobile app <-> server <-> offline mesh, full workflow', () async {
    final phone =
        '+2135${(10000000 + Random().nextInt(89999999)).toString()}';
    final sessions =
        SessionManager(store: InMemorySessionStore(), mode: AuthMode.backend);
    final client = ApiClient(baseUrl: api, sessions: sessions);
    addTearDown(client.close);
    expect(await client.isReachable(), isTrue);

    // 1. Sign in with a real SMS code (purpose=mobile creates the account).
    final auth = BackendAuthService(client);
    await auth.requestOtp(phone);
    expect(await auth.verifyOtp(phone, '000000') == OtpVerifyResult.success,
        isFalse,
        reason: 'a wrong code must be refused');
    final code = await lastCode(phone);
    expect(await auth.verifyOtp(phone, code), OtpVerifyResult.success);
    await sessions.start(await auth.createSession(phone));
    final me = (await client.get('/auth/me')).json;
    expect(me['phone'], phone);
    expect(me['role'], 'individual');

    // 2. Registration saved on the phone, then mirrored to the server.
    final db = await AppDatabase.open(
        path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    addTearDown(db.close);
    final profiles = LocalProfileRepository(
        db: db.db,
        medicalStore:
            EncryptedMedicalStore(db: db.db, keyStore: InMemoryKeyStore()));
    final contacts = LocalContactsRepository(db: db.db);
    await profiles.saveRegistration(RegistrationDraft(
      personal: PersonalInfo(
          fullName: 'Amina Saadi',
          dateOfBirth: DateTime(1990, 5, 1),
          gender: Gender.female,
          nationality: 'Algerian',
          phone: phone,
          wilaya: 'Béjaïa',
          commune: 'Bejaia'),
      family: FamilyInfo(membersCount: 4, childrenCount: 2, members: [
        FamilyMember(
            id: FamilyMember.newId(),
            name: 'Yanis Saadi',
            relationship: Relationship.son,
            age: 9),
      ]),
      medical: const MedicalInfo(
          bloodType: BloodType.oPos, allergies: 'Penicillin, pollen'),
    ));
    await contacts.add(name: 'Karim Saadi', phone: '+213661234567');
    final state = MemorySyncStateStore();
    final sync = ProfileSync(
        profiles: profiles, contacts: contacts, api: client, state: state);
    expect(await sync.push(), isTrue);
    final profile = (await client.get('/profile')).json;
    expect(profile['full_name'], 'Amina Saadi');
    expect(profile['family_count'], 4);
    expect(profile['wilaya'], 'Béjaïa');
    expect((await client.get('/family')).list, hasLength(1));
    expect((await client.get('/contacts')).list, hasLength(1));
    final medical = (await client.get('/medical/me')).json;
    expect(medical['blood_type'], 'O+');
    expect(medical['allergies'], ['Penicillin', 'pollen']);
    // Unchanged data is not uploaded again; a removed member is removed.
    final calls = (await client.get('/profile')).json['version'];
    expect(await sync.push(), isTrue);
    expect((await client.get('/profile')).json['version'], calls);
    final draft = (await profiles.load())!;
    await profiles.saveRegistration(draft.copyWith(
        family: const FamilyInfo(membersCount: 3)));
    await sync.push();
    expect(
        (await client.get('/family'))
            .list
            .where((m) => (m as Map)['deleted'] != true),
        isEmpty);

    // 3. Online SOS: straight to the server, with location.
    final queue = LocalRequestQueueRepository(db: db.db);
    final sos = SosService(
        queue: queue,
        api: client,
        useMesh: false,
        locate: () async =>
            const LocationResult(36.7509, 5.0567, 'GPS ok, accuracy 6 m'));
    final online = await sos.send(needs: ['medical', 'water']);
    expect(online.channel, SosChannel.server);
    final mine = (await client.get('/sos')).list.cast<Map>();
    final stored = mine.firstWhere((s) => s['id'] == online.id);
    expect(stored['channel'], 'online');
    expect(stored['latitude'], 36.7509);
    expect(stored['needs'], ['medical', 'water']);

    // 4. Offline SOS: outbox + sealed mesh message with the SAME id.
    final offline = await queue.enqueue(type: QueueRequestType.sos, payload: {
      'type': 'sos',
      'severity': 'high',
      'needs': ['shelter'],
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }, latitude: 36.75, longitude: 5.06);
    final mesh = MeshBridge.instance..attach(client);
    expect(
        await mesh.broadcastSos(
            id: offline.request.id,
            severity: 'high',
            needs: ['shelter'],
            latitude: 36.75,
            longitude: 5.06,
            relay: false),
        isTrue);
    final sealed = (await MessageDao().getAllMessages())
        .firstWhere((m) => m.id == offline.request.id);
    expect(sealed.sealed, isNotNull, reason: 'mesh never carries plaintext');
    expect(sealed.latitude, isNull);

    // 5. A phone of the mesh gets internet: the gateway uploads the sealed
    //    message (device linked first, so the alert is attributed).
    await mesh.linkDevice(me['id'] as String);
    final report = await mesh.uploadToServer();
    expect(report!.accepted, 1);
    // Server acceptance = saved by INQAD, never "delivered" (that needs a
    // verified rescue receipt), and relaying is no longer needed.
    expect(await MessageDao().statusOf(offline.request.id),
        mesh_model.MessageStatus.stored);
    expect(BackendGateway.serverConfirmed, contains(offline.request.id));
    expect(await mesh.needsRelay(), 0, reason: 'server ack stops relaying');
    final viaMesh = (await client.get('/sos'))
        .list
        .cast<Map>()
        .firstWhere((s) => s['id'] == offline.request.id);
    expect(viaMesh['channel'], 'mesh');

    // 6. Back online, the outbox replays the same SOS: stored once.
    expect(await OutboxSender(queue, client).flush(), 1);
    final all = (await client.get('/sos'))
        .list
        .cast<Map>()
        .where((s) => s['id'] == offline.request.id);
    expect(all, hasLength(1));
    expect(await queue.countByStatus(QueueStatus.pending), 0);

    // 7. Token refresh: an expired access token is renewed transparently.
    final s = (await sessions.currentSession())!;
    await sessions.start(s.withTokens(
        token: 'expired',
        refreshToken: s.refreshToken!,
        accessExpiresAt: DateTime.now().toUtc()));
    expect((await client.get('/auth/me')).json['phone'], phone);
    expect((await sessions.currentSession())!.refreshToken,
        isNot(s.refreshToken));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
