import 'package:connected_relief/app/app.dart';
import 'package:connected_relief/app/router.dart';
import 'package:connected_relief/features/authentication/auth_providers.dart';
import 'package:connected_relief/features/authentication/domain/auth_mode.dart';
import 'package:connected_relief/features/authentication/domain/auth_session.dart';
import 'package:connected_relief/features/profile/profile_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_profile_repository.dart';
import 'support/in_memory_session_store.dart';

const _phone = '+213555014892';

AuthSession _session({bool dev = true, int days = 30, String phone = _phone}) {
  final now = DateTime.now().toUtc();
  return AuthSession(
    phone: phone,
    issuedAt: now,
    expiresAt: now.add(Duration(days: days)),
    isDevelopment: dev,
  );
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required InMemorySessionStore store,
  required FakeProfileRepository profile,
  AuthMode mode = AuthMode.mock,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authModeProvider.overrideWithValue(mode),
      sessionStoreProvider.overrideWithValue(store),
      profileRepositoryProvider.overrideWithValue(profile),
    ],
    child: const ConnectedReliefApp(),
  ));
  await tester.pumpAndSettle();
}

Future<void> _signInWith(WidgetTester tester, String digits) async {
  await tester.tap(find.text('Get Started'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField), digits);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
}

Future<void> _enterCode(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextField), code);
  await tester.pump();
  await tester.tap(find.text('Verify'));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  group('router gate', () {
    testWidgets('unauthenticated deep link to /home goes to login',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository())
        ],
        child: ConnectedReliefApp(
          router: createAppRouter(
              initialLocation: '/home', isAuthenticated: () async => false),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Welcome'), findsOneWidget);
      expect(find.byKey(const Key('home_welcome')), findsNothing);
    });

    testWidgets('authenticated user reaches /home', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository())
        ],
        child: ConnectedReliefApp(
          router: createAppRouter(
              initialLocation: '/home', isAuthenticated: () async => true),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_welcome')), findsOneWidget);
    });
  });

  group('startup (splash) decision', () {
    testWidgets('valid session + profile of the same phone -> Home',
        (tester) async {
      await _pumpApp(tester,
          store: InMemorySessionStore(_session()),
          profile: FakeProfileRepository(phone: _phone));
      expect(find.byKey(const Key('home_welcome')), findsOneWidget);
    });

    testWidgets('valid session, no profile yet -> continue onboarding',
        (tester) async {
      await _pumpApp(tester,
          store: InMemorySessionStore(_session()),
          profile: FakeProfileRepository());
      expect(find.text('Device Permissions'), findsOneWidget);
    });

    testWidgets('a saved profile WITHOUT a session never opens the app',
        (tester) async {
      await _pumpApp(tester,
          store: InMemorySessionStore(),
          profile: FakeProfileRepository(phone: _phone));
      expect(find.text('Get Started'), findsOneWidget);
      expect(find.byKey(const Key('home_welcome')), findsNothing);
    });

    testWidgets('expired session -> Get Started', (tester) async {
      final store = InMemorySessionStore(_session(days: -1));
      await _pumpApp(tester,
          store: store, profile: FakeProfileRepository(phone: _phone));
      expect(find.text('Get Started'), findsOneWidget);
      expect(store.stored, isNull);
    });

    testWidgets('development session is ignored when the build is not mock',
        (tester) async {
      final store = InMemorySessionStore(_session(dev: true));
      await _pumpApp(tester,
          store: store,
          profile: FakeProfileRepository(phone: _phone),
          mode: AuthMode.unconfigured);
      expect(find.text('Get Started'), findsOneWidget);
      expect(store.stored, isNull);
    });

    testWidgets("session of another phone than the device's profile is dropped",
        (tester) async {
      final store = InMemorySessionStore(_session(phone: '+213666000111'));
      await _pumpApp(tester,
          store: store, profile: FakeProfileRepository(phone: _phone));
      expect(find.text('Get Started'), findsOneWidget);
      expect(store.stored, isNull);
    });

    testWidgets('profile database error fails closed (asks to sign in)',
        (tester) async {
      await _pumpApp(tester,
          store: InMemorySessionStore(_session()),
          profile: FakeProfileRepository(phone: _phone)..failSavedPhone = true);
      expect(find.text('Get Started'), findsOneWidget);
    });
  });

  group('sign-in', () {
    testWidgets('correct code creates a development session and opens Home',
        (tester) async {
      final store = InMemorySessionStore();
      await _pumpApp(tester,
          store: store, profile: FakeProfileRepository(phone: _phone));
      await _signInWith(tester, '555014892');
      expect(find.text('Verify your number'), findsOneWidget);
      await _enterCode(tester, '123456');

      expect(find.byKey(const Key('home_welcome')), findsOneWidget);
      expect(store.stored?.phone, _phone);
      expect(store.stored?.isDevelopment, isTrue);
    });

    testWidgets('new phone -> onboarding, session still created',
        (tester) async {
      final store = InMemorySessionStore();
      await _pumpApp(tester, store: store, profile: FakeProfileRepository());
      await _signInWith(tester, '555014892');
      await _enterCode(tester, '123456');
      expect(find.text('Device Permissions'), findsOneWidget);
      expect(store.stored, isNotNull);
    });

    testWidgets('wrong code creates no session', (tester) async {
      final store = InMemorySessionStore();
      await _pumpApp(tester, store: store, profile: FakeProfileRepository());
      await _signInWith(tester, '555014892');
      await _enterCode(tester, '000000');
      expect(find.textContaining('Incorrect code'), findsOneWidget);
      expect(store.stored, isNull);
    });

    testWidgets("another person's phone on a registered device is blocked",
        (tester) async {
      final store = InMemorySessionStore();
      await _pumpApp(tester,
          store: store, profile: FakeProfileRepository(phone: '+213666000111'));
      await _signInWith(tester, '555014892');
      await _enterCode(tester, '123456');

      expect(find.textContaining('already registered with a different phone'),
          findsOneWidget);
      expect(find.text('Verify your number'), findsOneWidget);
      expect(store.stored, isNull);
    });

    testWidgets('unconfigured build says SMS is not connected, never sends',
        (tester) async {
      await _pumpApp(tester,
          store: InMemorySessionStore(),
          profile: FakeProfileRepository(),
          mode: AuthMode.unconfigured);
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SMS verification is not available'),
          findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '555014892');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
          find.text('No SMS verification service is connected to this build.'),
          findsOneWidget);
      expect(find.text('Verify your number'), findsNothing);
    });
  });
}
