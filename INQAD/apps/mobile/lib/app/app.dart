import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_theme.dart';
import '../features/authentication/auth_providers.dart';
import '../features/sync/sync_coordinator.dart';
import 'router.dart';

class ConnectedReliefApp extends ConsumerStatefulWidget {
  const ConnectedReliefApp({super.key, this.router});

  /// Tests can inject a router starting at another location.
  final GoRouter? router;

  @override
  ConsumerState<ConnectedReliefApp> createState() =>
      _ConnectedReliefAppState();
}

class _ConnectedReliefAppState extends ConsumerState<ConnectedReliefApp> {
  late final GoRouter _router = widget.router ??
      createAppRouter(
        isAuthenticated: () =>
            ref.read(sessionManagerProvider).hasValidSession(),
      );

  @override
  Widget build(BuildContext context) {
    // Keeps the offline-first sync running for the whole app lifetime.
    ref.watch(syncCoordinatorProvider);
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      routerConfig: _router,
    );
  }
}
