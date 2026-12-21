import base64
import io
import json
import hashlib
import os
import re
import secrets
import sqlite3
import time
import urllib.parse
import urllib.request
from functools import wraps

from dotenv import load_dotenv

# load_dotenv(os.path.join(os.path.dirname(__file__), ".env"))

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from flask import Flask, flash, redirect, render_template, request, send_from_directory, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET", secrets.token_hex(32))
DB_PATH = os.environ.get(
    "DATABASE_PATH",
    os.path.join(os.path.dirname(__file__), "data", "users.db"),
)
os.makedirs(os.path.dirname(os.path.abspath(DB_PATH)), exist_ok=True)
SPOTIFY_CLIENT_ID = os.environ.get("SPOTIFY_CLIENT_ID", "")
SPOTIFY_CLIENT_SECRET = os.environ.get("SPOTIFY_CLIENT_SECRET", "")
TOKEN_ENCRYPTION_KEY = os.environ.get("TOKEN_ENCRYPTION_KEY", "")
SPOTIFY_REDIRECT_URI = os.environ.get("SPOTIFY_REDIRECT_URI", "http://127.0.0.1:5000/callback")
SCOPES = (
    "user-modify-playback-state "
    "user-read-playback-state "
    "playlist-read-private "
    "playlist-read-collaborative"
)


def db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    with db() as conn:
        conn.execute("""CREATE TABLE IF NOT EXISTS users (
            id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL,
            password_hash TEXT NOT NULL, salt BLOB NOT NULL,
            token BLOB, token_expiry INTEGER, refresh_token BLOB
        )""")


def token_key(salt):
    if not TOKEN_ENCRYPTION_KEY:
        raise RuntimeError("TOKEN_ENCRYPTION_KEY must be configured")
    return hashlib.scrypt(TOKEN_ENCRYPTION_KEY.encode(), salt=salt, n=2**14, r=8, p=1, dklen=32)


def encrypt(value, salt):
    nonce = secrets.token_bytes(12)
    return nonce + AESGCM(token_key(salt)).encrypt(nonce, value.encode(), None)


def decrypt(value, salt):
    if not value:
        return None
    try:
        return AESGCM(token_key(salt)).decrypt(value[:12], value[12:], None).decode()
    except Exception:
        return None


def current_user():
    uid = session.get("uid")
    if not uid:
        return None
    with db() as conn:
        return conn.execute("SELECT * FROM users WHERE id=?", (uid,)).fetchone()


def login_required(fn):
    @wraps(fn)
    def wrapped(*args, **kwargs):
        if not current_user():
            return redirect(url_for("login"))
        return fn(*args, **kwargs)
    return wrapped


