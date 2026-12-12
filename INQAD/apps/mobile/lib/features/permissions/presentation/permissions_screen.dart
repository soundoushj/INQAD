import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/permissions/permission_providers.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/theme/app_colors.dart';

class _Step {
  const _Step({
    required this.permission,
    required this.heading,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.cardTitle,
    required this.cardText,
    required this.rowTitle,
    required this.rowSubtitle,
    required this.banner,
    required this.button,
    required this.footnote,
  });
  final AppPermission permission;
  final String heading, subtitle, cardTitle, cardText;
  final String rowTitle, rowSubtitle, banner, button, footnote;
  final IconData icon;
  final Color iconBg;
}

const _steps = <_Step>[
  _Step(
    permission: AppPermission.location,
    heading: 'Device Permissions',
    subtitle:
        'We ask for each permission one by one and explain why it is needed.',
    icon: Icons.location_on,
    iconBg: AppColors.infoBg,
    cardTitle: '1. Location (Localisation)',
    cardText: 'To share your exact position with relief administration '
        'during an emergency SOS alert.',
    rowTitle: 'Location',
    rowSubtitle: 'Emergency GPS sharing',
    banner: 'Your location and device permissions are used strictly for '
        'emergency relief and never shared with third parties.',
    button: 'Allow Location',
    footnote: 'You can continue without it, but alerts will lack GPS.',
  ),
  _Step(
    permission: AppPermission.wifi,
    heading: 'Wi-Fi Access',
    subtitle: 'Used only when a feature needs network connectivity '
        'information.',
    icon: Icons.wifi,
    iconBg: AppColors.tealBg,
    cardTitle: '2. Wi-Fi Connectivity',
    cardText: 'Lets Connected Relief detect whether a connection is '
        'available so queued SOS alerts and detailed requests send '
        'automatically when one is found.',
    rowTitle: 'Wi-Fi',
    rowSubtitle: 'Network connectivity check',
    banner: 'We never track your browsing or network history. Network '
        'status is checked only to deliver emergency alerts reliably.',
    button: 'Allow Wi-Fi',
    footnote: 'Required to continue to the next step',
  ),
  _Step(
    permission: AppPermission.bluetooth,
    heading: 'Bluetooth Access',
    subtitle: 'Used only when a nearby-device communication feature is '
        'available.',
    icon: Icons.bluetooth,
    iconBg: AppColors.infoBg,
    cardTitle: '3. Bluetooth Nearby Support',
    cardText: 'Will enable nearby-device communication when cellular and '
        'Wi-Fi networks are unavailable during a disaster. '
        'Not available yet in this version.',
    rowTitle: 'Bluetooth',
    rowSubtitle: 'Nearby-device relief support',
    banner: 'Bluetooth will be used only for authorized emergency '
        'nearby-device features and can be turned off anytime in settings.',
    button: 'Allow Bluetooth',
    footnote: 'Required to continue to registration',
  ),
];

class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> {
  int _index = 0;
  final Map<AppPermission, PermissionOutcome> _results = {};
  bool _busy = false;
  String? _error;

  void _next() {
    if (_index < _steps.length - 1) {
      setState(() {
        _index++;
        _error = null;
      });
    } else {
      context.go('/register');
    }
  }

  void _back() => setState(() {
        _index--;
        _error = null;
      });

  Future<void> _allow() async {
    final step = _steps[_index];
    final svc = ref.read(permissionServiceProvider);
    if (_results[step.permission] == PermissionOutcome.permanentlyDenied) {
      await svc.openSettings();
      return;
    }
    setState(() => _busy = true);
    PermissionOutcome outcome;
    try {
      outcome = await svc.request(step.permission);
    } catch (_) {
      outcome = PermissionOutcome.denied;
    }
    if (!mounted) return;
    _results[step.permission] = outcome;
    setState(() => _busy = false);
    switch (outcome) {
      case PermissionOutcome.granted:
      case PermissionOutcome.unsupported:
        _next();
      case PermissionOutcome.denied:
        setState(() => _error = '${step.rowTitle} permission was denied. '
            'Features that need it will be limited until you allow it.');
      case PermissionOutcome.permanentlyDenied:
        setState(() => _error = '${step.rowTitle} permission is blocked. '
            'Open app settings to allow it, or continue without it.');
    }
  }

