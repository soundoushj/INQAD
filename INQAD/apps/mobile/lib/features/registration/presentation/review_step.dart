import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/age_utils.dart';
import '../../../core/utils/phone_validator.dart';
import '../domain/registration_models.dart';
import '../registration_providers.dart';
import 'widgets/registration_scaffold.dart';
import '../../sync/sync_coordinator.dart';

class ReviewStep extends ConsumerStatefulWidget {
  const ReviewStep(
      {super.key,
      required this.onEdit,
      required this.onBack,
      required this.onDone});

  /// 0 = personal, 1 = family, 2 = medical
  final void Function(int step) onEdit;
  final VoidCallback onBack, onDone;

  @override
  ConsumerState<ReviewStep> createState() => _ReviewStepState();
}

class _ReviewStepState extends ConsumerState<ReviewStep> {
  bool _consent = false;
  bool _submitting = false;
  String? _error;

  Future<void> _confirm() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(registrationRepositoryProvider)
          .submit(ref.read(registrationDraftProvider));
      ref.read(syncCoordinatorProvider.notifier).syncNow();
      if (!mounted) return;
      widget.onDone();
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Could not save your registration. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _personalSummary(PersonalInfo p) {
    final age = ageFromDob(p.dateOfBirth, DateTime.now());
    return [
      p.fullName,
      if (age != null) '$age yrs',
      if (p.phone.isNotEmpty) PhoneValidator.formatDz(p.phone),
      if (p.commune.isNotEmpty || p.wilaya.isNotEmpty)
        [p.commune, p.wilaya].where((x) => x.isNotEmpty).join(', '),
    ].join(' · ');
  }

  String _familySummary(FamilyInfo f) {
    final n = f.membersCount;
    return '$n ${n == 1 ? 'member' : 'members'} '
        '(${f.childrenCount} children, ${f.elderlyCount} elderly)';
  }

  String _medicalSummary(MedicalInfo m) {
    final parts = [
      if (m.bloodType != null) 'Blood ${m.bloodType!.label}',
      if (m.conditions.isNotEmpty) m.conditions,
      if (m.allergies.isNotEmpty) 'Allergies: ${m.allergies}',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return m.declinedToProvide ? 'Chosen not to provide' : 'Nothing provided';
  }

  Widget _section(String title, String summary, String keyName, int step) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: AppColors.navy)),
                    const SizedBox(height: 4),
                    Text(summary,
                        style: const TextStyle(color: AppColors.textMuted)),
                  ],
                ),
              ),
              TextButton(
                key: Key(keyName),
                style: TextButton.styleFrom(
                    backgroundColor: AppColors.infoBg,
                    foregroundColor: AppColors.primary),
                onPressed: _submitting ? null : () => widget.onEdit(step),
                child: const Text('Edit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(registrationDraftProvider);
    final notice = ref.watch(registrationRepositoryProvider).reviewNotice;
    return RegistrationScaffold(
      step: 4,
      title: '4. Review & Confirm',
      subtitle: 'Check your file before saving. You can edit any section anytime.',
      nextLabel: _submitting ? 'Saving...' : 'Confirm Registration',
      nextIcon: Icons.check_circle_outline,
      onNext: (_consent && !_submitting) ? _confirm : null,
      onBack: _submitting ? null : widget.onBack,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notice.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: AppColors.infoBg,
                  borderRadius: BorderRadius.circular(14)),
              child: Text(notice,
                  style: const TextStyle(
                      color: AppColors.primary, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
          ],
          _section('Personal Info', _personalSummary(draft.personal),
              'edit_personal', 0),
          _section('Family', _familySummary(draft.family), 'edit_family', 1),
          _section('Medical', _medicalSummary(draft.medical), 'edit_medical',
              2),
          // Material (not Container) so the ListTile ink/background is visible.
          Material(
            color: AppColors.infoBg,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: CheckboxListTile(
              key: const Key('consent'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              controlAffinity: ListTileControlAffinity.leading,
              value: _consent,
              onChanged:
                  _submitting ? null : (v) => setState(() => _consent = v ?? false),
              title: const Text(
                  'I confirm this information is accurate and consent to its '
                  'use by relief responders during an emergency.',
                  style: TextStyle(color: AppColors.primary, fontSize: 13)),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
