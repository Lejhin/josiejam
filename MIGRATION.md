# Migration Flask → Flutter Web (JosieJam)

Stand: Analyse des bestehenden Flask-Projekts (`JosieJam/`).

## 1) Bestandsaufnahme Flask

### Routen / Verhalten

| Flask | Funktion | Flutter-Entsprechung |
|---|---|---|
| `GET /` | Startseite: wenn nicht eingeloggt → Login; sonst Scan/Player-UI, Spotify-Status, Dialog „Mit Spotify verbinden“ | `HomeScreen` (Scan/Player). Kein lokales Benutzerkonto mehr; Spotify-Status kommt aus lokal gespeichertem Token. Dialog/Sheet „Mit Spotify verbinden“ wenn nicht verbunden. |
| `GET/POST /register` | Lokales Benutzerkonto anlegen (SQLite, Passwort-Hash), Session-Cookie | **Entfällt** (kein Backend/keine DB). Ersetzt durch geräte-lokale Spotify-Anmeldung (PKCE). |
| `GET/POST /login` | Lokales Login | **Entfällt** (siehe oben). |
| `GET /logout` | Session löschen | Wird zu „Logout“ im Sinne von Spotify-Token lokal löschen (siehe Anforderungen) + UI-Reset. |
| `GET /connect` | OAuth Start (Authorization Code, **mit Client Secret** serverseitig), `state` in Session, Redirect zu Spotify | OAuth Start mit **PKCE** (kein Secret). `state` + `code_verifier` werden über Redirect hinweg gespeichert (z. B. `sessionStorage`/`localStorage` via `shared_preferences` web). Redirect zu Spotify `/authorize`. |
| `GET /callback` | Server tauscht `code` gegen Tokens (Basic Auth mit Client Secret), prüft `state`, speichert Tokens verschlüsselt in SQLite | Callback-Route in Flutter Web (`/callback`): prüft `state`, tauscht `code` + `code_verifier` gegen Tokens per POST (kein Secret), speichert Refresh Token in `shared_preferences`, Access Token nur im Speicher + Ablaufzeit. |
| `GET /settings` | Status + „Konto wechseln“ + „Verbindung trennen“ | `SettingsScreen`: Status, Verbinden/Konto wechseln, Logout-Button (löscht alle gespeicherten Tokens). |
| `POST /disconnect` | Löscht Token-Felder in DB | Löscht lokal gespeicherte Tokens + Access Token im Speicher; zeigt Login/Verbinden-Status. |
| `GET/POST /stack` | „Create Stack“: Playlist-Link validieren, Tracks über Spotify API paginiert laden, PDF (A4 quer, 4x3, QR vorne, Titel/Interpret/Jahr hinten, Duplex lange Kante/spiegelte Reihen) erzeugen, öffnen/teilen | `CreateStackScreen`: gleiche Validierung, Playlist per Spotify API laden (client-seitig), PDF client-seitig erzeugen (Dart `pdf`/`qr`), öffnen/download/teilen im Browser. |
| `POST /play` | Nimmt Spotify track/episode URL, validiert Regex, ruft `PUT me/player/play` mit `uris` | Gleiche Validierung + gleicher Spotify-API-Call direkt aus Flutter (`http`). |
| `POST /toggle` | Liest Player-State, toggelt play/pause | Gleicher API-Call direkt. |
| `POST /stop` | `PUT me/player/pause` (404 als ok) | Gleicher API-Call direkt. |
| `GET /devices` | Prüft aktive Geräte | Gleicher API-Call direkt. |
| `GET /sw.js` | Service Worker (statisches Shell-Caching) | Entfällt als eigener Code; Flutter Web bringt eigenen Service Worker/Build. PWA über Manifest/Icons. |

### Datenmodell (Flask/SQLite)

- Tabelle `users`: `id, username, password_hash, salt, token (enc), token_expiry, refresh_token (enc)`.
- Tokens AES-256-GCM verschlüsselt, Schlüssel aus `TOKEN_ENCRYPTION_KEY` via scrypt pro User-Salt.
- **Migration:** entfällt komplett. Neu: nur lokale Speicherung pro Gerät (`shared_preferences`): `refresh_token` (und optional kleine Metadaten wie „verbunden“). Access Token/Expiry nur im Speicher. Keine Passwörter, keine DB.

### Spotify-Details (Ist)

- OAuth: Authorization Code **mit Client Secret** (serverseitig), Scopes: `user-modify-playback-state user-read-playback-state playlist-read-private playlist-read-collaborative`.
- Redirect URI: `http://127.0.0.1:5000/callback` (konfigurierbar über Env).
- Token-Refresh: serverseitig, bei Bedarf; speichert ggf. neuen Refresh Token.
- API-Endpunkte: `me/player/play`, `me/player/pause`, `me/player`, `me/player/devices`, `playlists/{id}/items` (Pagination, nur Tracks, `next` URL geprüft auf `api.spotify.com`).
- Fehlerabbildung UI: 401 → „Bitte zuerst Spotify verbinden“; 404 play → kein aktives Gerät; 403 play → Premium nötig; 404 devices → kein Gerät.

### QR-/Scan-Logik (Ist)

- Scanner: `zxing-wasm` im Browser (`BarcodeFormat QRCode`), Kamera `facingMode: environment` ideal.
- Gültiges Muster: `https://open.spotify.com/(track|episode)/<id>(?...)`.
- Nach Erkennung: Scan stoppen, Dialog schließen, Vibration (wenn vorhanden), `POST /play`, bei Erfolg Player-Ansicht + Vinyl/Nadel-Animation + „Wiedergabe gestartet“; bei Fehler zurück zur Scan-Ansicht.
- Duplikat-Schutz: `pendingDetectedQr`/`scanning`-Flags verhindern Mehrfachverarbeitung; während Animation/Start gesperrt.
- Kamera verweigert/nicht verfügbar: verständliche Fehlermeldung (Toast/Message).
- Scan kann aus Player gestartet werden („Nächstes“): pausiert Wiedergabe, scannt, bei Abbruch Wiedergabe fortsetzen.