  ({String text, Color bg, Color fg}) _status(int i) {
    final r = _results[_steps[i].permission];
    if (r == PermissionOutcome.granted) {
      return (text: 'Allowed', bg: AppColors.successBg, fg: AppColors.success);
    }
    if (r == PermissionOutcome.denied ||
        r == PermissionOutcome.permanentlyDenied) {
      return (text: 'Denied', bg: AppColors.infoBg, fg: AppColors.primary);
    }
    if (r == PermissionOutcome.unsupported) {
      return (text: 'Later', bg: AppColors.background, fg: AppColors.textMuted);
    }
    if (i == _index) {
      return (text: 'Current', bg: AppColors.infoBg, fg: AppColors.primary);
    }
    if (i == _index + 1) {
      return (text: 'Next', bg: AppColors.background, fg: AppColors.textMuted);
    }
    return (text: 'Pending', bg: AppColors.background, fg: AppColors.textMuted);
  }

  Widget _pill(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(t,
            style: TextStyle(
                color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    final theme = Theme.of(context);
    final blocked =
        _results[step.permission] == PermissionOutcome.permanentlyDenied;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            children: [
              Row(
                children: [
                  if (_index > 0)
                    IconButton(
                        onPressed: _busy ? null : _back,
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back)),
                  const Text('Permissions Setup',
                      style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700)),
                  const Spacer(),
                  _pill('Step ${_index + 1} of ${_steps.length}',
                      AppColors.infoBg, AppColors.primary),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    Expanded(
                      child: Container(
                        height: 6,
                        margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
                        decoration: BoxDecoration(
                          color: i <= _index
                              ? AppColors.primary
                              : AppColors.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(step.heading,
                          style: theme.textTheme.headlineSmall?.copyWith(
                              color: AppColors.navy,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(step.subtitle,
                          style: const TextStyle(color: AppColors.textMuted)),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              children: [
                                CircleAvatar(
                                    radius: 30,
                                    backgroundColor: step.iconBg,
                                    child: Icon(step.icon,
                                        color: AppColors.primary, size: 30)),
                                const SizedBox(height: 12),
                                Text(step.cardTitle,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy)),
                                const SizedBox(height: 8),
                                Text(step.cardText,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        color: AppColors.textMuted,
                                        height: 1.4)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          children: [
                            for (var i = 0; i < _steps.length; i++) ...[
                              ListTile(
                                leading: Icon(
                                    _steps[i].icon == Icons.location_on
                                        ? Icons.location_on_outlined
                                        : _steps[i].icon,
                                    color: AppColors.primary),
                                title: Text(_steps[i].rowTitle,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                subtitle: Text(_steps[i].rowSubtitle),
                                trailing: Builder(builder: (_) {
                                  final s = _status(i);
                                  return _pill(s.text, s.bg, s.fg);
                                }),
                              ),
                              if (i < _steps.length - 1)
                                const Divider(height: 1),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: AppColors.infoBg,
                            borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.shield_outlined,
                                size: 18, color: AppColors.primary),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(step.banner,
                                    style: const TextStyle(
                                        color: AppColors.primary))),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!,
                            style: TextStyle(color: theme.colorScheme.error)),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _allow,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_circle_outline),
                label: Text(blocked ? 'Open app settings' : step.button),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                  onPressed: _busy ? null : _next,
                  child: const Text('Continue without this permission'),
                ),
              ],
              const SizedBox(height: 8),
              Text(step.footnote,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
