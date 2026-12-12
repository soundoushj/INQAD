import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/age_utils.dart';
import '../../authentication/auth_providers.dart';
import '../../registration/domain/registration_models.dart';
import '../../home/presentation/home_screen.dart' show homeProfileProvider;
import '../profile_providers.dart';
import 'profile_edit_dialogs.dart';
import '../../sync/sync_coordinator.dart';

/// Saved registration for the Profile screen. Read-only; never logged.
final profileDetailsProvider = FutureProvider.autoDispose<RegistrationDraft?>(
  (ref) => ref.read(profileRepositoryProvider).load(),
  retry: (_, __) => null,
);

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' //
];

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      // Ends the session only. The profile, medical data and database stay.
      await ref.read(sessionManagerProvider).signOut();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Signed out, but the stored session could not be '
              'cleared. Sign out again later.')));
    }
    router.go('/login');
  }

  /// Shows [dialog], then saves the whole draft through the repository
  /// (profile, family and encrypted medical data in one transaction).
  Future<void> _edit<T>(BuildContext context, WidgetRef ref, Widget dialog,
      RegistrationDraft Function(T) apply) async {
    final result = await showDialog<T>(context: context, builder: (_) => dialog);
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).saveRegistration(apply(result));
      ref.read(syncCoordinatorProvider.notifier).syncNow();
      ref.invalidate(profileDetailsProvider);
      ref.invalidate(homeProfileProvider);
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Your changes could not be saved.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileDetailsProvider);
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
                  ...profile.when(
                    loading: () => [
                      const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()))
                    ],
                    error: (_, __) => [
                      _Card(
                          child: _note('Your profile could not be read on '
                              'this device.'))
                    ],
                    data: (d) => d == null
                        ? [_Card(child: _note('No profile saved yet.'))]
                        : _sections(context, ref, d),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    key: const Key('profile_logout'),
                    onPressed: () => _logout(context, ref),
                    icon: const Icon(Icons.logout),
                    label: const Text('Log out'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.border),
                        backgroundColor: AppColors.surface,
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _note(String t) =>
      Text(t, style: const TextStyle(color: AppColors.textMuted));

  static String _v(String s) => s.trim().isEmpty ? 'Not provided' : s.trim();

  List<Widget> _sections(
      BuildContext context, WidgetRef ref, RegistrationDraft d) {
    final p = d.personal, f = d.family, m = d.medical;
    final dob = p.dateOfBirth;
    final age = ageFromDob(dob, DateTime.now());
    final dobText = dob == null
        ? 'Not provided'
        : '${dob.day} ${_months[dob.month - 1]} ${dob.year}'
            '${age == null ? '' : ' ($age yrs)'}';
    final name = p.fullName.trim();
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final medical = [m.conditions, m.medications]
        .where((s) => s.trim().isNotEmpty)
        .join('; ');
    return [
      _Card(
        child: Row(children: [
          CircleAvatar(
              radius: 28,
              backgroundColor: AppColors.primary,
              child: Text(initials,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_v(name),
                      key: const Key('profile_name'),
                      style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 18,
                          fontWeight: FontWeight.w700)),
                  Text(p.phone,
                      style: const TextStyle(color: AppColors.textMuted)),
                ]),
          ),
        ]),
      ),
      _Section('Personal Information', onEdit: () => _edit<PersonalInfo>(
          context, ref, EditPersonalDialog(info: p),
          (r) => d.copyWith(personal: r)), editKey: 'profile_edit_personal', [
        _Pair('Date of birth', dobText, 'Gender', p.gender?.label ?? 'Not provided'),
        _Pair('Nationality', _v(p.nationality), 'ID Number', _v(p.idNumber)),
        _Pair('Wilaya', _v(p.wilaya), 'Commune', _v(p.commune)),
        _Pair('Email', _v(p.email)),
      ]),
      _Section('Family Information', onEdit: () => _edit<FamilyInfo>(
          context, ref, EditFamilyDialog(info: f),
          (r) => d.copyWith(family: r)), editKey: 'profile_edit_family', [
        Row(children: [
          Expanded(child: _Count('Total', f.membersCount)),
          const SizedBox(width: 8),
          Expanded(child: _Count('Children', f.childrenCount)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _Count('Elderly', f.elderlyCount)),
          const SizedBox(width: 8),
          Expanded(child: _Count('Disability', f.disabilitiesCount)),
        ]),
        for (final mem in f.members)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(
                  child: Text('${mem.name} (${mem.relationship.label})',
                      style: const TextStyle(color: AppColors.navy))),
              Text('Age ${mem.age}',
                  style: const TextStyle(color: AppColors.textMuted)),
            ]),
          ),
      ]),
      _Section('Medical Information', [
        if (m.declinedToProvide && !m.hasContent)
          _note('You chose not to provide medical information.')
        else ...[
          _Pair('Blood Type', m.bloodType?.label ?? 'Not provided', 'Allergies',
              _v(m.allergies)),
          _Pair('Medical Conditions & Medications', _v(medical)),
          _Pair('Special Needs', _v(m.specialNeeds)),
        ],
      ], icon: Icons.lock_outline, onEdit: () => _edit<MedicalInfo>(
          context, ref, EditMedicalDialog(info: m),
          (r) => d.copyWith(medical: r)), editKey: 'profile_edit_medical'),
    ];
  }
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

class _Section extends StatelessWidget {
  const _Section(this.title, this.children,
      {this.icon, this.onEdit, this.editKey});
  final VoidCallback? onEdit;
  final String? editKey;
  final String title;
  final List<Widget> children;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(title,
                style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            if (icon != null) ...[
              const SizedBox(width: 6),
              Icon(icon, size: 16, color: AppColors.success),
            ],
            const Spacer(),
            if (onEdit != null)
              TextButton.icon(
                key: Key(editKey!),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    backgroundColor: AppColors.infoBg,
                    visualDensity: VisualDensity.compact),
              ),
          ]),
          const SizedBox(height: 12),
          ...children,
        ]),
      );
}

class _Pair extends StatelessWidget {
  const _Pair(this.l1, this.v1, [this.l2, this.v2]);
  final String l1, v1;
  final String? l2, v2;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _Field(l1, v1)),
          if (l2 != null) Expanded(child: _Field(l2!, v2 ?? '')),
        ]),
      );
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        const SizedBox(height: 2),
        Text(value,
            style: const TextStyle(
                color: AppColors.navy, fontWeight: FontWeight.w600)),
      ]);
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.n);
  final String label;
  final int n;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border)),
        child: Column(children: [
          Text('$n',
              style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 20,
                  fontWeight: FontWeight.w700)),
          Text(label,
              style:
                  const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        ]),
      );
}
