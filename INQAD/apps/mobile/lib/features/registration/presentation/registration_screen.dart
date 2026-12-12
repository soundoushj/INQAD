import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'family_info_step.dart';
import 'medical_info_step.dart';
import 'personal_info_step.dart';
import 'review_step.dart';

/// Hosts the 4 registration steps: Personal, Family, Medical, Review.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  static const int _review = 3;
  int _step = 0;

  /// True after tapping Edit on the Review step: after saving, return to Review.
  bool _fromReview = false;

  void _go(int step) => setState(() => _step = step);
  void _next(int from) => _go(_fromReview ? _review : from + 1);
  void _back(int from) => _go(_fromReview ? _review : from - 1);

  void _edit(int step) {
    _fromReview = true;
    _go(step);
  }

  @override
  Widget build(BuildContext context) {
    final label = _fromReview ? 'Save & Review' : null;
    switch (_step) {
      case 0:
        return PersonalInfoStep(
          onNext: () => _next(0),
          onBack: _fromReview ? () => _go(_review) : null,
          nextLabel: label ?? 'Next: Family',
        );
      case 1:
        return FamilyInfoStep(
          onNext: () => _next(1),
          onBack: () => _back(1),
          nextLabel: label ?? 'Next: Medical',
        );
      case 2:
        return MedicalInfoStep(
          onNext: () => _next(2),
          onBack: () => _back(2),
          nextLabel: label ?? 'Next: Review',
        );
      default:
        return ReviewStep(
          onEdit: _edit,
          onBack: () {
            _fromReview = false;
            _go(2);
          },
          onDone: () => context.go('/home'),
        );
    }
  }
}
