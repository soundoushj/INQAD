import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../profile/profile_providers.dart';
import '../../registration/registration_providers.dart';
import '../auth_providers.dart';
import '../domain/post_auth_route.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  bool _ready = false; // true = no valid session: show "Get Started"

  @override
  void initState() {
    super.initState();
    _decide();
  }

  /// Authentication is ALWAYS required: a saved profile alone never opens
  /// the app. Only a valid, unexpired session does.
  Future<void> _decide() async {
    String? target;
    try {
      final sessions = ref.read(sessionManagerProvider);
      final session = await sessions.currentSession();
      if (session != null) {
        final saved = await ref.read(profileRepositoryProvider).savedPhone();
        target = routeAfterAuthentication(
            verifiedPhone: session.phone, savedPhone: saved);
        if (target == null) {
          await sessions.signOut(); // session belongs to someone else's data
        } else if (target == '/permissions') {
          ref.read(registrationDraftProvider.notifier).setPhone(session.phone);
        }
      }
    } catch (_) {
      target = null; // fail closed: ask the user to sign in
    }
    if (!mounted) return;
    if (target != null) {
      context.go(target);
    } else {
      setState(() => _ready = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: const Icon(Icons.health_and_safety,
                    color: Colors.white, size: 52),
              ),
              const SizedBox(height: 20),
              Text(AppConstants.appName,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: AppColors.navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('Help is just one tap away.',
                  style: TextStyle(color: AppColors.textMuted)),
              const Spacer(),
              if (_ready)
                FilledButton.icon(
                  onPressed: () => context.go('/login'),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Get Started'),
                )
              else
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 10),
                    Text('Preparing your emergency profile...',
                        style: TextStyle(color: AppColors.textMuted)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
