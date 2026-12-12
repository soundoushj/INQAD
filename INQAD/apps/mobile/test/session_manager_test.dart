import 'package:connected_relief/features/authentication/data/mock_auth_service.dart';
import 'package:connected_relief/features/authentication/data/unconfigured_auth_service.dart';
import 'package:connected_relief/features/authentication/domain/auth_mode.dart';
import 'package:connected_relief/features/authentication/domain/auth_service.dart';
import 'package:connected_relief/features/authentication/domain/auth_session.dart';
import 'package:connected_relief/features/authentication/domain/post_auth_route.dart';
import 'package:connected_relief/features/authentication/domain/session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/in_memory_session_store.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 11, 10);
  var now = t0;

  AuthSession session({
    bool dev = true,
    Duration lifetime = const Duration(days: 30),
    String? token,
  }) =>
      AuthSession(
        phone: '+213555014892',
        issuedAt: t0,
        expiresAt: t0.add(lifetime),
        isDevelopment: dev,
        token: token,
      );

  SessionManager manager(InMemorySessionStore store,
          {AuthMode mode = AuthMode.mock}) =>
      SessionManager(store: store, mode: mode, now: () => now);

  setUp(() => now = t0);

  group('AuthSession', () {
    test('JSON round trip', () {
      final s = session(dev: false, token: 'abc');
      final back = AuthSession.tryParse(s.toJson())!;
      expect(back.phone, s.phone);
      expect(back.expiresAt, s.expiresAt);
      expect(back.isDevelopment, isFalse);
      expect(back.token, 'abc');
    });
    test('malformed input -> null', () {
      expect(AuthSession.tryParse('nope'), isNull);
      expect(AuthSession.tryParse('[]'), isNull);
      expect(AuthSession.tryParse('{"phone":"+213"}'), isNull);
      expect(AuthSession.tryParse('{"phone":"","issuedAt":1,"expiresAt":2,"isDevelopment":true}'),
          isNull);
    });
    test('toString never prints the token', () {
      expect(session(token: 'SECRET').toString().contains('SECRET'), isFalse);
    });
    test('isValidAt is false at and after expiry', () {
      final s = session(lifetime: const Duration(days: 1));
      expect(s.isValidAt(t0.add(const Duration(hours: 23))), isTrue);
      expect(s.isValidAt(t0.add(const Duration(days: 1))), isFalse);
    });
  });

  group('SessionManager', () {
    test('no stored session -> signed out', () async {
      final m = manager(InMemorySessionStore());
      expect(await m.currentSession(), isNull);
      expect(await m.hasValidSession(), isFalse);
    });

    test('valid stored session is accepted and cached', () async {
      final store = InMemorySessionStore(session());
      final m = manager(store);
      expect(await m.hasValidSession(), isTrue);
      expect(await m.hasValidSession(), isTrue);
      expect(store.loadCount, 1);
    });

    test('expired session is rejected and removed', () async {
      final store = InMemorySessionStore(session(lifetime: const Duration(days: 1)));
      final m = manager(store);
      now = t0.add(const Duration(days: 2));
      expect(await m.hasValidSession(), isFalse);
      expect(store.stored, isNull);
    });

    test('session that expires while the app is open stops being valid',
        () async {
      final m = manager(InMemorySessionStore(session(lifetime: const Duration(days: 1))));
      expect(await m.hasValidSession(), isTrue);
      now = t0.add(const Duration(days: 1, minutes: 1));
      expect(await m.hasValidSession(), isFalse);
    });

    test('development session is rejected outside mock mode', () async {
      final store = InMemorySessionStore(session(dev: true));
      final m = manager(store, mode: AuthMode.unconfigured);
      expect(await m.hasValidSession(), isFalse);
      expect(store.stored, isNull);
    });

    test('a non-development session is accepted in any mode', () async {
      final m = manager(InMemorySessionStore(session(dev: false, token: 't')),
          mode: AuthMode.unconfigured);
      expect(await m.hasValidSession(), isTrue);
    });

    test('start() saves; dev session refused outside mock mode', () async {
      final store = InMemorySessionStore();
      final m = manager(store);
      await m.start(session());
      expect(store.stored, isNotNull);
      expect(await m.hasValidSession(), isTrue);

      final store2 = InMemorySessionStore();
      final m2 = manager(store2, mode: AuthMode.unconfigured);
      await expectLater(m2.start(session(dev: true)), throwsA(isA<StateError>()));
      expect(store2.stored, isNull);
      expect(await m2.hasValidSession(), isFalse);
    });

    test('start() still works for this run when saving fails', () async {
      final store = InMemorySessionStore()..failSave = true;
      final m = manager(store);
      await m.start(session());
      expect(await m.hasValidSession(), isTrue);
      expect(store.stored, isNull);
    });

    test('unreadable storage fails closed, then recovers', () async {
      final store = InMemorySessionStore(session())..failLoad = true;
      final m = manager(store);
      expect(await m.hasValidSession(), isFalse);
      store.failLoad = false;
      expect(await m.hasValidSession(), isTrue);
    });

    test('signOut clears memory and storage', () async {
      final store = InMemorySessionStore(session());
      final m = manager(store);
      expect(await m.hasValidSession(), isTrue);
      await m.signOut();
      expect(await m.hasValidSession(), isFalse);
      expect(store.stored, isNull);
    });

    test('signOut with a storage error: signed out now, error reported',
        () async {
      final store = InMemorySessionStore(session())..failClear = true;
      final m = manager(store);
      expect(await m.hasValidSession(), isTrue);
      await expectLater(m.signOut(), throwsA(isA<StateError>()));
      expect(await m.hasValidSession(), isFalse);
    });
  });

  group('auth services', () {
    test('mock issues a 30-day development session', () async {
      final svc = MockAuthService(delay: Duration.zero, now: () => t0);
      final s = await svc.createSession('+213555014892');
      expect(s.isDevelopment, isTrue);
      expect(s.token, isNull);
      expect(s.expiresAt, t0.add(const Duration(days: 30)));
    });

    test('unconfigured service never pretends to send or verify', () async {
      const svc = UnconfiguredAuthService();
      expect(svc.isMock, isFalse);
      await expectLater(svc.requestOtp('+213555014892'),
          throwsA(isA<AuthNotConfiguredException>()));
      await expectLater(svc.verifyOtp('+213555014892', '123456'),
          throwsA(isA<AuthNotConfiguredException>()));
      await expectLater(svc.createSession('+213555014892'),
          throwsA(isA<AuthNotConfiguredException>()));
    });
  });

  group('routeAfterAuthentication', () {
    test('new device -> onboarding', () {
      expect(routeAfterAuthentication(verifiedPhone: '+2131', savedPhone: null),
          '/permissions');
    });
    test('same phone -> home', () {
      expect(routeAfterAuthentication(verifiedPhone: '+2131', savedPhone: '+2131'),
          '/home');
    });
    test('different phone -> blocked (null)', () {
      expect(routeAfterAuthentication(verifiedPhone: '+2132', savedPhone: '+2131'),
          isNull);
    });
  });
}
