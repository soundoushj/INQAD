import 'package:go_router/go_router.dart';

import '../features/authentication/presentation/login_screen.dart';
import '../features/authentication/presentation/otp_screen.dart';
import '../features/authentication/presentation/splash_screen.dart';
import '../features/contacts/presentation/contacts_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/permissions/presentation/permissions_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/registration/presentation/registration_screen.dart';
import '../shared/widgets/main_shell.dart';

const Set<String> _publicRoutes = {'/splash', '/login', '/otp'};

/// Tab order follows the UI screenshots: Contacts | Home | Profile.
/// Onboarding routes live outside the shell.
///
/// [isAuthenticated]: when given, every route except splash/login/otp needs a
/// valid session, otherwise the user is sent to `/login`. The app always
/// passes it; tests may omit it to open a screen directly.
GoRouter createAppRouter({
  String initialLocation = '/splash',
  Future<bool> Function()? isAuthenticated,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    redirect: isAuthenticated == null
        ? null
        : (context, state) async {
            if (_publicRoutes.contains(state.matchedLocation)) return null;
            return await isAuthenticated() ? null : '/login';
          },
    routes: [
      GoRoute(path: '/splash', builder: (c, s) => const SplashScreen()),
      GoRoute(path: '/login', builder: (c, s) => const LoginScreen()),
      GoRoute(
        path: '/otp',
        builder: (c, s) => OtpScreen(phone: (s.extra as String?) ?? ''),
      ),
      GoRoute(
          path: '/permissions',
          builder: (c, s) => const PermissionsScreen()),
      GoRoute(
          path: '/register',
          builder: (c, s) => const RegistrationScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
                path: '/contacts',
                builder: (c, s) => const ContactsScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (c, s) => const HomeScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
                path: '/profile', builder: (c, s) => const ProfileScreen()),
          ]),
        ],
      ),
    ],
  );
}
