import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.connected,
    required this.onLogout,
    required this.onConnect,
  });

  final bool connected;
  final Future<void> Function() onLogout;
  final Future<void> Function() onConnect;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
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
                    connected ? '● Spotify ist verbunden' : 'Nicht verbunden',
                    style: TextStyle(
                      color: connected ? Colors.green.shade700 : Colors.black54,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: onConnect,
                        child: Text(connected ? 'Spotify-Konto wechseln' : 'Mit Spotify verbinden'),
                      ),
                      if (connected)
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
                              await onLogout();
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
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hinweise', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  SizedBox(height: 8),
                  Text('• Client ID und Redirect URI werden beim Build konfiguriert und sind hier nicht änderbar.'),
                  SizedBox(height: 4),
                  Text('• Es wird kein Client Secret benötigt (PKCE).'),
                  SizedBox(height: 4),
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
