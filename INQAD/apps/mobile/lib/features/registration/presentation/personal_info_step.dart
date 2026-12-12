import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/age_utils.dart';
import '../../../core/utils/phone_validator.dart';
import '../domain/registration_models.dart';
import '../domain/registration_validators.dart';
import '../registration_providers.dart';
import 'widgets/registration_scaffold.dart';

class PersonalInfoStep extends ConsumerStatefulWidget {
  const PersonalInfoStep(
      {super.key,
      required this.onNext,
      this.onBack,
      this.nextLabel = 'Next: Family'});
  final VoidCallback onNext;
  final VoidCallback? onBack; // only when editing from Review
  final String nextLabel;

  @override
  ConsumerState<PersonalInfoStep> createState() => _PersonalInfoStepState();
}

class _PersonalInfoStepState extends ConsumerState<PersonalInfoStep> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _dobCtrl;
  late final TextEditingController _nationality;
  late final TextEditingController _email;
  late final TextEditingController _idNumber;
  late final TextEditingController _wilaya;
  late final TextEditingController _commune;
  DateTime? _dob;
  Gender? _gender;

  @override
  void initState() {
    super.initState();
    final p = ref.read(registrationDraftProvider).personal;
    _name = TextEditingController(text: p.fullName);
    _dob = p.dateOfBirth;
    _dobCtrl =
        TextEditingController(text: _dob == null ? '' : formatIsoDate(_dob!));
    _gender = p.gender;
    // Default nationality prefilled (editable), as in the design.
    _nationality = TextEditingController(
        text: p.nationality.isEmpty ? 'Algerian' : p.nationality);
    _email = TextEditingController(text: p.email);
    _idNumber = TextEditingController(text: p.idNumber);
    _wilaya = TextEditingController(text: p.wilaya);
    _commune = TextEditingController(text: p.commune);
  }

  @override
  void dispose() {
    for (final c in [
      _name, _dobCtrl, _nationality, _email, _idNumber, _wilaya, _commune
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 30, 1, 1),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null) {
      setState(() {
        _dob = picked;
        _dobCtrl.text = formatIsoDate(picked);
      });
    }
  }

  void _next() {
    if (!_formKey.currentState!.validate()) return;
    final phone = ref.read(registrationDraftProvider).personal.phone;
    ref.read(registrationDraftProvider.notifier).savePersonal(PersonalInfo(
          fullName: _name.text.trim(),
          dateOfBirth: _dob,
          gender: _gender,
          nationality: _nationality.text.trim(),
          phone: phone,
          email: _email.text.trim(),
          idNumber: _idNumber.text.trim(),
          wilaya: _wilaya.text.trim(),
          commune: _commune.text.trim(),
        ));
    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final phone = ref.watch(registrationDraftProvider).personal.phone;
    final age = ageFromDob(_dob, DateTime.now());
    return RegistrationScaffold(
      step: 1,
      title: '1. Personal Information',
      subtitle: 'Basic identity details for your emergency file.',
      nextLabel: widget.nextLabel,
      onNext: _next,
      onBack: widget.onBack,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                TextFormField(
                  key: const Key('full_name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  validator: RegistrationValidators.fullName,
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        key: const Key('dob'),
                        controller: _dobCtrl,
                        readOnly: true,
                        onTap: _pickDob,
                        decoration: const InputDecoration(
                            labelText: 'Date of birth',
                            suffixIcon: Icon(Icons.calendar_today_outlined)),
                        validator: (_) => RegistrationValidators.dateOfBirth(
                            _dob, DateTime.now()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                            labelText: 'Age', filled: true,
                            fillColor: AppColors.background),
                        child: Text(age == null ? '-' : '$age yrs',
                            key: const Key('age_text')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<Gender>(
                        key: const Key('gender'),
                        initialValue: _gender,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Gender'),
                        items: [
                          for (final g in Gender.values)
                            DropdownMenuItem(value: g, child: Text(g.label)),
                        ],
                        onChanged: (v) => setState(() => _gender = v),
                        validator: (v) =>
                            v == null ? 'Select a gender.' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        key: const Key('nationality'),
                        controller: _nationality,
                        textCapitalization: TextCapitalization.words,
                        decoration:
                            const InputDecoration(labelText: 'Nationality'),
                        validator: (v) => RegistrationValidators.requiredText(
                            v, 'Enter nationality.'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('wilaya'),
                        controller: _wilaya,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                            labelText: 'Wilaya', hintText: 'e.g. Béjaïa'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        key: const Key('commune'),
                        controller: _commune,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                            labelText: 'Commune', hintText: 'e.g. Akbou'),
                      ),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                      'Your municipality (APC) receives your alerts and requests.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ),
                const SizedBox(height: 14),
                InputDecorator(
                  decoration: const InputDecoration(
                      labelText: 'Phone number (verified)',
                      filled: true,
                      fillColor: AppColors.background),
                  child: Text(
                      phone.isEmpty ? '-' : PhoneValidator.formatDz(phone),
                      key: const Key('phone_text')),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('email'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration:
                      const InputDecoration(labelText: 'Email (optional)'),
                  validator: RegistrationValidators.email,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('id_number'),
                  controller: _idNumber,
                  decoration:
                      const InputDecoration(labelText: 'ID number (optional)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
