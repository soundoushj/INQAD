import 'package:connected_relief/features/contacts/presentation/contacts_screen.dart';
import 'package:connected_relief/features/profile/presentation/profile_screen.dart';
import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/core/security/medical_cipher.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:connected_relief/features/sos/sos_service.dart';
import 'package:connected_relief/features/sync/sync_coordinator.dart';
import 'package:offline_communication/services/location_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_profile_repository.dart';

class _Repo extends FakeProfileRepository {
  _Repo({this.draft, this.error});
  final RegistrationDraft? draft;
  final Object? error;

  @override
  Future<RegistrationDraft?> load() async {
    if (error != null) throw error!;
    return draft;
  }
}

class _FakeSos implements SosService {
  final sent = <List<String>>[];
  @override
  bool get useMesh => true;
  @override
  Future<SosResult> send(
      {String severity = 'critical',
      List<String> needs = const [],
      String? message}) async {
    sent.add(needs);
    return const SosResult('id-1', SosChannel.mesh,
        LocationResult(36.75, 5.06, 'GPS ok, accuracy 8 m'));
  }
}

Future<void> _pump(WidgetTester tester, _Repo repo, {SosService? sos}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      profileRepositoryProvider.overrideWithValue(repo),
      if (sos != null) sosServiceProvider.overrideWith((ref) async => sos),
    ],
    child: ConnectedReliefApp(router: createAppRouter(initialLocation: '/home')),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows real Home with honest status and no saved profile',
      (tester) async {
    await _pump(tester, _Repo());
    expect(find.text('Home screen'), findsNothing);
    expect(find.byKey(const Key('home_welcome')), findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.byKey(const Key('home_sos_button')), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Nearby Bluetooth network'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('No emergency information saved yet.'), findsOneWidget);
  });

  testWidgets('shows first name and emergency information', (tester) async {
    await _pump(
        tester,
        _Repo(
            draft: const RegistrationDraft(
          personal: PersonalInfo(fullName: 'Amina Benali'),
          medical: MedicalInfo(
              bloodType: BloodType.aPos, allergies: 'Penicillin'),
        )));
    expect(find.text('Welcome, Amina'), findsOneWidget);
    expect(find.text('A+'), findsOneWidget);
    expect(find.text('Penicillin'), findsOneWidget);
  });

  testWidgets('decryption failure shows a safe message', (tester) async {
    await _pump(tester, _Repo(error: const MedicalDecryptionException('test')));
    expect(find.text('Emergency information could not be read on this device.'),
        findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget);
  });

  testWidgets('SOS asks for confirmation; cancel sends nothing',
      (tester) async {
    final sos = _FakeSos();
    await _pump(tester, _Repo(), sos: sos);
    await tester.tap(find.byKey(const Key('home_sos_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sos_confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('sos_cancel')));
    await tester.pumpAndSettle();
    expect(sos.sent, isEmpty);
  });

  testWidgets('SOS sends with the chosen needs and shares the location',
      (tester) async {
    final sos = _FakeSos();
    await _pump(tester, _Repo(), sos: sos);
    await tester.tap(find.byKey(const Key('home_sos_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sos_need_medical')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sos_send')));
    await tester.pumpAndSettle();
    expect(sos.sent, [
      ['medical']
    ]);
    expect(find.textContaining('over Bluetooth'), findsOneWidget);
    expect(find.text('Shared'), findsOneWidget);
  });

  testWidgets('quick access opens Contacts and Profile', (tester) async {
    await _pump(tester, _Repo());
    await tester.ensureVisible(find.byKey(const Key('home_quick_contacts')));
    await tester.tap(find.byKey(const Key('home_quick_contacts')));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen), findsOneWidget);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home_quick_profile')));
    await tester.tap(find.byKey(const Key('home_quick_profile')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
  });
}
