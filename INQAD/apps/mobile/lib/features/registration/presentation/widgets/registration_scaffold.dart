import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/status_pill.dart';

/// Shared frame for the 4 registration steps.
class RegistrationScaffold extends StatelessWidget {
  const RegistrationScaffold({
    super.key,
    required this.step,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.nextLabel,
    required this.onNext,
    this.onBack,
    this.nextIcon = Icons.arrow_forward,
  });

  static const int totalSteps = 4;
  final int step; // 1-based
  final String title, subtitle, nextLabel;
  final Widget child;
  final VoidCallback? onNext; // null = disabled
  final VoidCallback? onBack;
  final IconData nextIcon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Beneficiary Registration',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: AppColors.navy)),
                  ),
                  StatusPill('Step $step of $totalSteps'),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 1; i <= totalSteps; i++)
                    Expanded(
                      child: Container(
                        height: 6,
                        margin: EdgeInsets.only(right: i < totalSteps ? 6 : 0),
                        decoration: BoxDecoration(
                          color:
                              i <= step ? AppColors.primary : AppColors.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 20, bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(
                                  color: AppColors.navy,
                                  fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(subtitle,
                          style: const TextStyle(color: AppColors.textMuted)),
                      const SizedBox(height: 16),
                      child,
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  if (onBack != null) ...[
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(96, 56),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16))),
                      onPressed: onBack,
                      child: const Text('Back'),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onNext,
                      icon: Icon(nextIcon),
                      label: Text(nextLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
