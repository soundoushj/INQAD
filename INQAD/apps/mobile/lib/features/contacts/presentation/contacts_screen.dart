import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/phone_validator.dart';
import '../../../shared/widgets/status_pill.dart';
import '../contacts_providers.dart';
import '../domain/contacts_repository.dart';

const _services = [
  (Icons.shield_outlined, 'Police', 'Regional dispatch line'),
  (Icons.local_fire_department_outlined, 'Civil Protection',
      'Fire, rescue & ambulance'),
  (Icons.account_balance_outlined, 'Municipality',
      'Local relief & shelter office'),
];

class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref,
      [EmergencyContact? existing]) async {
    final result = await showDialog<({String name, String phone, String rel})>(
        context: context, builder: (_) => _ContactDialog(existing: existing));
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(contactsRepositoryProvider);
      if (existing == null) {
        await repo.add(
            name: result.name, phone: result.phone, relationship: result.rel);
      } else {
        await repo.update(existing.copyWith(
            name: result.name, phone: result.phone, relationship: result.rel));
      }
      ref.invalidate(contactsListProvider);
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('The contact could not be saved.')));
    }
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, EmergencyContact c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text('${c.name} will be removed from this device.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              key: const Key('contact_delete_confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(contactsRepositoryProvider).delete(c.id);
      ref.invalidate(contactsListProvider);
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('The contact could not be deleted.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsListProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Card(
                    child: Row(children: [
                      const Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Emergency Contacts',
                                  style: TextStyle(
                                      color: AppColors.navy,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700)),
                              Text('Available offline anytime',
                                  style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 13)),
                            ]),
                      ),
                      const StatusPill('Offline Ready',
                          background: AppColors.successBg,
                          foreground: AppColors.success),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  const _Heading('Official Emergency Services'),
                  for (final s in _services)
                    _Card(
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                              color: AppColors.infoBg,
                              borderRadius: BorderRadius.circular(10)),
                          child: Icon(s.$1, color: AppColors.primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.$2,
                                    style: const TextStyle(
                                        color: AppColors.navy,
                                        fontWeight: FontWeight.w700)),
                                Text(s.$3,
                                    style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 12)),
                                const Text('Number not configured yet',
                                    key: Key('contacts_service_unconfigured'),
                                    style: TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 11)),
                              ]),
                        ),
                        const SizedBox(width: 8),
                        _CallButton(key: Key('call_${s.$2}')),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  const _Heading('Personal Emergency Contacts'),
                  OutlinedButton.icon(
                    key: const Key('contact_add'),
                    onPressed: () => _edit(context, ref),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: const Text('+ Add Emergency Contact'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        backgroundColor: AppColors.infoBg,
                        side: const BorderSide(color: AppColors.infoBg),
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                  const SizedBox(height: 12),
                  ...contacts.when(
                    loading: () => [
                      const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()))
                    ],
                    error: (_, __) => [
                      const _Card(
                          child: Text('Contacts could not be read on this '
                              'device.',
                              style: TextStyle(color: AppColors.textMuted)))
                    ],
                    data: (list) => list.isEmpty
                        ? [
                            const _Card(
                                child: Text('No personal contacts yet.',
                                    key: Key('contacts_empty'),
                                    style: TextStyle(
                                        color: AppColors.textMuted)))
                          ]
                        : [
                            for (final c in list)
                              _ContactCard(
                                contact: c,
                                onEdit: () => _edit(context, ref, c),
                                onDelete: () => _delete(context, ref, c),
                              ),
                          ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text,
            style: const TextStyle(
                color: AppColors.navy,
                fontSize: 16,
                fontWeight: FontWeight.w700)),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

/// Calling needs a phone-call dependency that is not in the app yet, so the
/// button is shown disabled instead of pretending to work.
class _CallButton extends StatelessWidget {
  const _CallButton({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Calling is not available yet',
        child: FilledButton.icon(
          onPressed: null,
          // The theme's full-width minimum size cannot lay out inside a row.
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          icon: const Icon(Icons.call, size: 18),
          label: const Text('Call'),
        ),
      );
}

class _ContactCard extends StatelessWidget {
  const _ContactCard(
      {required this.contact, required this.onEdit, required this.onDelete});
  final EmergencyContact contact;
  final VoidCallback onEdit, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = contact;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
              child: Text(c.name,
                  style: const TextStyle(
                      color: AppColors.navy, fontWeight: FontWeight.w700))),
          if (c.relationship.isNotEmpty) ...[
            const SizedBox(width: 8),
            StatusPill(c.relationship,
                background: AppColors.background,
                foreground: AppColors.textMuted),
          ],
        ]),
        const SizedBox(height: 2),
        Text(PhoneValidator.formatDz(c.phone),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _CallButton(key: Key('call_${c.id}'))),
          const SizedBox(width: 8),
          IconButton(
              key: Key('contact_edit_${c.id}'),
              tooltip: 'Edit',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined)),
          IconButton(
              key: Key('contact_delete_${c.id}'),
              tooltip: 'Delete',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, color: AppColors.primary)),
        ]),
      ]),
    );
  }
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({this.existing});
  final EmergencyContact? existing;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _phone = TextEditingController(
      text: widget.existing == null
          ? ''
          : widget.existing!.phone.replaceFirst('+213', '0'));
  late final _rel = TextEditingController(text: widget.existing?.relationship);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _rel.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(context, (
      name: _name.text.trim(),
      phone: PhoneValidator.normalizeDz(_phone.text)!,
      rel: _rel.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.existing == null ? 'Add contact' : 'Edit contact'),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                key: const Key('contact_name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                maxLength: 60,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter a name.'
                    : null,
              ),
              TextFormField(
                key: const Key('contact_phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
                validator: PhoneValidator.validateDz,
              ),
              TextFormField(
                key: const Key('contact_relationship'),
                controller: _rel,
                decoration: const InputDecoration(
                    labelText: 'Relationship (optional)'),
                maxLength: 30,
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              key: const Key('contact_save'),
              onPressed: _save,
              child: const Text('Save')),
        ],
      );
}
