import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class StatusPill extends StatelessWidget {
  const StatusPill(this.text,
      {super.key, this.background = AppColors.infoBg, this.foreground = AppColors.primary});
  final String text;
  final Color background, foreground;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
            color: background, borderRadius: BorderRadius.circular(20)),
        child: Text(text,
            style: TextStyle(
                color: foreground, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}
