import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/core/utils/age_utils.dart';
import 'package:connected_relief/core/utils/phone_validator.dart';
import 'package:connected_relief/features/registration/domain/registration_validators.dart';
import 'package:connected_relief/features/registration/registration_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ageFromDob', () {
    final now = DateTime(2026, 12, 11);
    test('birthday already passed this year', () {
      expect(ageFromDob(DateTime(1984, 3, 14), now), 42);
    });
    test('birthday not reached yet', () {
      expect(ageFromDob(DateTime(1984, 12, 12), now), 41);
    });
    test('birthday today', () {
      expect(ageFromDob(DateTime(1984, 12, 11), now), 42);
    });
    test('null or future -> null', () {
      expect(ageFromDob(null, now), isNull);
      expect(ageFromDob(DateTime(2027, 1, 1), now), isNull);
    });
    test('formatIsoDate pads', () {
      expect(formatIsoDate(DateTime(1984, 3, 4)), '1984-03-04');
    });
  });

  group('validators', () {
    final now = DateTime(2026, 12, 11);
    test('fullName', () {
      expect(RegistrationValidators.fullName(''), isNotNull);
      expect(RegistrationValidators.fullName('A'), isNotNull);
      expect(RegistrationValidators.fullName('Amina Benali'), isNull);
    });
    test('email is optional but must be valid when given', () {
      expect(RegistrationValidators.email(''), isNull);
      expect(RegistrationValidators.email('a@b.org'), isNull);
      expect(RegistrationValidators.email('nope'), isNotNull);
    });
    test('dateOfBirth', () {
      expect(RegistrationValidators.dateOfBirth(null, now), isNotNull);
      expect(RegistrationValidators.dateOfBirth(DateTime(2030), now), isNotNull);
      expect(RegistrationValidators.dateOfBirth(DateTime(1850), now), isNotNull);
      expect(RegistrationValidators.dateOfBirth(DateTime(1984), now), isNull);
    });
    test('count bounds', () {
      expect(RegistrationValidators.count('', min: 1), isNotNull);
      expect(RegistrationValidators.count('0', min: 1), isNotNull);
      expect(RegistrationValidators.count('4', min: 1), isNull);
      expect(RegistrationValidators.count('31'), isNotNull);
    });
    test('familyComposition', () {
      expect(
          RegistrationValidators.familyComposition(
              members: 4, children: 2, elderly: 1, disabled: 0),
          isNull);
      expect(
          RegistrationValidators.familyComposition(
              members: 2, children: 2, elderly: 1, disabled: 0),
          isNotNull);
      expect(
          RegistrationValidators.familyComposition(
              members: 2, children: 0, elderly: 0, disabled: 3),
          isNotNull);
    });
  });

  test('formatDz', () {
    expect(PhoneValidator.formatDz('+213555014892'), '+213 555 014 892');
    expect(PhoneValidator.formatDz('abc'), 'abc');
  });

  group('registration flow', () {
    late ProviderContainer container;

    Future<void> pumpRegister(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(registrationDraftProvider.notifier)
          .setPhone('+213555014892');
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: ConnectedReliefApp(
            router: createAppRouter(initialLocation: '/register')),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> fillPersonal(WidgetTester tester) async {
      await tester.enterText(find.byKey(const Key('full_name')), 'Amina Benali');
      await tester.tap(find.byKey(const Key('dob')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gender')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Female').last);
      await tester.pumpAndSettle();
    }

    testWidgets('step 1 validates, shows age + phone, then goes to step 2',
        (tester) async {
      await pumpRegister(tester);
      expect(find.text('1. Personal Information'), findsOneWidget);
      expect(find.text('+213 555 014 892'), findsOneWidget);

      await tester.tap(find.text('Next: Family'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your full name.'), findsOneWidget);
      expect(find.text('Select your date of birth.'), findsOneWidget);
      expect(find.text('Select a gender.'), findsOneWidget);

      await fillPersonal(tester);
      expect(find.text('30 yrs'), findsOneWidget);

      await tester.tap(find.text('Next: Family'));
      await tester.pumpAndSettle();
      expect(find.text('2. Family Information'), findsOneWidget);
      expect(container.read(registrationDraftProvider).personal.fullName,
          'Amina Benali');
    });

    testWidgets('step 2: composition error, add member, Back keeps data',
        (tester) async {
      await pumpRegister(tester);
      await fillPersonal(tester);
      await tester.tap(find.text('Next: Family'));
      await tester.pumpAndSettle();

      // Impossible composition is rejected.
      await tester.enterText(find.byKey(const Key('members')), '2');
      await tester.enterText(find.byKey(const Key('children')), '2');
      await tester.enterText(find.byKey(const Key('elderly')), '1');
      await tester.tap(find.text('Next: Medical'));
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot exceed'), findsOneWidget);

      // Fix numbers, add a member.
      await tester.enterText(find.byKey(const Key('members')), '4');
      await tester.tap(find.text('Add Family Member'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member_save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a name.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('member_name')), 'Yasmine Benali');
      await tester.tap(find.byKey(const Key('member_relationship')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daughter').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('member_age')), '8');
      await tester.tap(find.byKey(const Key('member_save')));
      await tester.pumpAndSettle();
      expect(find.text('Yasmine Benali'), findsOneWidget);
      expect(find.text('Daughter · Age 8'), findsOneWidget);

      // Back to step 1 and forward again: data is kept in the draft.
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('1. Personal Information'), findsOneWidget);
      expect(find.text('Amina Benali'), findsOneWidget);
      await tester.tap(find.text('Next: Family'));
      await tester.pumpAndSettle();
      expect(find.text('Yasmine Benali'), findsOneWidget);

      // Valid -> Medical step.
      await tester.tap(find.text('Next: Medical'));
      await tester.pumpAndSettle();
      expect(find.text('3. Medical Information'), findsOneWidget);
      final fam = container.read(registrationDraftProvider).family;
      expect(fam.membersCount, 4);
      expect(fam.members.length, 1);
    });
  });
}
