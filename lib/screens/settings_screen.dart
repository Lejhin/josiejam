import 'package:flutter/material.dart';

import '../config.dart';
import '../services/spotify_auth_service.dart';
import '../services/token_store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.auth,
    required this.store,
    required this.connected,
    required this.onChanged,
    required this.onLogout,
    required this.onConnect,
  });

  final SpotifyAuthService auth;
  final TokenStore store;
  final bool connected;
  final Future<void> Function() onChanged;
  final Future<void> Function() onLogout;
  final Future<void> Function() onConnect;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _clientIdController = TextEditingController();
  final _redirectController = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _clientIdController.dispose();
    _redirectController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final clientId = await widget.store.readClientId() ?? AppConfig.clientId;
    final redirect = await widget.store.readRedirectUri() ?? AppConfig.defaultRedirectUri;
    setState(() {
      _clientIdController.text = clientId;
      _redirectController.text = redirect;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final clientId = _clientIdController.text.trim();
    final redirect = _redirectController.text.trim();
    if (clientId.isNotEmpty) {
      await widget.store.saveClientId(clientId);
    }
    if (redirect.isNotEmpty) {
      await widget.store.saveRedirectUri(redirect);
    }
    await widget.onChanged();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Einstellungen gespeichert.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Spotify',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Text(
                          widget.connected
                              ? '● Spotify ist verbunden'
                              : 'Nicht verbunden',
                          style: TextStyle(
                            color: widget.connected ? Colors.green.shade700 : Colors.black54,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton(
                              onPressed: () async {
                                await _save();
                                await widget.onConnect();
                              },
                              child: Text(widget.connected ? 'Spotify-Konto wechseln' : 'Mit Spotify verbinden'),
                            ),
                            if (widget.connected)
                              OutlinedButton(
                                onPressed: () async {
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Verbindung trennen?'),
                                      content: const Text(
                                          'Die gespeicherten Spotify-Tokens werden auf diesem Gerät gelöscht.'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
                                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Trennen')),
                                      ],
                                    ),
                                  );
                                  if (confirm == true) {
                                    await widget.onLogout();
                                    if (context.mounted) Navigator.pop(context);
                                  }
                                },
                                child: const Text('Verbindung trennen (Logout)'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Spotify-Konfiguration',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        const Text(
                          'Die Client ID aus dem Spotify Developer Dashboard. '
                          'Es wird kein Client Secret benötigt (PKCE). '
                          'Die Redirect URI muss exakt im Dashboard eingetragen sein.',
                          style: TextStyle(color: Colors.black54),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _clientIdController,
                          decoration: const InputDecoration(
                            labelText: 'Spotify Client ID',
                            border: OutlineInputBorder(),
                          ),
                          autocorrect: false,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _redirectController,
                          decoration: const InputDecoration(
                            labelText: 'Redirect URI',
                            hintText: 'http://127.0.0.1:8080/',
                            border: OutlineInputBorder(),
                          ),
                          autocorrect: false,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Lokal z. B.: http://127.0.0.1:8080/  (Port muss zum gestarteten Server passen).',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving ? 'Speichert…' : 'Speichern'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hinweise', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        SizedBox(height: 8),
                        Text('• Spotify Premium ist für Wiedergabe über die API erforderlich.'),
                        SizedBox(height: 4),
                        Text('• Development Mode: Dein Spotify-Konto muss im Dashboard unter "User Management" freigeschaltet sein.'),
                        SizedBox(height: 4),
                        Text('• Nach ~6 Monaten Inaktivität kann der Refresh Token ablaufen; dann bitte neu verbinden.'),
                        SizedBox(height: 4),
                        Text('• Tokens werden nur lokal auf diesem Gerät gespeichert (shared_preferences).'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
