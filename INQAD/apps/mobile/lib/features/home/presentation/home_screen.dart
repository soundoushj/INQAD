import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/medical_cipher.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../profile/profile_providers.dart';
import '../../registration/domain/registration_models.dart';
import '../../sos/sos_service.dart';
import '../../sync/mesh_bridge.dart';
import '../../sync/sync_coordinator.dart';

/// Saved profile for the Home screen. Read-only; never logged.
/// Last position shared with an SOS (null until one was sent this session).
final lastSosLocationProvider =
    StateProvider<({double lat, double lng, String note})?>((ref) => null);

final homeProfileProvider = FutureProvider.autoDispose<RegistrationDraft?>(
  (ref) => ref.read(profileRepositoryProvider).load(),
  // Local read failures (e.g. lost key) won't fix themselves: no auto-retry.
  retry: (_, __) => null,
);

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(homeProfileProvider);
    final fullName = profile.value?.personal.fullName.trim() ?? '';
    final sync = ref.watch(syncCoordinatorProvider);
    final shared = ref.watch(lastSosLocationProvider);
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
                _Welcome(name: fullName),
                const SizedBox(height: 24),
                const _SosButton(),
                const SizedBox(height: 24),
                _StatusCard(
                  key: const Key('home_location_status'),
                  icon: shared == null
                      ? Icons.location_on_outlined
                      : Icons.location_on,
                  title: 'Location',
                  pill: shared == null ? 'Unavailable' : 'Shared',
                  ok: shared != null,
                  text: shared == null
                      ? 'Your position is attached to every SOS you send.'
                      : '${shared.lat.toStringAsFixed(5)}, '
                          '${shared.lng.toStringAsFixed(5)} · ${shared.note}',
                ),
                const SizedBox(height: 12),
                _StatusCard(
                  key: const Key('home_wifi_status'),
                  icon: sync.online == true ? Icons.cloud_done : Icons.wifi_off,
                  title: 'Connection',
                  pill: sync.online == true ? 'Online' : 'Not connected',
                  ok: sync.online == true,
                  text: _connectionText(sync),
                ),
                const SizedBox(height: 12),
                const _MeshCard(),
                const SizedBox(height: 12),
                _EmergencyInfo(profile: profile),
                const SizedBox(height: 12),
                const Row(children: [
                  Expanded(
                      child: _QuickAccess(
                          key: Key('home_quick_contacts'),
                          icon: Icons.call_outlined,
                          label: 'Contacts',
                          route: '/contacts')),
                  SizedBox(width: 12),
                  Expanded(
                      child: _QuickAccess(
                          key: Key('home_quick_profile'),
                          icon: Icons.person_outline,
                          label: 'Profile',
                          route: '/profile')),
                ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _connectionText(SyncStatus s) {
  final waiting = s.pending == 0
      ? ''
      : ' ${s.pending} alert(s) waiting to be delivered.';
  if (!s.serverConfigured) {
    return 'No server is configured in this build. SOS alerts use the '
        'Bluetooth mesh.$waiting';
  }
  if (s.online == true) {
    return (s.pending == 0
            ? 'Connected to INQAD. Your alerts reach your APC directly.'
            : 'Connected to INQAD.') +
        waiting;
  }
  if (s.online == false) {
    return 'Offline. SOS alerts are saved and relayed over Bluetooth until '
        'internet returns.$waiting';
  }
  return 'Checking connection...$waiting';
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final first = name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
    final theme = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(first.isEmpty ? 'Welcome' : 'Welcome, $first',
          key: const Key('home_welcome'),
          style: theme.headlineSmall?.copyWith(
              color: AppColors.navy, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('INQAD is here to help you in an emergency.',
          style: TextStyle(color: AppColors.textMuted)),
    ]);
  }
}

const _needLabels = {
  'medical': 'Medical',
  'water': 'Water',
  'food': 'Food',
  'shelter': 'Shelter',
};

/// Confirms the alert and lets the user add what they need. Null = cancelled.
Future<List<String>?> _confirmSos(BuildContext context) {
  final picked = <String>{};
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        key: const Key('sos_confirm'),
        title: const Text('Send an SOS?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Your municipality (APC) and rescue teams will receive '
              'your alert and your location.'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in _needLabels.entries)
              FilterChip(
                key: Key('sos_need_${e.key}'),
                label: Text(e.value),
                selected: picked.contains(e.key),
                onSelected: (on) => setState(
                    () => on ? picked.add(e.key) : picked.remove(e.key)),
              ),
          ]),
        ]),
        actions: [
          TextButton(
              key: const Key('sos_cancel'),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
              key: const Key('sos_send'),
              onPressed: () => Navigator.pop(ctx, picked.toList()),
              child: const Text('Send SOS')),
        ],
      ),
    ),
  );
}

String _sosResultText(SosResult r) {
  final where = r.location.latitude == null
      ? ' Location unavailable (${r.location.message}).'
      : ' Your location was attached.';
  return switch (r.channel) {
        SosChannel.server => 'SOS sent. Your APC has received it.',
        SosChannel.mesh => 'No internet: SOS sent over Bluetooth to nearby '
            'phones. It reaches your APC as soon as any phone gets online.',
        SosChannel.queued => 'No internet: SOS saved on this phone. It is '
            'sent automatically when you are back online.',
      } +
      where;
}

class _SosButton extends ConsumerStatefulWidget {
  const _SosButton();

