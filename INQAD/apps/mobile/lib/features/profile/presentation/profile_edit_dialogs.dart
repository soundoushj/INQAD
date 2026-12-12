import 'package:flutter/material.dart';

import '../../registration/domain/registration_models.dart';
import '../../registration/domain/registration_validators.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' //
];

Widget _dialog(String title, GlobalKey<FormState> form, List<Widget> fields,
        BuildContext context, VoidCallback onSave) =>
    AlertDialog(
      title: Text(title),
      content: Form(
          key: form,
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: fields))),
      actions: [
        TextButton(
            key: const Key('edit_cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            key: const Key('edit_save'),
            onPressed: onSave,
            child: const Text('Save')),
      ],
    );

/// Edits name, date of birth, gender, nationality, ID number and email.
/// The phone number is the verified login number and is never edited here.
class EditPersonalDialog extends StatefulWidget {
  const EditPersonalDialog({super.key, required this.info});
  final PersonalInfo info;

  @override
  State<EditPersonalDialog> createState() => _EditPersonalState();
}

class _EditPersonalState extends State<EditPersonalDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.info.fullName);
  late final _nat = TextEditingController(text: widget.info.nationality);
  late final _id = TextEditingController(text: widget.info.idNumber);
  late final _email = TextEditingController(text: widget.info.email);
  late final _wilaya = TextEditingController(text: widget.info.wilaya);
  late final _commune = TextEditingController(text: widget.info.commune);
  late DateTime? _dob = widget.info.dateOfBirth;
  late Gender? _gender = widget.info.gender;
  String? _dobError;

  @override
  void dispose() {
    for (final c in [_name, _nat, _id, _email, _wilaya, _commune]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: _dob ?? DateTime(now.year - 30),
        firstDate: DateTime(now.year - 120),
        lastDate: now);
    if (d != null) setState(() => _dob = d);
  }

  void _save() {
    final dobError = RegistrationValidators.dateOfBirth(_dob, DateTime.now());
    setState(() => _dobError = dobError);
    if (!_form.currentState!.validate() || dobError != null) return;
    Navigator.pop(
        context,
        PersonalInfo(
          fullName: _name.text.trim(),
          dateOfBirth: _dob,
          gender: _gender,
          nationality: _nat.text.trim(),
          phone: widget.info.phone,
          email: _email.text.trim(),
          idNumber: _id.text.trim(),
          wilaya: _wilaya.text.trim(),
          commune: _commune.text.trim(),
        ));
  }

  @override
  Widget build(BuildContext context) => _dialog('Edit personal information',
      _form, [
        TextFormField(
            key: const Key('edit_name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: RegistrationValidators.fullName),
        const SizedBox(height: 8),
        InkWell(
          key: const Key('edit_dob'),
          onTap: _pickDob,
          child: InputDecorator(
            decoration: InputDecoration(
                labelText: 'Date of birth', errorText: _dobError),
            child: Text(_dob == null
                ? 'Select'
                : '${_dob!.day} ${_months[_dob!.month - 1]} ${_dob!.year}'),
          ),
        ),
        DropdownButtonFormField<Gender>(
          key: const Key('edit_gender'),
          value: _gender,
          decoration: const InputDecoration(labelText: 'Gender'),
          items: [
            for (final g in Gender.values)
              DropdownMenuItem(value: g, child: Text(g.label))
          ],
          onChanged: (g) => _gender = g,
          validator: (g) => g == null ? 'Select your gender.' : null,
        ),
        TextFormField(
            key: const Key('edit_nationality'),
            controller: _nat,
            decoration: const InputDecoration(labelText: 'Nationality'),
            validator: (v) => RegistrationValidators.requiredText(
                v, 'Enter your nationality.')),
        TextFormField(
            key: const Key('edit_id'),
            controller: _id,
            decoration:
                const InputDecoration(labelText: 'ID number (optional)')),
        TextFormField(
            key: const Key('edit_email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email (optional)'),
            validator: RegistrationValidators.email),
        TextFormField(
            key: const Key('edit_wilaya'),
            controller: _wilaya,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Wilaya')),
        TextFormField(
            key: const Key('edit_commune'),
            controller: _commune,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Commune')),
      ], context, _save);
}

/// Edits the four family counts. Listed members are kept unchanged.
class EditFamilyDialog extends StatefulWidget {
  const EditFamilyDialog({super.key, required this.info});
  final FamilyInfo info;

  @override
  State<EditFamilyDialog> createState() => _EditFamilyState();
}

class _EditFamilyState extends State<EditFamilyDialog> {
  final _form = GlobalKey<FormState>();
  late final _c = [
    widget.info.membersCount,
    widget.info.childrenCount,
    widget.info.elderlyCount,
    widget.info.disabilitiesCount,
  ].map((n) => TextEditingController(text: '$n')).toList();
  String? _error;

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final n = [for (final c in _c) int.parse(c.text.trim())];
    final err = RegistrationValidators.familyComposition(
        members: n[0], children: n[1], elderly: n[2], disabled: n[3]);
    setState(() => _error = err);
    if (err != null) return;
    Navigator.pop(
        context,
        FamilyInfo(
          membersCount: n[0],
          childrenCount: n[1],
          elderlyCount: n[2],
          disabilitiesCount: n[3],
          members: widget.info.members,
        ));
  }

  @override
  Widget build(BuildContext context) {
    const labels = ['Total members', 'Children', 'Elderly', 'Disability'];
    return _dialog('Edit family information', _form, [
      for (var i = 0; i < 4; i++)
        TextFormField(
          key: Key('edit_family_$i'),
          controller: _c[i],
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: labels[i]),
          validator: (v) =>
              RegistrationValidators.count(v, min: i == 0 ? 1 : 0),
        ),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ], context, _save);
  }
}

/// Edits the medical fields. SENSITIVE: values are never logged.
class EditMedicalDialog extends StatefulWidget {
  const EditMedicalDialog({super.key, required this.info});
  final MedicalInfo info;

  @override
  State<EditMedicalDialog> createState() => _EditMedicalState();
}

class _EditMedicalState extends State<EditMedicalDialog> {
  final _form = GlobalKey<FormState>();
  late final _allergies = TextEditingController(text: widget.info.allergies);
  late final _conditions = TextEditingController(text: widget.info.conditions);
  late final _meds = TextEditingController(text: widget.info.medications);
  late final _needs = TextEditingController(text: widget.info.specialNeeds);
  late BloodType? _blood = widget.info.bloodType;

  @override
  void dispose() {
    for (final c in [_allergies, _conditions, _meds, _needs]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() => Navigator.pop(
      context,
      MedicalInfo(
        bloodType: _blood,
        conditions: _conditions.text.trim(),
        allergies: _allergies.text.trim(),
        medications: _meds.text.trim(),
        specialNeeds: _needs.text.trim(),
        declinedToProvide: widget.info.declinedToProvide,
      ));

  @override
  Widget build(BuildContext context) => _dialog('Edit medical information',
      _form, [
        DropdownButtonFormField<BloodType?>(
          key: const Key('edit_blood'),
          value: _blood,
          decoration:
              const InputDecoration(labelText: 'Blood type (optional)'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Not provided')),
            for (final b in BloodType.values)
              DropdownMenuItem(value: b, child: Text(b.label))
          ],
          onChanged: (b) => _blood = b,
        ),
        TextFormField(
            key: const Key('edit_allergies'),
            controller: _allergies,
            decoration: const InputDecoration(labelText: 'Allergies')),
        TextFormField(
            key: const Key('edit_conditions'),
            controller: _conditions,
            decoration: const InputDecoration(labelText: 'Medical conditions')),
        TextFormField(
            key: const Key('edit_medications'),
            controller: _meds,
            decoration: const InputDecoration(labelText: 'Medications')),
        TextFormField(
            key: const Key('edit_needs'),
            controller: _needs,
            decoration: const InputDecoration(labelText: 'Special needs')),
      ], context, _save);
}
