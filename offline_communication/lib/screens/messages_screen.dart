import 'package:material_ui/material_ui.dart';

import '../database/message_dao.dart';
import '../models/emergency_message.dart';
import '../security/encryption_service.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  late Future<List<EmergencyMessage>> _messages = _load();

  Future<List<EmergencyMessage>> _load() async {
    final dao = MessageDao();
    await dao.deleteExpiredMessages();
    final messages = await dao.getAllMessages();
    // Only the rescue phone can decrypt; others keep the hidden version.
    return Future.wait(messages
        .map((m) async => await EncryptionService.reveal(m) ?? m));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved messages'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () async {
              await MessageDao().clearAll();
              if (!mounted) return;
              setState(() {
                _messages = _load();
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {
              _messages = _load();
            }),
          ),
        ],
      ),
      body: FutureBuilder<List<EmergencyMessage>>(
        future: _messages,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Database error: ${snapshot.error}'));
          }
          final messages = snapshot.data;
          if (messages == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (messages.isEmpty) {
            return const Center(child: Text('No messages'));
          }
          return ListView(
            children: [
              for (final message in messages)
                ListTile(
                  title: Text(message.summary),
                  subtitle: Text(
                    'status: ${message.status.name} | '
                    'hops: ${message.hopCount} | '
                    '${message.createdAt.toLocal().toString().substring(0, 16)}',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
