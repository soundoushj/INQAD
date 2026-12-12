import 'package:material_ui/material_ui.dart';

import '../sync/gateway_session.dart';

/// Connects this mesh phone to the INQAD server so it forwards what it holds
/// whenever it has internet. Rescue phone: sign in with the APC admin email.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key});

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final _session = GatewaySession.instance;
  final _url = TextEditingController();
  final _login = TextEditingController();
  final _password = TextEditingController();
  String? _who;
  String _status = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    _url.text = await _session.baseUrl();
    final who = await _session.isSignedIn ? await _session.who() : null;
    if (mounted) setState(() => _who = who);
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _status = '';
    });
    try {
      final text = await action();
      if (mounted) setState(() => _status = text);
    } catch (e) {
      if (mounted) setState(() => _status = 'Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _reload();
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('INQAD server')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Messages held on this phone are uploaded to the '
              'server whenever internet is available. They stay encrypted; '
              'only the rescue phone can add location and needs.'),
          const SizedBox(height: 16),
          if (_who == null) ...[
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                  labelText: 'API address',
                  hintText: 'https://api.example.dz/api/v1'),
            ),
            TextField(
              controller: _login,
              decoration: const InputDecoration(
                  labelText: 'Email (APC admin) or phone'),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await _session.signIn(
                            _url.text, _login.text, _password.text);
                        _password.clear();
                        return 'Signed in. This phone is linked to the account.';
                      }),
              child: const Text('Sign in'),
            ),
          ] else ...[
            ListTile(
              leading: const Icon(Icons.cloud_done),
              title: Text('Signed in as $_who'),
              subtitle: Text(_url.text),
            ),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final report = await _session.syncNow();
                        return report == null
                            ? 'Server not reachable. Will retry automatically.'
                            : 'Uploaded: $report';
                      }),
              child: const Text('Upload now'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await _session.signOut();
                        return 'Signed out.';
                      }),
              child: const Text('Sign out'),
            ),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 12), child: Text(_status)),
        ],
      ),
    );
  }
}
