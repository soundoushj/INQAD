import 'package:material_ui/material_ui.dart';

import '../models/emergency_message.dart';
import '../security/encryption_service.dart';
import '../security/message_validator.dart';
import '../services/location_service.dart';

/// Returns the created [EmergencyMessage] to the previous screen.
class SosScreen extends StatefulWidget {
  const SosScreen({super.key});

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  MessageType _type = MessageType.sos;
  Severity _severity = Severity.critical;
  final _needs = <Need>{Need.medical};
  bool _expiredTest = false;
  bool _submitting = false;
  LocationResult? _location; // null while searching

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() => _location = null);
    final result = await LocationService.current();
    if (mounted) setState(() => _location = result);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    _submitting = true;
    final senderId = await EncryptionService.deviceId();
    if (!mounted) return;
    final message = EmergencyMessage.create(
      senderId: senderId,
      type: _type,
      severity: _severity,
      needs: {..._needs},
      latitude: _location?.latitude,
      longitude: _location?.longitude,
      lifetime: Duration(hours: _expiredTest ? -1 : 24),
    );
    final error = MessageValidator.validate(message);
    if (error != null && !_expiredTest) {
      _submitting = false;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.pop(context, message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New request')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Type'),
          Wrap(spacing: 8, children: [
            for (final type in MessageType.values)
              ChoiceChip(
                label: Text(type.name),
                selected: _type == type,
                onSelected: (_) => setState(() => _type = type),
              ),
          ]),
          const Text('Severity'),
          Wrap(spacing: 8, children: [
            for (final severity in Severity.values)
              ChoiceChip(
                label: Text(severity.name),
                selected: _severity == severity,
                onSelected: (_) => setState(() => _severity = severity),
              ),
          ]),
          const Text('Needs'),
          Wrap(spacing: 8, children: [
            for (final need in Need.values)
              FilterChip(
                label: Text(need.name),
                selected: _needs.contains(need),
                onSelected: (on) => setState(
                    () => on ? _needs.add(need) : _needs.remove(need)),
              ),
          ]),
          SwitchListTile(
            title: const Text('Test: send an expired message'),
            value: _expiredTest,
            onChanged: (value) => setState(() => _expiredTest = value),
          ),
          ListTile(
            leading: Icon(_location?.latitude == null
                ? Icons.location_off
                : Icons.location_on),
            title: Text(_location?.message ?? 'Searching GPS...'),
            subtitle: _location?.latitude == null
                ? null
                : Text('${_location!.latitude}, ${_location!.longitude}'),
            trailing: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _location == null ? null : _locate,
            ),
          ),
          FilledButton(
            onPressed: _submit,
            child: Text(_location?.latitude == null
                ? 'SEND WITHOUT LOCATION'
                : 'SEND'),
          ),
        ],
      ),
    );
  }
}