def spotify_request(path, token, method="GET", data=None):
    req = urllib.request.Request(
        "https://api.spotify.com/v1/" + path,
        data=data,
        headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"},
        method=method,
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def spotify_json(path, token):
    status, body = spotify_request(path, token)
    if status != 200:
        raise ValueError(f"Spotify API returned {status}")
    return json.loads(body)


def user_token(user):
    if not TOKEN_ENCRYPTION_KEY or not user["token"]:
        return None
    token = decrypt(user["token"], user["salt"])
    expiry = user["token_expiry"] or 0
    refresh = decrypt(user["refresh_token"], user["salt"])
    if token and expiry > int(time.time()) + 60:
        return token
    if not refresh or not SPOTIFY_CLIENT_ID or not SPOTIFY_CLIENT_SECRET:
        return None
    credentials = base64.b64encode(f"{SPOTIFY_CLIENT_ID}:{SPOTIFY_CLIENT_SECRET}".encode()).decode()
    body = urllib.parse.urlencode({"grant_type": "refresh_token", "refresh_token": refresh}).encode()
    req = urllib.request.Request("https://accounts.spotify.com/api/token", data=body, headers={
        "Authorization": "Basic " + credentials, "Content-Type": "application/x-www-form-urlencoded",
    })
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            payload = __import__("json").loads(response.read())
        with db() as conn:
            conn.execute("UPDATE users SET token=?, token_expiry=?, refresh_token=? WHERE id=?",
                          (encrypt(payload["access_token"], user["salt"]),
                          int(time.time()) + payload.get("expires_in", 3600),
                           encrypt(payload.get("refresh_token", refresh), user["salt"]), user["id"]))
        return payload["access_token"]
    except Exception:
        return None


@app.route("/")
def index():
    user = current_user()
    if not user:
        return redirect(url_for("login"))
    connected = bool(user["token"])
    return render_template("index.html", user=user["username"], connected=connected,
                           spotify_ready=bool(SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET))


@app.route("/sw.js")
def service_worker():
    response = send_from_directory("static", "sw.js", mimetype="application/javascript")
    response.headers["Service-Worker-Allowed"] = "/"
    return response


@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        username, password = request.form.get("username", "").strip(), request.form.get("password", "")
        if len(username) < 3 or len(password) < 8:
            flash("Benutzername: mindestens 3 Zeichen. Passwort: mindestens 8 Zeichen.")
        else:
            salt = secrets.token_bytes(16)
            try:
                with db() as conn:
                    cur = conn.execute("INSERT INTO users(username,password_hash,salt) VALUES(?,?,?)",
                                       (username, generate_password_hash(password), salt))
                session.clear()
                session["uid"] = cur.lastrowid
                return redirect(url_for("index"))
            except sqlite3.IntegrityError:
                flash("Dieser Benutzername ist bereits vergeben.")
    return render_template("auth.html", title="Konto erstellen")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username, password = request.form.get("username", "").strip(), request.form.get("password", "")
        with db() as conn:
            user = conn.execute("SELECT * FROM users WHERE username=?", (username,)).fetchone()
        if user and check_password_hash(user["password_hash"], password):
            session.clear()
            session["uid"] = user["id"]
            return redirect(url_for("index"))
        flash("Anmeldung fehlgeschlagen.")
    return render_template("auth.html", title="Anmelden")


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.route("/connect")
@login_required
def connect():
    if not SPOTIFY_CLIENT_ID or not SPOTIFY_CLIENT_SECRET:
        flash("Spotify ist noch nicht konfiguriert. Bitte Client-ID und Secret setzen.")
        return redirect(url_for("index"))
    state = secrets.token_urlsafe(24)
    session["oauth_state"] = state
    query = urllib.parse.urlencode({"client_id": SPOTIFY_CLIENT_ID, "response_type": "code",
                                    "redirect_uri": SPOTIFY_REDIRECT_URI, "scope": SCOPES, "state": state,
                                    "show_dialog": "true"})
    return redirect("https://accounts.spotify.com/authorize?" + query)


@app.route("/settings")
@login_required
def settings():
    user = current_user()
    return render_template("settings.html", user=user["username"], connected=bool(user["token"]),
                           spotify_ready=bool(SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET))


@app.route("/disconnect", methods=["POST"])
@login_required
def disconnect():
    user = current_user()
    with db() as conn:
        conn.execute("UPDATE users SET token=NULL, token_expiry=NULL, refresh_token=NULL WHERE id=?",
                     (user["id"],))
    flash("Spotify-Verbindung wurde getrennt.")
    return redirect(url_for("settings"))


@app.route("/stack", methods=["GET", "POST"])
@login_required
def stack():
    if request.method == "GET":
        return render_template("stack.html", user=current_user()["username"])

    playlist_url = request.form.get("playlist_url", "").strip()
    match = re.fullmatch(r"https?://open\.spotify\.com/playlist/([A-Za-z0-9]+)(?:\?[^\s]*)?", playlist_url)
    if not match:
        if request.headers.get("X-Requested-With") == "fetch":
            return {"ok": False, "message": "Bitte einen gültigen Spotify-Playlist-Link eingeben."}, 400
        flash("Bitte einen gültigen Spotify-Playlist-Link eingeben.")
        return redirect(url_for("stack"))
    user = current_user()
    token = user_token(user)
    if not token:
        if request.headers.get("X-Requested-With") == "fetch":
            return {"ok": False, "message": "Bitte zuerst Spotify verbinden."}, 401
        flash("Bitte zuerst Spotify verbinden.")
        return redirect(url_for("stack"))

    try:
        playlist_id = match.group(1)
        tracks = []
        next_url = f"playlists/{playlist_id}/items?limit=100"
        while next_url:
            page = spotify_json(next_url, token)
            for entry in page.get("items", []):
                item = entry.get("item") or entry.get("track") or {}
                if item.get("type") == "track":
                    tracks.append(item)
            next_url = page.get("next")
            if next_url:
                parsed = urllib.parse.urlparse(next_url)
                if parsed.hostname != "api.spotify.com":
                    raise ValueError("Unexpected Spotify pagination URL")
                next_url = parsed.path.removeprefix("/v1/") + ("?" + parsed.query if parsed.query else "")
        if not tracks:
            if request.headers.get("X-Requested-With") == "fetch":
                return {"ok": False, "message": "Die Playlist enthält keine abrufbaren Tracks."}, 400
            flash("Spotify hat keine Tracks für diesen Playlist-Link zurückgegeben. Prüfe, ob es eine normale Musik-Playlist ist, ob dein Konto Zugriff darauf hat und ob der Spotify-Zugriff nach dem Hinzufügen der Playlist-Berechtigungen erneuert wurde.")
            return redirect(url_for("stack"))
        from flask import send_file
        pdf = build_stack_pdf(tracks)
        if request.form.get("action") == "share":
            return send_file(io.BytesIO(pdf), mimetype="application/pdf", as_attachment=True,
                             download_name="josiejam-karten.pdf")
        return send_file(io.BytesIO(pdf), mimetype="application/pdf", as_attachment=False,
                         download_name="josiejam-karten.pdf")
    except Exception as error:
        app.logger.exception("Create Stack failed")
        if request.headers.get("X-Requested-With") == "fetch":
            return {"ok": False, "message": str(error) or "PDF konnte nicht erstellt werden."}, 400
        flash(f"Playlist konnte nicht verarbeitet werden: {error}")
        return redirect(url_for("stack"))


def build_stack_pdf(tracks):
    import qrcode
    from reportlab.pdfbase import pdfmetrics
    from reportlab.lib.pagesizes import A4, landscape
    from reportlab.lib.utils import ImageReader
    from reportlab.pdfgen import canvas

    width, height = landscape(A4)
    margin = 18
    columns, rows = 4, 3
    card_w = (width - 2 * margin) / columns
    card_h = (height - 2 * margin) / rows
    output = io.BytesIO()
    pdf = canvas.Canvas(output, pagesize=(width, height))

    def wrap_text(text, max_width, font_name, font_size):
        words = str(text or "").split()
        lines, current = [], ""
        for word in words:
            candidate = f"{current} {word}".strip()
            if pdf.stringWidth(candidate, font_name, font_size) <= max_width:
                current = candidate
                continue
            if current:
                lines.append(current)
            current = ""
            # Break exceptionally long words without dropping characters.
            piece = ""
            for char in word:
                if pdf.stringWidth(piece + char, font_name, font_size) > max_width and piece:
                    lines.append(piece)
                    piece = char
                else:
                    piece += char
            current = piece
        if current:
            lines.append(current)
        return lines

    def draw_centered_lines(lines, center_x, zone_bottom, zone_top, font_name, font_size):
        # Center the visual text block (ascent..descent) inside its zone so
        # title and artist blocks mirror each other around the card center.
        ascent, descent = pdfmetrics.getAscentDescent(font_name, font_size)
        leading = font_size + 2
        zone_center = (zone_bottom + zone_top) / 2
        baseline = zone_center - (ascent + descent) / 2 + (len(lines) - 1) * leading / 2
        pdf.setFont(font_name, font_size)
        for line_no, line in enumerate(lines):
            pdf.drawCentredString(center_x, baseline - line_no * leading, line)

    def draw_cut_lines():
        # Dashed grid lines mark where the cards have to be cut apart.
        pdf.saveState()
        pdf.setStrokeColorRGB(0.55, 0.55, 0.55)
        pdf.setLineWidth(0.5)
        pdf.setDash(4, 3)
        for col in range(columns + 1):
            x = margin + col * card_w
            pdf.line(x, margin, x, height - margin)
        for row in range(rows + 1):
            y = margin + row * card_h
            pdf.line(margin, y, width - margin, y)
        pdf.restoreState()

    for start in range(0, len(tracks), columns * rows):
        batch = tracks[start:start + columns * rows]
        for index in range(columns * rows):
            col, row = index % columns, index // columns
            x, y = margin + col * card_w, height - margin - (row + 1) * card_h
            if index < len(batch):
                track = batch[index]
                code = qrcode.make(track.get("external_urls", {}).get("spotify", ""))
                qr_buffer = io.BytesIO()
                code.save(qr_buffer, format="PNG")
                qr_size = min(card_w, card_h) * 0.82
                pdf.drawImage(ImageReader(io.BytesIO(qr_buffer.getvalue())),
                              x + (card_w - qr_size) / 2, y + (card_h - qr_size) / 2,
                              width=qr_size, height=qr_size)
        draw_cut_lines()
        pdf.showPage()

        # Landscape duplex with flip on the long edge mirrors the rows.
        for index in range(columns * rows):
            col, row = index % columns, index // columns
            row = rows - 1 - row
            x, y = margin + col * card_w, height - margin - (row + 1) * card_h
            pdf.setFillColorRGB(1, 1, 1)
            pdf.rect(x, y, card_w, card_h, fill=1, stroke=0)
            if index < len(batch):
                track = batch[index]
                artists = ", ".join(artist.get("name", "") for artist in track.get("artists", []))
                year = (track.get("album", {}).get("release_date") or "")[:4]
                center_x = x + card_w / 2
                text_width = card_w * 0.72
                pdf.setFillColorRGB(0.05, 0.05, 0.05)

                # Symmetric title/year/artist layout around the card's vertical center.
                title_top = y + card_h * 0.86
                title_bottom = y + card_h * 0.68
                title_size = 15
                title_lines = wrap_text(track.get("name", ""), text_width, "Helvetica-Bold", title_size)
                while title_size > 8 and (
                    len(title_lines) * (title_size + 2) > title_top - title_bottom
                    or any(pdf.stringWidth(line, "Helvetica-Bold", title_size) > text_width for line in title_lines)
                ):
                    title_size -= 1
                    title_lines = wrap_text(track.get("name", ""), text_width, "Helvetica-Bold", title_size)
                draw_centered_lines(title_lines, center_x, title_bottom, title_top,
                                    "Helvetica-Bold", title_size)

                pdf.setStrokeColorRGB(0.65, 0.65, 0.65)
                pdf.setLineWidth(0.6)
                pdf.line(x + card_w * 0.18, y + card_h * 0.63,
                         x + card_w * 0.82, y + card_h * 0.63)

                year_size = 30
                ascent, descent = pdfmetrics.getAscentDescent("Helvetica-Bold", year_size)
                year_baseline = y + card_h / 2 - (ascent + descent) / 2
                pdf.setFont("Helvetica-Bold", year_size)
                pdf.drawCentredString(center_x, year_baseline, year or "—")

                artist_top = y + card_h * 0.32
                artist_bottom = y + card_h * 0.14
                artist_size = 13
                artist_lines = wrap_text(artists, text_width, "Helvetica-Bold", artist_size)
                while artist_size > 8 and (
                    len(artist_lines) * (artist_size + 2) > artist_top - artist_bottom
                    or any(pdf.stringWidth(line, "Helvetica-Bold", artist_size) > text_width for line in artist_lines)
                ):
                    artist_size -= 1
                    artist_lines = wrap_text(artists, text_width, "Helvetica-Bold", artist_size)
                draw_centered_lines(artist_lines, center_x, artist_bottom, artist_top,
                                    "Helvetica-Bold", artist_size)

                pdf.setStrokeColorRGB(0.65, 0.65, 0.65)
                pdf.setLineWidth(0.6)
                pdf.line(x + card_w * 0.18, y + card_h * 0.37,
                         x + card_w * 0.82, y + card_h * 0.37)
        draw_cut_lines()
        pdf.showPage()
    pdf.save()
    return output.getvalue()


@app.route("/callback")
@login_required
def callback():
    if request.args.get("state") != session.pop("oauth_state", None):
        flash("Spotify-Verbindung fehlgeschlagen (ungültiger State).")
        return redirect(url_for("index"))
    if request.args.get("error"):
        flash("Spotify-Verbindung wurde abgebrochen.")
        return redirect(url_for("index"))
    credentials = base64.b64encode(f"{SPOTIFY_CLIENT_ID}:{SPOTIFY_CLIENT_SECRET}".encode()).decode()
    body = urllib.parse.urlencode({"grant_type": "authorization_code", "code": request.args.get("code", ""),
                                   "redirect_uri": SPOTIFY_REDIRECT_URI}).encode()
    req = urllib.request.Request("https://accounts.spotify.com/api/token", data=body, headers={
        "Authorization": "Basic " + credentials, "Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            payload = __import__("json").loads(response.read())
        user = current_user()
        with db() as conn:
            conn.execute("UPDATE users SET token=?, token_expiry=?, refresh_token=? WHERE id=?",
                          (encrypt(payload["access_token"], user["salt"]),
                          int(time.time()) + payload.get("expires_in", 3600),
                           encrypt(payload.get("refresh_token", ""), user["salt"]), user["id"]))
        flash("Spotify wurde verbunden.", "success")
    except Exception:
        flash("Spotify-Verbindung fehlgeschlagen. Bitte Konfiguration prüfen.")
    return redirect(url_for("index"))


@app.route("/play", methods=["POST"])
@login_required
def play():
    link = (request.get_json(silent=True) or request.form).get("uri", "").strip()
    match = re.fullmatch(r"https?://open\.spotify\.com/(track|episode)/([A-Za-z0-9]+)(?:\?[^\s]*)?", link)
    if not match:
        return {"ok": False, "message": "Kein gültiger Spotify-Musiklink."}, 400
    user = current_user()
    token = user_token(user)
    if not token:
        return {"ok": False, "message": "Bitte zuerst Spotify verbinden."}, 401
    kind, item_id = match.groups()
    status, body = spotify_request("me/player/play", token, "PUT",
                                  __import__("json").dumps({"uris": [f"spotify:{kind}:{item_id}"]}).encode())
    if status in (200, 202, 204):
        return {"ok": True, "message": "Wiedergabe gestartet."}
    if status == 404:
        message = "Kein aktives Spotify-Wiedergabegerät gefunden. Öffne Spotify auf einem Gerät und versuche es erneut."
    elif status == 403:
        message = "Spotify Premium ist für die Wiedergabe erforderlich."
    else:
        message = "Wiedergabe nicht möglich. Prüfe deine Spotify-Verbindung."
    return {"ok": False, "message": message}, status


@app.route("/toggle", methods=["POST"])
@login_required
def toggle():
    user = current_user()
    token = user_token(user)
    if not token:
        return {"ok": False, "message": "Bitte zuerst Spotify verbinden."}, 401
    status, _ = spotify_request("me/player", token)
    if status != 200:
        return {"ok": False, "message": "Kein aktives Wiedergabegerät gefunden."}, 404
    state = __import__("json").loads(_)
    action = "pause" if state.get("is_playing") else "play"
    status, _ = spotify_request("me/player/" + action, token, "PUT")
    return ({"ok": status in (200, 202, 204),
             "message": "Wiedergabe gestoppt." if action == "pause" else "Wiedergabe fortgesetzt."},
            200 if status in (200, 202, 204) else status)


@app.route("/stop", methods=["POST"])
@login_required
def stop():
    user = current_user()
    token = user_token(user)
    if not token:
        return {"ok": False, "message": "Spotify ist nicht verbunden."}, 401
    status, _ = spotify_request("me/player/pause", token, "PUT")
    if status in (200, 202, 204):
        return {"ok": True}
    if status == 404:
        return {"ok": True}
    return {"ok": False, "message": "Wiedergabe konnte nicht gestoppt werden."}, status


@app.route("/devices", methods=["GET"])
@login_required
def devices():
    token = user_token(current_user())
    if not token:
        return {"ok": False, "message": "Bitte zuerst Spotify verbinden."}, 401
    status, body = spotify_request("me/player/devices", token)
    if status != 200:
        return {"ok": False, "message": "Spotify-Geräte konnten nicht geprüft werden."}, status
    data = json.loads(body)
    active = next((device for device in data.get("devices", []) if device.get("is_active")), None)
    if active:
        return {"ok": True, "device": active.get("name", "Wiedergabegerät")}
    if data.get("devices"):
        return {"ok": False, "message": "Spotify ist verbunden, aber kein Gerät aktiv. Öffne Spotify auf einem Gerät."}, 409
    return {"ok": False, "message": "Kein Spotify-Gerät gefunden. Öffne Spotify auf einem Gerät."}, 404


init_db()

if __name__ == "__main__":
    app.run(
        host=os.environ.get("HOST", "0.0.0.0"),
        port=int(os.environ.get("PORT", "5000")),
        debug=False,
        ssl_context=(os.environ["SSL_CERT_FILE"], os.environ["SSL_KEY_FILE"])
        if os.environ.get("SSL_CERT_FILE") and os.environ.get("SSL_KEY_FILE")
        else None,
    )
