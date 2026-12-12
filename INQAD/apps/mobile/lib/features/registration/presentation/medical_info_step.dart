import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/registration_models.dart';
import '../registration_providers.dart';
import 'widgets/registration_scaffold.dart';

/// Sensitive data: all fields optional, never logged.
class MedicalInfoStep extends ConsumerStatefulWidget {
  const MedicalInfoStep(
      {super.key,
      required this.onNext,
      required this.onBack,
      this.nextLabel = 'Next: Review'});
  final VoidCallback onNext, onBack;
  final String nextLabel;

  @override
  ConsumerState<MedicalInfoStep> createState() => _MedicalInfoStepState();
}

class _MedicalInfoStepState extends ConsumerState<MedicalInfoStep> {
  late final TextEditingController _conditions,
      _allergies,
      _medications,
      _needs;
  BloodType? _blood;
  bool _declined = false;

  @override
  void initState() {
    super.initState();
    final m = ref.read(registrationDraftProvider).medical;
    _conditions = TextEditingController(text: m.conditions);
    _allergies = TextEditingController(text: m.allergies);
    _medications = TextEditingController(text: m.medications);
    _needs = TextEditingController(text: m.specialNeeds);
    _blood = m.bloodType;
    _declined = m.declinedToProvide;
  }

  @override
  void dispose() {
    for (final c in [_conditions, _allergies, _medications, _needs]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    ref.read(registrationDraftProvider.notifier).saveMedical(MedicalInfo(
          bloodType: _blood,
          conditions: _conditions.text.trim(),
          allergies: _allergies.text.trim(),
          medications: _medications.text.trim(),
          specialNeeds: _needs.text.trim(),
          declinedToProvide: _declined,
        ));
  }

  Widget _field(String key, String label, TextEditingController c,
      {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextFormField(
        key: Key(key),
        controller: c,
        maxLength: 300,
        decoration:
            InputDecoration(labelText: label, hintText: hint, counterText: ''),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RegistrationScaffold(
      step: 3,
      title: '3. Medical Information',
      subtitle: 'Optional. Only used by emergency responders.',
      nextLabel: widget.nextLabel,
      onNext: () {
        _save();
        widget.onNext();
      },
      onBack: () {
        _save();
        widget.onBack();
      },
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              DropdownButtonFormField<BloodType?>(
                key: const Key('blood_type'),
                initialValue: _blood,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Blood type'),
                items: [
                  const DropdownMenuItem<BloodType?>(
                      value: null, child: Text('Not specified')),
                  for (final b in BloodType.values)
                    DropdownMenuItem<BloodType?>(
                        value: b, child: Text(b.label)),
                ],
                onChanged: (v) => setState(() => _blood = v),
              ),
              _field('conditions', 'Medical conditions', _conditions),
              _field('allergies', 'Allergies', _allergies),
              _field('medications', 'Current medications', _medications),
              _field('special_needs', 'Disabilities or special medical needs',
                  _needs,
                  hint: 'Optional'),
              CheckboxListTile(
                key: const Key('prefer_not'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _declined,
                onChanged: (v) => setState(() => _declined = v ?? false),
                title: const Text(
                    'I prefer not to provide certain medical information '
                    'at this time.',
                    style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