### UI/Assets (Ist)

- Templates: `index.html` (Haupt-UI), `settings.html`, `stack.html`, `auth.html`.
- Statische Assets: `style.css`, `app.js`, `stack.js`, `sw.js`, `manifest.webmanifest`, Icons, Turntable-Bilder.
- PWA: Manifest + Apple-Meta-Tags + Service Worker.

## 2) Soll (Flutter Web) – Abgleich mit Anforderungen

- **Kein Backend/keine serverseitige DB:** erfüllt durch PKCE + lokale Token-Speicherung.
- **PKCE ohne Client Secret:** wird umgesetzt.
- **`state` prüfen; `code_verifier`+`state` über Redirect speichern:** wird umgesetzt.
- **Redirect URI konfigurierbar (lokal `http://127.0.0.1:PORT/`):** wird über `--dart-define` beim Build gesetzt (Default lokal), nicht in der UI. Die **Client ID** wird ausschließlich über `--dart-define` aus einem Build-Secret injiziert (keine UI-Eingabe).
- **Refresh Token in `shared_preferences`:** ja.
- **Access Token vor Ablauf oder einmal bei 401 erneuern:** ja.
- **`invalid_grant` → Token löschen + Login anzeigen:** ja.
- **403 → Hinweis auf Freischaltung (Dev Mode/Allowlist):** ja.
- **429 → `Retry-After` beachten:** ja.
- **Logout löscht alle gespeicherten Tokens:** ja.
- **Kamera/Rückkamera, Duplikat-Schutz, verständliche Kamera-Fehlermeldung:** ja (`mobile_scanner`).
- **Home-Screen-Manifest/Icons:** ja.

## 3) Punkte, die „Server bräuchten“ / Abweichungen (zur Bestätigung)

1. **Lokale Benutzerkonten (Register/Login/Passwort/SQLite) entfallen.**  
   Grund: Anforderungen verlangen explizit kein Backend/keine serverseitige DB und geräte-lokale Token-Speicherung. Das ist funktional eine Vereinfachung (Single-User pro Gerät statt Multi-User pro Server). Die Spotify-Funktionen bleiben erhalten. **Bitte bestätigen, dass das so gewollt ist.**

2. **„Create Stack“ (PDF) wurde serverseitig mit ReportLab/qrcode erzeugt.**  
   In Flutter Web wird das client-seitig erzeugt (Spotify-Playlist per API im Browser abrufbar; PDF lokal generiert). Kein Server nötig. Layout/Funktion (QR vorne, Titel/Interpret/Jahr hinten, 4x3 A4 quer, Duplex lange Kante) wird nachgebaut. **OK, sofern client-seitige PDF-Erzeugung akzeptiert ist.**

3. **Alte verschlüsselte Tokens aus `users.db` sind nicht übernehmbar** (anderes Auth-Modell, kein Secret/kein Server-Key). Nutzer müssen sich einmal neu verbinden. **OK?**

4. **Redirect URI:** Für Flutter Web muss die Redirect-URI exakt zur laufenden Web-URL passen (z. B. `http://127.0.0.1:8080/` oder `/callback`). Wird konfigurierbar umgesetzt; im Spotify Dashboard muss die URI eingetragen werden. **Kein Server nötig**, aber Konfiguration nötig.

> Wenn du bei 1–3 etwas anders willst, sage kurz Bescheid, bevor ich die entsprechende Stelle final festziehe.

## 4) Sicherheit / Auffälligkeiten

- **`.env` liegt lokal im Repo-Verzeichnis** (`JosieJam/.env`) und enthält Secrets (Client Secret/Keys). Die Datei ist **nicht** in Git getrackt (`.gitignore` enthält `.env`), aber sie existiert auf der Platte. **Empfehlung:** Secrets rotieren (Spotify Client Secret neu erzeugen), `.env` nicht weitergeben; für die neue Flutter-App wird kein Client Secret mehr benötigt.
- `data/users.db` liegt lokal (enthält verschlüsselte Tokens), ist ebenfalls nicht getrackt. Nicht veröffentlichen.
- In der neuen App: keine Secrets im Code, keine Tokens in Logs.

## 5) Flutter-Struktur

```
JosieJam/                   # Flutter-Web-App (Repo-Root)
  lib/
    main.dart
    app.dart
    config.dart             # Redirect/Scopes + ClientId (Build-Secret via dart-define)
    models/
    services/
      spotify_auth_service.dart   # PKCE + Token storage/refresh
      spotify_api_service.dart    # play/toggle/stop/devices/playlist
      token_store.dart            # shared_preferences
    screens/
      home_screen.dart            # Scan + Player
      settings_screen.dart
      create_stack_screen.dart
    widgets/
    utils/
  web/                      # manifest, icons
  test/
  MIGRATION.md
  README.md
  deployment.yaml
```

## 6) Test-/Abnahme-Mapping

- `flutter analyze` ohne Fehler.
- `flutter build web` erfolgreich.
- Tests: PKCE (code_verifier/challenge, state) + Token-Erneuerung (Ablauf/401/invalid_grant/Retry-After).
- README mit Spotify-Dashboard-Einrichtung + lokalem Start.
- Manuelle iPad-Liste: Login, Scan, Neustart, Logout, Home-Bildschirm-Modus.
