document.addEventListener("DOMContentLoaded", () => {
  const status = document.getElementById("status");
  const scanButton = document.getElementById("scanButton");
  const reader = document.getElementById("reader");
  const scanCard = document.getElementById("scanCard");
  const cameraCard = document.getElementById("cameraCard");
  const playCard = document.getElementById("playCard");
  const toggleIcon = document.getElementById("toggleIcon");
  const vinyl = document.getElementById("vinyl");
  const fullscreenButton = document.getElementById("fullscreenButton");
  const turntable = document.getElementById("turntable");
  const loadingOverlay = document.getElementById("loadingOverlay");
  const loadingText = document.getElementById("loadingText");
  let scanner = null;
  let scanning = false;
  let scanningFromPlayer = false;
  let currentLink = "";
  const showCard = card => {
    [scanCard, cameraCard, playCard].forEach(item => item.classList.toggle("hidden", item !== card));
  };
  const menu = document.getElementById("sideMenu");
  const shade = document.getElementById("menuShade");
  const setMenu = open => {
    menu.classList.toggle("open", open);
    shade.classList.toggle("visible", open);
    menu.setAttribute("aria-hidden", String(!open));
  };
  const syncMenuVisibility = () => {
    const onHome = !playCard || playCard.classList.contains("hidden");
    const onScanHome = scanCard && !scanCard.classList.contains("hidden");
    const showMenu = Boolean(onHome && onScanHome);
    document.getElementById("menuOpen").classList.toggle("hidden", !showMenu);
    if (!showMenu) setMenu(false);
  };
  const showAppCard = card => {
    showCard(card);
    syncMenuVisibility();
    syncFullscreenButton();
  };
  function syncFullscreenButton() {
    fullscreenButton.classList.toggle(
      "visible",
      !playCard.classList.contains("hidden") && !document.fullscreenElement
    );
  }
  function ensurePlayerFullscreen() {
    if (playCard.classList.contains("hidden") || document.fullscreenElement) return;
    if (document.documentElement.requestFullscreen) {
      document.documentElement.requestFullscreen().catch(() => {});
    }
  }
  document.addEventListener("fullscreenchange", syncFullscreenButton);
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) syncFullscreenButton();
  });
  window.addEventListener("pageshow", syncFullscreenButton);
  document.getElementById("menuOpen").addEventListener("click", () => setMenu(true));
  document.getElementById("menuClose").addEventListener("click", () => setMenu(false));
  shade.addEventListener("click", () => setMenu(false));
  const message = (text, error = false) => {
    if (!status) return;
    if (!error) {
      status.textContent = "";
      status.classList.add("hidden");
      status.classList.remove("error");
      return;
    }
    status.textContent = text;
    status.classList.remove("hidden");
    status.classList.add("error");
  };
  const showLoading = text => {
    loadingText.textContent = text;
    loadingOverlay.classList.remove("hidden");
  };
  const hideLoading = () => loadingOverlay.classList.add("hidden");
  async function send(url, body = {}) {
    try {
      const response = await fetch(url, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(body)});
      const result = await response.json();
      message(result.message || (result.ok ? "Fertig." : "Aktion fehlgeschlagen."), !result.ok);
      return result.ok;
    } catch {
      message("Verbindung zum Server fehlgeschlagen.", true);
      return false;
    }
  }
  async function play(decoded) {
    if (!/^https?:\/\/open\.spotify\.com\/(track|episode)\/[A-Za-z0-9]+(?:\?[^\s]*)?$/.test(decoded)) {
      hideLoading();
      showAppCard(scanCard);
      message("Das ist kein gültiger Spotify-Musiklink.", true);
      return;
    }
    showLoading("Starte die Musik…");
    const ok = await send("/play", {uri: decoded});
    hideLoading();
    if (ok) {
      currentLink = decoded;
      vinyl.classList.add("spinning");
      toggleIcon.textContent = "Ⅱ";
      document.getElementById("toggleButton").setAttribute("aria-label", "Pause");
      showAppCard(playCard);
      message("Wiedergabe gestartet.");
    } else {
      showAppCard(scanCard);
    }
  }
  async function startScan() {
    scanningFromPlayer = !playCard.classList.contains("hidden");
    showLoading("Kamera wird geöffnet…");
    turntable.classList.add("arming");
    try {
      const response = await fetch("/devices");
      const state = await response.json();
      if (!state.ok) {
        hideLoading();
        turntable.classList.remove("arming");
        message(state.message || "Kein aktives Spotify-Gerät gefunden.", true);
        return;
      }
    } catch {
      hideLoading();
      turntable.classList.remove("arming");
      message("Spotify-Gerät konnte nicht geprüft werden.", true);
      return;
    }
    if (!window.Html5Qrcode) {
      hideLoading();
      scanningFromPlayer = false;
      turntable.classList.remove("arming");
      message("QR-Scanner konnte nicht geladen werden. Internetverbindung prüfen.", true);
      return;
    }
    showAppCard(cameraCard);
    if (scanning) {
      await scanner.stop();
      scanning = false;
      reader.classList.remove("visible");
      showAppCard(scanCard);
      message("Scan abgebrochen.");
      return;
    }
    try {
      scanner = new Html5Qrcode("reader");
      await scanner.start({facingMode: "environment"}, {fps: 10, qrbox: {width: 240, height: 240}},
        async text => {
          if (!scanning) return;
          scanning = false;
          await scanner.stop();
          reader.classList.remove("visible");
          if (navigator.vibrate) navigator.vibrate(80);
          showLoading("QR-Code erkannt…");
          await play(text);
        }, () => {});
      scanning = true;
      turntable.classList.remove("arming");
      reader.classList.add("visible");
      // Camera permission may interrupt the original gesture; request fullscreen
      // once the camera is active, before scanning begins.
      if (!scanningFromPlayer && !document.fullscreenElement && document.documentElement.requestFullscreen) {
        document.documentElement.requestFullscreen().catch(() => {});
      }
      hideLoading();
      message("Kamera aktiv – QR-Code scannen.");
    } catch {
      hideLoading();
      scanningFromPlayer = false;
      turntable.classList.remove("arming");
      showAppCard(scanCard);
      message("Kamera nicht verfügbar. Verwende HTTPS oder localhost und erlaube den Kamerazugriff.", true);
    }
  }
  scanButton.addEventListener("click", startScan);
  document.getElementById("nextSongButton").addEventListener("click", () => {
    ensurePlayerFullscreen();
    startScan();
  });
  fullscreenButton.addEventListener("click", async () => {
    if (!document.documentElement.requestFullscreen) {
      message("Vollbild wird von diesem Browser nicht unterstützt.", true);
      return;
    }
    try { await document.documentElement.requestFullscreen(); }
    catch { message("Vollbild kann in diesem Browser nicht aktiviert werden.", true); }
  });
  document.getElementById("exitPlayer").addEventListener("click", async () => {
    await send("/stop");
    if (document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch {}
    }
    vinyl.classList.remove("spinning");
    showAppCard(scanCard);
    message("Player beendet.");
  });
  document.getElementById("cancelScan").addEventListener("click", async () => {
    hideLoading();
    if (scanning && scanner) await scanner.stop().catch(() => {});
    scanning = false;
    turntable.classList.remove("arming");
    reader.classList.remove("visible");
    if (scanningFromPlayer) await send("/stop");
    scanningFromPlayer = false;
    showAppCard(scanCard);
    if (document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch {}
    }
    message("Scan abgebrochen.");
  });
  document.getElementById("toggleButton").addEventListener("click", async () => {
    ensurePlayerFullscreen();
    const result = await send("/toggle");
    if (result) {
      const paused = toggleIcon.textContent === "Ⅱ";
      toggleIcon.textContent = paused ? "▶" : "Ⅱ";
      vinyl.classList.toggle("spinning", !paused);
      document.getElementById("toggleButton").setAttribute("aria-label", paused ? "Fortsetzen" : "Pause");
    }
  });
});
