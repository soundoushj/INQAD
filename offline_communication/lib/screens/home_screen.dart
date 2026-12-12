import 'package:material_ui/material_ui.dart';

import '../routing/relay_engine.dart';
import 'connection_screen.dart';
import 'messages_screen.dart';
import 'server_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    const labels = {
      AppRole.victim: 'Victim (Phone A)',
      AppRole.relay: 'Relay (Phone B)',
      AppRole.rescue: 'Rescue team (Phone C)',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Connected Relief')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final role in AppRole.values)
              Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton(
                  onPressed: () =>
                      _open(context, ConnectionScreen(role: role)),
                  child: Text(labels[role]!),
                ),
              ),
            TextButton(
              onPressed: () => _open(context, const MessagesScreen()),
              child: const Text('Saved messages'),
            ),
            TextButton(
              onPressed: () => _open(context, const ServerScreen()),
              child: const Text('INQAD server'),
            ),
          ],
        ),
      ),
    );
  }
}
