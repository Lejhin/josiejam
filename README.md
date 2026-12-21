# JosieJam

Kleiner lokaler Python-Webserver mit QR-Scanner, Spotify-Anmeldung und Wiedergabe von Track-/Episode-Links. Die Oberfläche zeigt keine Titel- oder Künstlerdaten.

## Einrichtung

1. Python 3.10+ installieren und Umgebung einrichten:
   ```sh
   python -m venv .venv
   .venv/bin/pip install -r requirements.txt
   ```
2. Im [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) eine App erstellen. Als Redirect URI exakt `http://127.0.0.1:5000/callback` hinzufügen.
3. Variablen aus `.env.example` in der Shell setzen (oder eine `.env` mit einem geeigneten Loader verwenden). `SPOTIFY_CLIENT_ID`, `SPOTIFY_CLIENT_SECRET`, eine stabile, zufällige `FLASK_SECRET` und eine stabile, zufällige `TOKEN_ENCRYPTION_KEY` sind erforderlich.
4. Abhängigkeiten installieren: `.venv/bin/pip install -r requirements.txt`.
5. Server starten: `.venv/bin/python app.py`; anschließend `http://127.0.0.1:5000` öffnen und ein lokales Benutzerkonto anlegen.
6. Spotify verbinden und die Wiedergabe auf einem aktiven Spotify-Gerät starten. Spotify Premium ist für die Wiedergabe per Web API erforderlich.

## Create Stack

Im Burger-Menü **Create Stack** öffnen, einen Spotify-Playlist-Link und optional ein Logo hochladen. Die App erstellt ein PDF mit neun Karten pro A4-Seite: QR-Code plus Logo vorne, Songname/Interpret/Erscheinungsjahr hinten. Für beidseitigen Druck ist „an langer Kante wenden“ vorgesehen. Nach dem Hinzufügen der Playlist-Berechtigungen Spotify einmal unter Einstellungen neu verbinden.

## Als App installieren

JosieJam ist als PWA vorbereitet. Öffne sie über HTTPS und installiere sie über das Browser-Menü („Zum Home-Bildschirm“). Auf iOS: in Safari öffnen → Teilen → „Zum Home-Bildschirm“. Die PWA benötigt weiterhin eine Netzwerkverbindung zum Server für Anmeldung und Spotify.

Kamera-Zugriff funktioniert im Browser nur in einem sicheren Kontext: `localhost`/`127.0.0.1` oder HTTPS. Für Zugriff von einem anderen Gerät HTTPS einrichten.

### HTTPS für lokale Geräte und Tailscale

`localhost` ist für Browser ein sicherer Kontext, LAN-IP-Adressen dagegen nicht. Für Kamerazugriff über LAN muss die App über HTTPS laufen und das Zertifikat auf dem Gerät als vertrauenswürdig installiert sein. Eine einfache Variante im Heimnetz ist eine lokale CA mit [mkcert](https://github.com/FiloSottile/mkcert):

```sh
mkcert -install
mkcert -cert-file cert.pem -key-file key.pem <LAN-IP> localhost 127.0.0.1
```

Setze anschließend in `.env`:

```env
HOST=0.0.0.0
PORT=5000
SPOTIFY_REDIRECT_URI=https://<LAN-IP>:5000/callback
SSL_CERT_FILE=/absoluter/pfad/zu/cert.pem
SSL_KEY_FILE=/absoluter/pfad/zu/key.pem
```

Trage dieselbe HTTPS-Redirect-URI auch im Spotify Developer Dashboard ein und starte den Server neu. Auf dem Handy muss das mkcert-Root-Zertifikat als vertrauenswürdige CA installiert werden; andernfalls kann der Browser die Kamera trotz HTTPS verweigern. Für wechselnde LAN-IP-Adressen einen stabilen lokalen DNS-Namen verwenden und diesen ebenfalls ins Zertifikat aufnehmen.

Für Tailnet-Geräte kann alternativ Tailscale Serve als HTTPS-Proxy verwendet werden; dafür müssen beide Geräte im Tailnet und HTTPS-Zertifikate in Tailscale aktiviert sein.

## Token-Sicherheit

SQLite speichert pro lokalem Benutzer einen zufälligen Salt sowie Zugriffstoken und Refresh-Token AES-256-GCM-verschlüsselt. Der AES-Schlüssel wird mit scrypt aus `TOKEN_ENCRYPTION_KEY` und dem Salt abgeleitet. Das Benutzerpasswort wird nicht in der Session gespeichert; im signierten Flask-Session-Cookie liegt nur die Benutzer-ID. Tokens bleiben pro Benutzerkonto getrennt. `TOKEN_ENCRYPTION_KEY` muss stabil und geheim bleiben: Bei Verlust oder Änderung können gespeicherte Tokens nicht mehr entschlüsselt werden; wer Schlüssel und Datenbank erlangt, kann alle Tokens entschlüsseln. `users.db` und Backups enthalten vertrauliche Daten und sollten nicht veröffentlicht oder geteilt werden.

Die App sollte nur lokal bzw. hinter einer abgesicherten HTTPS-Konfiguration betrieben werden. OAuth-Client-Secret und `FLASK_SECRET` nicht veröffentlichen.
