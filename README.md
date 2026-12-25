# JosieJam

JosieJam ist jetzt eine **Flutter-Web-App** (statische Seite, ohne eigenes Backend).  
## Funktionen

- Spotify verbinden per **Authorization Code Flow mit PKCE** (kein Client Secret)
- QR-Codes mit der Kamera scannen (Rückkamera) und Spotify-Track/Episode abspielen
- Wiedergabe steuern (Play/Pause, Nächstes, Stop)
- „Create Stack“: Playlist-Link → druckbares PDF (QR vorne, Titel/Interpret/Jahr hinten, A4 quer, 4×3, Duplex lange Kante)
- Tokens nur lokal auf dem Gerät (`shared_preferences`), Logout löscht alle gespeicherten Tokens
- PWA/Manifest/Icons für „Zum Home-Bildschirm“ (iPad/iPhone/Safari)

## Voraussetzungen

- Flutter (stable), Web-Support aktiviert
- Ein Spotify-Developer-App-Eintrag
- Spotify Premium (für Wiedergabe über die Spotify Web API)
- Für Kamera im Browser: sicherer Kontext (**HTTPS** oder `http://127.0.0.1:<PORT>/`)

## Spotify Dashboard einrichten

1. [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) öffnen und eine App anlegen.
2. In der App unter Redirect URIs **exakt** die URI eintragen, unter der die Web-App läuft, z. B.:
   - lokal: `http://127.0.0.1:8080/`
3. **Kein Client Secret** in der App hinterlegen/verwenden (PKCE). Nur die **Client ID** wird benötigt.
4. Im Development Mode dein Spotify-Konto unter „User Management“ freischalten (sonst 403).

Benötigte Scopes (werden von der App angefragt):

- `user-modify-playback-state`
- `user-read-playback-state`
- `playlist-read-private`
- `playlist-read-collaborative`

## Lokal starten

```bash
flutter pub get
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 8080
```

Dann im Browser öffnen: `http://127.0.0.1:8080/`

Danach „Mit Spotify verbinden“. Die öffentliche Spotify-Client-ID ist als Default hinterlegt (kein Client Secret), die Redirect URI wird auf `localhost`/`127.0.0.1` automatisch mit dem verwendeten Port gesetzt. Im Spotify Dashboard muss die jeweilige Redirect URI (z. B. `http://127.0.0.1:8080/`) als erlaubte URI eingetragen sein.

### Optional: eigene Werte per dart-define

```bash
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 8080 \
  --dart-define=SPOTIFY_CLIENT_ID=DEINE_CLIENT_ID \
  --dart-define=SPOTIFY_REDIRECT_URI=http://127.0.0.1:8080/
```

Im CI-Deploy (`.github/workflows/deploy.yml`) wird `SPOTIFY_CLIENT_ID` aus dem GitHub Actions **Secret** `SPOTIFY_CLIENT_ID` gesetzt und nicht ins Repository committed; `SPOTIFY_REDIRECT_URI` wird beim Build auf die deployte URL gesetzt.

## Build

```bash
flutter analyze
flutter test
flutter build web --release
```

Das Ergebnis liegt in `build/web/` (statische Dateien).

## Verhalten / Hinweise

- **Redirect/State/PKCE:** `state` wird geprüft; `code_verifier` und `state` werden über den Redirect hinweg lokal gespeichert.
- **Token-Speicherung:** Refresh Token lokal pro Gerät in `shared_preferences`. Access Token nur im Speicher.
- **Refresh:** Access Token wird vor Ablauf erneuert; bei 401 wird einmal erneuert und der Request wiederholt.
- **`invalid_grant`** (abgelaufen/widerrufen, u. a. nach längerer Inaktivität): Tokens werden gelöscht, Nutzer muss neu verbinden.
- **403:** Hinweis, dass das Konto ggf. im Spotify Dashboard nicht freigeschaltet ist (Development Mode).
- **429:** `Retry-After` wird ausgewertet und als Wartehinweis angezeigt.
- **Logout:** löscht alle gespeicherten Tokens auf dem Gerät.
- **Kamera:** Rückkamera wird bevorzugt. Bei Verweigerung/Fehler gibt es eine verständliche Meldung. Ein gescannter Code wird nicht mehrfach hintereinander verarbeitet.
- **Playback:** Spotify muss auf einem aktiven Gerät offen sein (Premium erforderlich).

## Sicherheit

- Keine Secrets im Code; Client ID und Redirect URI werden zur Build-Zeit injiziert (`--dart-define`, Client ID aus einem Secret).
- Kein Client Secret (PKCE).
- Keine Tokens in Logs.
- Keine unnötigen externen Skripte.
- **Wichtig (Altbestand):** Im Repo-Verzeichnis liegt lokal eine `.env` (nicht getrackt, in `.gitignore`) mit alten Flask-Secrets/Spotify-Client-Secret. Diese Datei nicht teilen/veröffentlichen; das Spotify-Client-Secret im Dashboard rotieren, falls es jemals außerhalb dieses Rechners sichtbar war. Die neue Flutter-App benötigt kein Client Secret.

## Manuelle Testliste (iPad / iPhone, Safari)

- [ ] App über HTTPS (oder lokal) öffnen, als „Zum Home-Bildschirm“ hinzufügen.
- [ ] Home-Bildschirm-Icon startet die App im Standalone-Modus.
- [ ] Einstellungen: keine Konfiguration nötig (Client ID + Redirect URI kommen aus dem Build).
- [ ] „Mit Spotify verbinden“ → Spotify-Login/Consent → Redirect zurück → Status „verbunden“.
- [ ] Scan starten, Kamera-Berechtigung erlauben → QR (Spotify Track/Episode) scannen → Wiedergabe startet.
- [ ] Beim Scan wechselt die App in den Vollbildmodus (keine Now-Playing/Notification-Leiste sichtbar).
- [ ] Während Wiedergabe „Nächstes“ → neuer Scan funktioniert; gleicher Code wird nicht doppelt ausgelöst.
- [ ] Nadel per Drag nach links/rechts ziehen → Wiedergabe startet/stoppt (ohne zusätzliche Buttons).
- [ ] Play/Pause/Stop funktionieren; bei fehlendem aktiven Gerät verständliche Meldung.
- [ ] App neu starten (komplett schließen/öffnen): Verbindung bleibt (Refresh Token).
- [ ] Logout: Tokens gelöscht, Verbindung weg, erneuter Login nötig.
- [ ] Kamera verweigern: verständliche Fehlermeldung.
- [ ] Create Stack: Playlist-Link eingeben → PDF wird erzeugt/angezeigt.
- [ ] (Optional) Token-Ablauf simulieren/abwarten: nach 401 Refresh; bei `invalid_grant` Neu-Anmeldung.

## Migration

- Mapping der alten Flask-Funktionen: [`MIGRATION.md`](MIGRATION.md)
