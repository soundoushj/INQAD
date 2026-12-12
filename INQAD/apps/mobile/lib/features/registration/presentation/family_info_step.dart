import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/status_pill.dart';
import '../domain/registration_models.dart';
import '../domain/registration_validators.dart';
import '../registration_providers.dart';
import 'widgets/registration_scaffold.dart';

class FamilyInfoStep extends ConsumerStatefulWidget {
  const FamilyInfoStep(
      {super.key,
      required this.onNext,
      required this.onBack,
      this.nextLabel = 'Next: Medical'});
  final VoidCallback onNext, onBack;
  final String nextLabel;

  @override
  ConsumerState<FamilyInfoStep> createState() => _FamilyInfoStepState();
}

class _FamilyInfoStepState extends ConsumerState<FamilyInfoStep> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _members, _children, _elderly, _disabled;
  late List<FamilyMember> _list;
  String? _compositionError;

  @override
  void initState() {
    super.initState();
    final f = ref.read(registrationDraftProvider).family;
    _members = TextEditingController(text: '${f.membersCount}');
    _children = TextEditingController(text: '${f.childrenCount}');
    _elderly = TextEditingController(text: '${f.elderlyCount}');
    _disabled = TextEditingController(text: '${f.disabilitiesCount}');
    _list = List.of(f.members);
  }

  @override
  void dispose() {
    for (final c in [_members, _children, _elderly, _disabled]) {
      c.dispose();
    }
    super.dispose();
  }

  int _n(TextEditingController c, int fallback) =>
      int.tryParse(c.text.trim()) ?? fallback;

  void _save() {
    ref.read(registrationDraftProvider.notifier).saveFamily(FamilyInfo(
          membersCount: _n(_members, 1),
          childrenCount: _n(_children, 0),
          elderlyCount: _n(_elderly, 0),
          disabilitiesCount: _n(_disabled, 0),
          members: List.unmodifiable(_list),
        ));
  }

  void _next() {
    if (!_formKey.currentState!.validate()) return;
    final error = RegistrationValidators.familyComposition(
      members: _n(_members, 1),
      children: _n(_children, 0),
      elderly: _n(_elderly, 0),
      disabled: _n(_disabled, 0),
    );
    setState(() => _compositionError = error);
    if (error != null) return;
    _save();
    widget.onNext();
  }

  void _back() {
    _save(); // keep what was typed, even if incomplete
    widget.onBack();
  }

  Future<void> _editMember([FamilyMember? existing]) async {
    final result = await showModalBottomSheet<FamilyMember>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MemberSheet(initial: existing),
    );
    if (result == null) return;
    setState(() {
      final i = _list.indexWhere((m) => m.id == result.id);
      if (i >= 0) {
        _list[i] = result;
      } else {
        _list.add(result);
      }
    });
  }

  Widget _countField(String key, String label, TextEditingController c,
      {int min = 0}) {
    return TextFormField(
      key: Key(key),
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 2,
      decoration: InputDecoration(labelText: label, counterText: ''),
      validator: (v) => RegistrationValidators.count(v, min: min),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RegistrationScaffold(
      step: 2,
      title: '2. Family Information',
      subtitle:
          'Include children, elderly, and family members needing assistance.',
      nextLabel: widget.nextLabel,
      onNext: _next,
      onBack: _back,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: _countField(
                                'members', 'Family members', _members,
                                min: 1)),
                        const SizedBox(width: 12),
                        Expanded(
                            child:
                                _countField('children', 'Children', _children)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: _countField(
                                'elderly', 'Elderly people', _elderly)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: _countField(
                                'disabled', 'With disabilities', _disabled)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_compositionError != null) ...[
            const SizedBox(height: 8),
            Text(_compositionError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 12),
          for (final m in _list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _editMember(m),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(m.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy)),
                                  ),
                                  StatusPill(
                                      '${m.relationship.label} · Age ${m.age}',
                                      background: AppColors.tealBg,
                                      foreground: AppColors.navy),
                                ],
                              ),
                              if (m.note.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(m.note,
                                    style: const TextStyle(
                                        color: AppColors.textMuted)),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove ${m.name}',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () =>
                              setState(() => _list.removeWhere((x) => x.id == m.id)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => _editMember(),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Add Family Member'),
          ),
        ],
      ),
    );
  }
}

class _MemberSheet extends StatefulWidget {
  const _MemberSheet({this.initial});
  final FamilyMember? initial;

  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<_MemberSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name, _age, _note;
  Relationship? _rel;

  @override
  void initState() {
    super.initState();
    final m = widget.initial;
    _name = TextEditingController(text: m?.name ?? '');
    _age = TextEditingController(text: m == null ? '' : '${m.age}');
    _note = TextEditingController(text: m?.note ?? '');
    _rel = m?.relationship;
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(FamilyMember(
      id: widget.initial?.id ?? FamilyMember.newId(),
      name: _name.text.trim(),
      relationship: _rel!,
      age: int.parse(_age.text.trim()),
      note: _note.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.initial == null ? 'Add family member' : 'Edit family member',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: AppColors.navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('member_name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: (v) => RegistrationValidators.requiredText(
                    v, 'Enter a name.'),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<Relationship>(
                      key: const Key('member_relationship'),
                      initialValue: _rel,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Relationship'),
                      items: [
                        for (final r in Relationship.values)
                          DropdownMenuItem(value: r, child: Text(r.label)),
                      ],
                      onChanged: (v) => setState(() => _rel = v),
                      validator: (v) =>
                          v == null ? 'Select a relationship.' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      key: const Key('member_age'),
                      controller: _age,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 3,
                      decoration:
                          const InputDecoration(labelText: 'Age', counterText: ''),
                      validator: RegistrationValidators.memberAge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('member_note'),
                controller: _note,
                decoration: const InputDecoration(
                    labelText: 'Special needs / notes (optional)'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('member_save'),
                onPressed: _save,
                child: const Text('Save member'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
