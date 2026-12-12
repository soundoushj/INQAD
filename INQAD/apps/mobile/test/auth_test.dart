import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/core/utils/phone_validator.dart';
import 'package:connected_relief/features/authentication/auth_providers.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:connected_relief/features/authentication/data/mock_auth_service.dart';
import 'package:connected_relief/features/authentication/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_profile_repository.dart';
import 'support/in_memory_session_store.dart';

void main() {
  group('PhoneValidator', () {
    test('accepts valid Algerian mobiles', () {
      expect(PhoneValidator.normalizeDz('555 014 892'), '+213555014892');
      expect(PhoneValidator.normalizeDz('0555014892'), '+213555014892');
      expect(PhoneValidator.normalizeDz('770123456'), '+213770123456');
    });
    test('rejects invalid numbers', () {
      expect(PhoneValidator.normalizeDz('123'), isNull);
      expect(PhoneValidator.normalizeDz('455014892'), isNull);
      expect(PhoneValidator.normalizeDz('5550148921'), isNull);
      expect(PhoneValidator.validateDz(''), isNotNull);
      expect(PhoneValidator.validateDz('555014892'), isNull);
    });
  });

  group('MockAuthService', () {
    final svc = MockAuthService(delay: Duration.zero);
    test('is flagged as mock', () => expect(svc.isMock, isTrue));
    test('accepts only the fixed code', () async {
      expect(await svc.verifyOtp('+213555014892', MockAuthService.validCode),
          OtpVerifyResult.success);
      expect(await svc.verifyOtp('+213555014892', '000000'),
          OtpVerifyResult.invalidCode);
    });
  });

  testWidgets('login -> OTP (wrong then right code) -> Permissions', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      ],
      child: const ConnectedReliefApp(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);

    // Invalid phone shows an error and stays on the login screen.
    await tester.enterText(find.byType(TextFormField), '123');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('valid Algerian'), findsOneWidget);

    // Valid phone goes to OTP.
    await tester.enterText(find.byType(TextFormField), '555014892');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Verify your number'), findsOneWidget);
    expect(find.textContaining('MOCK MODE'), findsOneWidget);

    // Wrong code.
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verify'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Incorrect code'), findsOneWidget);

    // Right code -> permissions setup.
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Device Permissions'), findsOneWidget);
  });
}
