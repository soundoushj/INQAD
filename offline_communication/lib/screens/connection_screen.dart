import 'package:material_ui/material_ui.dart';

import '../database/message_dao.dart';
import '../models/emergency_message.dart';
import '../routing/relay_engine.dart';
import '../security/encryption_service.dart';
import '../security/message_validator.dart';
import '../sync/gateway_session.dart';
import 'sos_screen.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key, required this.role});

  final AppRole role;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _logs = <String>[];
  late final _engine = RelayEngine(
    role: widget.role,
    log: _log,
    onChanged: _refresh,
    upload: () async {
      final report = await GatewaySession.instance.syncNow();
      return report == null || (report.delivered + report.rejected + report.detailsSent) == 0
          ? null
          : report.toString();
    },
  );

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _log(String message) {
    debugPrint('[BLE] $message');
    if (!mounted) return;
    final time = TimeOfDay.now().format(context);
    setState(() => _logs.insert(0, '$time  $message'));
  }

  Future<void> _createSos() async {
    final message = await Navigator.push<EmergencyMessage>(
      context,
      MaterialPageRoute(builder: (_) => const SosScreen()),
    );
    if (message == null || !mounted) return;
    final error = MessageValidator.validate(message);
    if (error != null) {
      _log('Not saved, not sent: $error');
      return;
    }
    if (!EncryptionService.isConfigured) {
      _log('Not sent: rescue key is not configured');
      return;
    }
    await MessageDao().insertMessage(await EncryptionService.protect(message));
    _log('Encrypted, signed and saved: ${message.id.substring(0, 8)}');
    _engine.wake();
    _engine.start();
  }

  @override
  void dispose() {
    _engine.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.role.name.toUpperCase())),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.role == AppRole.victim)
              FilledButton(
                onPressed: _createSos,
                child: const Text('Create SOS'),
              ),
            FilledButton.tonal(
              onPressed: _engine.isStopping
                  ? null
                  : () {
                      if (_engine.isRunning) {
                        _engine.stop();
                        _refresh();
                      } else {
                        _engine.start();
                      }
                    },
              child: Text(_engine.isStopping
                  ? 'Stopping...'
                  : _engine.isRunning
                      ? 'Stop'
                      : 'Start'),
            ),
            const Divider(),
            Expanded(
              child: ListView(
                children: [for (final line in _logs) Text(line)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
