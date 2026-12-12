import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/core/utils/age_utils.dart';
import 'package:connected_relief/features/authentication/auth_providers.dart';
import 'package:connected_relief/features/authentication/domain/auth_mode.dart';
import 'package:connected_relief/features/authentication/domain/auth_session.dart';
import 'package:connected_relief/features/authentication/domain/session_manager.dart';
import 'package:connected_relief/features/authentication/presentation/login_screen.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:connected_relief/features/registration/domain/registration_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_profile_repository.dart';
import 'support/in_memory_session_store.dart';

class _Repo extends FakeProfileRepository {
  _Repo({this.draft}) : super(phone: '+213555014892');
  RegistrationDraft? draft;
  bool deleted = false;
  bool failSave = false;

  @override
  Future<RegistrationDraft?> load() async => draft;

  @override
  Future<void> saveRegistration(RegistrationDraft d) async {
    if (failSave) throw StateError('save failed');
    draft = d;
  }

  @override
  Future<void> delete() async => deleted = true;
}

final _draft = RegistrationDraft(
  personal: PersonalInfo(
      fullName: 'Amina Benali',
      phone: '+213555014892',
      dateOfBirth: DateTime(1984, 3, 14),
      gender: Gender.female,
      nationality: 'Algerian'),
  family: const FamilyInfo(
      membersCount: 4,
      members: [
        FamilyMember(
            id: '1', name: 'Sami Benali', relationship: Relationship.son, age: 5)
      ]),
  medical: const MedicalInfo(
      bloodType: BloodType.oPos, allergies: 'Penicillin', conditions: 'Asthma'),
);

Future<(_Repo, InMemorySessionStore)> _pump(WidgetTester tester,
    {RegistrationDraft? draft}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = _Repo(draft: draft);
  final now = DateTime.now().toUtc();
  final store = InMemorySessionStore(AuthSession(
      phone: '+213555014892',
      issuedAt: now,
      expiresAt: now.add(const Duration(days: 30)),
      isDevelopment: true));
  final manager = SessionManager(store: store, mode: AuthMode.mock);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      profileRepositoryProvider.overrideWithValue(repo),
      sessionManagerProvider.overrideWithValue(manager),
    ],
    child: ConnectedReliefApp(
        router: createAppRouter(
            initialLocation: '/profile',
            isAuthenticated: manager.hasValidSession)),
  ));
  await tester.pumpAndSettle();
  return (repo, store);
}

void main() {
  testWidgets('shows saved registration data', (tester) async {
    await _pump(tester, draft: _draft);
    expect(find.text('Amina Benali'), findsOneWidget);
    expect(find.text('14 Mar 1984 (${ageFromDob(DateTime(1984, 3, 14), DateTime.now())} yrs)'),
        findsOneWidget);
    expect(find.text('Algerian'), findsOneWidget);
    expect(find.text('Sami Benali (Son)'), findsOneWidget);
    expect(find.text('O+'), findsOneWidget);
    expect(find.text('Penicillin'), findsOneWidget);
  });

  testWidgets('no saved profile shows a message and still allows logout',
      (tester) async {
    await _pump(tester);
    expect(find.text('No profile saved yet.'), findsOneWidget);
    expect(find.byKey(const Key('profile_logout')), findsOneWidget);
  });

  testWidgets('logout clears the session, opens Login, keeps profile data',
      (tester) async {
    final (repo, store) = await _pump(tester, draft: _draft);
    await tester.ensureVisible(find.byKey(const Key('profile_logout')));
    await tester.tap(find.byKey(const Key('profile_logout')));
    await tester.pumpAndSettle();
    expect(store.stored, isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(repo.deleted, isFalse);
    expect(await repo.exists(), isTrue);
  });

  Future<void> _open(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('edit personal: saves, keeps medical/family/phone, persists '
      'after leaving and reopening', (tester) async {
    final (repo, _) = await _pump(tester, draft: _draft);
    await _open(tester, 'profile_edit_personal');
    await tester.enterText(find.byKey(const Key('edit_name')), 'Amina B. Benali');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();

    final saved = repo.draft!;
    expect(saved.personal.fullName, 'Amina B. Benali');
    expect(saved.personal.phone, '+213555014892');
    expect(saved.medical.bloodType, BloodType.oPos);
    expect(saved.medical.allergies, 'Penicillin');
    expect(saved.family.members.single.name, 'Sami Benali');
    expect(find.text('Amina B. Benali'), findsOneWidget);

    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Home')));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Amina'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Profile')));
    await tester.pumpAndSettle();
    expect(find.text('Amina B. Benali'), findsOneWidget);
  });

  testWidgets('edit medical changes only medical data', (tester) async {
    final (repo, _) = await _pump(tester, draft: _draft);
    await _open(tester, 'profile_edit_medical');
    await tester.enterText(find.byKey(const Key('edit_allergies')), 'Peanuts');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();
    expect(repo.draft!.medical.allergies, 'Peanuts');
    expect(repo.draft!.medical.conditions, 'Asthma');
    expect(repo.draft!.personal.fullName, 'Amina Benali');
    expect(find.text('Peanuts'), findsOneWidget);
  });

  testWidgets('edit family counts are validated and saved', (tester) async {
    final (repo, _) = await _pump(tester, draft: _draft);
    await _open(tester, 'profile_edit_family');
    await tester.enterText(find.byKey(const Key('edit_family_1')), '9');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();
    expect(repo.draft!.family.childrenCount, 0); // 9 children > 4 members

    await tester.enterText(find.byKey(const Key('edit_family_1')), '2');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();
    expect(repo.draft!.family.childrenCount, 2);
    expect(repo.draft!.family.members, hasLength(1));
  });

  testWidgets('cancel and invalid input do not change anything',
      (tester) async {
    final (repo, _) = await _pump(tester, draft: _draft);
    await _open(tester, 'profile_edit_personal');
    await tester.enterText(find.byKey(const Key('edit_name')), 'Changed');
    await tester.tap(find.byKey(const Key('edit_cancel')));
    await tester.pumpAndSettle();
    expect(repo.draft!.personal.fullName, 'Amina Benali');

    await _open(tester, 'profile_edit_personal');
    await tester.enterText(find.byKey(const Key('edit_name')), '');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();
    expect(find.text('Enter your full name.'), findsOneWidget);
    expect(repo.draft!.personal.fullName, 'Amina Benali');
  });

  testWidgets('a failed save shows an error and keeps the old data',
      (tester) async {
    final (repo, _) = await _pump(tester, draft: _draft);
    repo.failSave = true;
    await _open(tester, 'profile_edit_medical');
    await tester.enterText(find.byKey(const Key('edit_allergies')), 'Peanuts');
    await tester.tap(find.byKey(const Key('edit_save')));
    await tester.pumpAndSettle();
    expect(find.text('Your changes could not be saved.'), findsOneWidget);
    expect(repo.draft!.medical.allergies, 'Penicillin');
  });
}
