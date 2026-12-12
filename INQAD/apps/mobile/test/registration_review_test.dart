import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/features/registration/data/mock_registration_repository.dart';
import 'package:connected_relief/features/registration/registration_providers.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_profile_repository.dart';

void main() {
  late MockRegistrationRepository repo;

  Future<void> pumpRegister(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    repo = MockRegistrationRepository(delay: Duration.zero);
    final container = ProviderContainer(
        overrides: [
          registrationRepositoryProvider.overrideWithValue(repo),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        ]);
    addTearDown(container.dispose);
    container.read(registrationDraftProvider.notifier).setPhone('+213555014892');
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: ConnectedReliefApp(
          router: createAppRouter(initialLocation: '/register')),
    ));
    await tester.pumpAndSettle();
  }

  /// Steps 1 -> 3 (Medical), then to Review.
  Future<void> reachReview(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('full_name')), 'Amina Benali');
    await tester.tap(find.byKey(const Key('dob')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gender')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Female').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: Family'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: Medical'));
    await tester.pumpAndSettle();
    expect(find.text('3. Medical Information'), findsOneWidget);

    await tester.tap(find.byKey(const Key('blood_type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('O+').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('conditions')), 'Mild asthma');
    await tester.enterText(find.byKey(const Key('allergies')), 'Penicillin');
    await tester.tap(find.text('Next: Review'));
    await tester.pumpAndSettle();
    expect(find.text('4. Review & Confirm'), findsOneWidget);
  }

  testWidgets('medical is optional: Next works with everything empty',
      (tester) async {
    await pumpRegister(tester);
    await tester.enterText(find.byKey(const Key('full_name')), 'Amina Benali');
    await tester.tap(find.byKey(const Key('dob')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gender')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Male').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: Family'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: Medical'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('prefer_not')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: Review'));
    await tester.pumpAndSettle();
    expect(find.text('Chosen not to provide'), findsOneWidget);
  });

  testWidgets('review shows summaries; Confirm needs consent, then saves',
      (tester) async {
    await pumpRegister(tester);
    await reachReview(tester);

    expect(find.text('Amina Benali · 30 yrs · +213 555 014 892'),
        findsOneWidget);
    expect(find.text('1 member (0 children, 0 elderly)'), findsOneWidget);
    expect(find.textContaining('Blood O+'), findsOneWidget);
    expect(find.textContaining('MOCK MODE'), findsOneWidget);

    // Without consent the button does nothing.
    await tester.tap(find.text('Confirm Registration'));
    await tester.pumpAndSettle();
    expect(find.text('4. Review & Confirm'), findsOneWidget);
    expect(repo.lastSubmitted, isNull);

    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Registration'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_welcome')), findsOneWidget);
    expect(repo.lastSubmitted?.personal.fullName, 'Amina Benali');
    expect(repo.lastSubmitted?.medical.allergies, 'Penicillin');
  });

  testWidgets('Edit from Review returns to Review after saving',
      (tester) async {
    await pumpRegister(tester);
    await reachReview(tester);

    await tester.tap(find.byKey(const Key('edit_family')));
    await tester.pumpAndSettle();
    expect(find.text('2. Family Information'), findsOneWidget);
    expect(find.text('Save & Review'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('members')), '3');
    await tester.tap(find.text('Save & Review'));
    await tester.pumpAndSettle();
    expect(find.text('4. Review & Confirm'), findsOneWidget);
    expect(find.text('3 members (0 children, 0 elderly)'), findsOneWidget);
  });

  testWidgets('Back from Review returns to Medical with data kept',
      (tester) async {
    await pumpRegister(tester);
    await reachReview(tester);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('3. Medical Information'), findsOneWidget);
    expect(find.text('Penicillin'), findsOneWidget);
  });
}