  @override
  ConsumerState<_SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends ConsumerState<_SosButton> {
  bool _sending = false;

  Future<void> _send() async {
    if (_sending) return;
    final needs = await _confirmSos(context);
    if (needs == null || !mounted) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = await ref.read(sosServiceProvider.future);
      final result = await service.send(needs: needs);
      final loc = result.location;
      if (loc.latitude != null && loc.longitude != null) {
        ref.read(lastSosLocationProvider.notifier).state =
            (lat: loc.latitude!, lng: loc.longitude!, note: loc.message);
      }
      ref.read(syncCoordinatorProvider.notifier).syncNow();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(_sosResultText(result))));
    } catch (e, stack) {
      // Debug builds only: show and log the cause, to diagnose on a device.
      final detail = kDebugMode ? '\n[debug] $e' : '';
      if (kDebugMode) debugPrint('SOS failed: $e\n$stack');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 15),
            content: Text('The SOS could not be saved. Call 14 (Civil '
                'Protection) or 1548 (Police) now.$detail')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Semantics(
        button: true,
        label: 'SOS emergency button',
        child: Material(
          color: AppColors.primary,
          shape: const CircleBorder(),
          elevation: 4,
          child: InkWell(
            key: const Key('home_sos_button'),
            customBorder: const CircleBorder(),
            onTap: _sending ? null : _send,
            child: SizedBox(
              width: 170,
              height: 170,
              child: Center(
                child: _sending
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('SOS',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2)),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
          _sending
              ? 'Locating you and sending the alert...'
              : 'Tap to alert your APC and rescue teams. Works offline.',
          key: const Key('home_sos_note'),
          style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

/// Bluetooth mesh role (automatic victim, relay, rescue team). Reads only
/// the bridge's notifiers in build; Bluetooth starts on the user's choice.
class _MeshCard extends StatelessWidget {
  const _MeshCard();

  static const _labels = {
    MeshMode.auto: 'Automatic (my SOS only)',
    MeshMode.relay: 'Relay for others',
    MeshMode.rescue: 'Rescue team',
  };

  Future<void> _choose(BuildContext context) async {
    final bridge = MeshBridge.instance;
    final next = await showModalBottomSheet<MeshMode>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final m in MeshMode.values)
            ListTile(
              key: Key('mesh_mode_${m.name}'),
              leading: Icon(m == bridge.mode.value
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(_labels[m]!),
              onTap: () => Navigator.pop(context, m),
            ),
        ]),
      ),
    );
    if (next == null) return;
    try {
      await bridge.setMode(next);
    } on MeshModeError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bluetooth could not start.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bridge = MeshBridge.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([bridge.mode, bridge.activeRole]),
      builder: (context, _) {
        final role = bridge.activeRole.value;
        return InkWell(
          key: const Key('home_mesh_status'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _choose(context),
          child: _StatusCard(
            icon: role == null
                ? Icons.bluetooth_disabled
                : Icons.bluetooth_connected,
            title: 'Nearby Bluetooth network',
            pill: role == null ? 'Off' : 'Active',
            ok: role != null,
            text: 'Mode: ${_labels[bridge.mode.value]}. Tap to change.',
          ),
        );
      },
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    super.key,
    required this.icon,
    required this.title,
    required this.pill,
    required this.text,
    this.ok = false,
  });
  final IconData icon;
  final String title, pill, text;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Row(children: [
        Icon(icon, color: AppColors.textMuted),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    color: AppColors.navy, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(text,
                style:
                    const TextStyle(color: AppColors.textMuted, fontSize: 13)),
          ]),
        ),
        const SizedBox(width: 8),
        ok
            ? StatusPill(pill,
                background: AppColors.successBg, foreground: AppColors.success)
            : StatusPill(pill,
                background: AppColors.border, foreground: AppColors.textMuted),
      ]),
    );
  }
}

class _EmergencyInfo extends StatelessWidget {
  const _EmergencyInfo({required this.profile});
  final AsyncValue<RegistrationDraft?> profile;

  @override
  Widget build(BuildContext context) {
    final Widget body = profile.when(
      loading: () => const Center(
          child: Padding(
              padding: EdgeInsets.all(8),
              child: CircularProgressIndicator(strokeWidth: 2))),
      error: (e, _) => _note(e is MedicalDecryptionException
          ? 'Emergency information could not be read on this device.'
          : 'Emergency information is unavailable right now.'),
      data: (draft) {
        if (draft == null) return _note('No emergency information saved yet.');
        final m = draft.medical;
        final rows = <(String, String)>[
          if (m.bloodType != null) ('Blood type', m.bloodType!.label),
          if (m.allergies.isNotEmpty) ('Allergies', m.allergies),
          if (m.conditions.isNotEmpty) ('Conditions', m.conditions),
          if (m.medications.isNotEmpty) ('Medications', m.medications),
          if (m.specialNeeds.isNotEmpty) ('Special needs', m.specialNeeds),
        ];
        if (rows.isEmpty) return _note('No medical information provided.');
        return Column(children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                        width: 110,
                        child: Text(r.$1,
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 13))),
                    Expanded(
                        child: Text(r.$2,
                            style: const TextStyle(color: AppColors.navy))),
                  ]),
            ),
        ]);
      },
    );
    return _Card(
      child: Column(
        key: const Key('home_emergency_info'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.medical_information_outlined, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Emergency information',
                style: TextStyle(
                    color: AppColors.navy, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          body,
        ],
      ),
    );
  }

  static Widget _note(String text) =>
      Text(text, style: const TextStyle(color: AppColors.textMuted));
}

class _QuickAccess extends StatelessWidget {
  const _QuickAccess(
      {super.key,
      required this.icon,
      required this.label,
      required this.route});
  final IconData icon;
  final String label, route;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.go(route),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(height: 6),
            Text(label,
                style: const TextStyle(
                    color: AppColors.navy, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}
