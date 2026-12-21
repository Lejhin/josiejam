document.addEventListener("DOMContentLoaded", () => {
  const spotifyDialog = document.getElementById("spotifyDialog");
  if (spotifyDialog?.showModal) {
    spotifyDialog.showModal();
    document.getElementById("spotifyDialogLater").addEventListener("click", () => spotifyDialog.close());
  }

  document.querySelectorAll(".notice.success").forEach(notice => {
    window.setTimeout(() => {
      notice.classList.add("dismissed");
      window.setTimeout(() => notice.remove(), 300);
    }, 3500);
  });

  const status = document.getElementById("status");
  if (status.classList.contains("connection-error")) {
    window.setTimeout(() => {
      if (!status.classList.contains("connection-error")) return;
      status.classList.add("dismissed");
      window.setTimeout(() => {
        if (status.classList.contains("connection-error")) status.classList.add("hidden");
      }, 300);
    }, 4500);
  }
  const scanButton = document.getElementById("scanButton");
  const reader = document.getElementById("reader");
  const scanCard = document.getElementById("scanCard");
  const playCard = document.getElementById("playCard");
  const vinyl = document.getElementById("vinyl");
  const playerTonearm = document.getElementById("playerTonearm");
  const nextSongButton = document.getElementById("nextSongButton");
  const cameraDialog = document.getElementById("cameraDialog");
  const playerDeckWidth = () => playerTonearm.parentElement.clientWidth;
  const fullscreenButton = document.getElementById("fullscreenButton");
  const turntable = document.getElementById("turntable");
  const loadingOverlay = document.getElementById("loadingOverlay");
  const loadingText = document.getElementById("loadingText");
  let loadingAnimation = null;
  const stageAnimations = new WeakMap();
  const stageCards = [scanCard, playCard];
  let scanner = null;
  let nativeStream = null;
  let nativeVideo = null;
  let nativeFrame = 0;
  let nativeDetector = null;
  let scanning = false;
  let scanStartPending = false;
  let scanGeneration = 0;
  let scanningFromPlayer = false;
  let currentLink = "";
  let playbackPlaying = false;
  let needleDrag = null;
  let needleFrame = 0;
  const showCard = card => {
    const active = stageCards.find(item => !item.classList.contains("hidden"));
    if (active === card) return;
    stageCards.forEach(item => {
      if (item !== card) item.classList.add("hidden");
    });
    card.classList.remove("hidden");
    if (!card.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    stageAnimations.get(card)?.cancel();
    const animation = card.animate(
      [
        {opacity: 0, transform: "translateY(10px) scale(.985)"},
        {opacity: 1, transform: "translateY(0) scale(1)"}
      ],
      {duration: 260, easing: "cubic-bezier(.2,.7,.25,1)"}
    );
    stageAnimations.set(card, animation);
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
    status.classList.remove("connection-error", "dismissed");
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
    loadingAnimation?.cancel();
    loadingOverlay.classList.remove("hidden");
    if (loadingOverlay.animate && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      loadingAnimation = loadingOverlay.animate(
        [{opacity: 0}, {opacity: 1}],
        {duration: 180, easing: "ease-out"}
      );
    }
  };
  const hideLoading = () => {
    loadingAnimation?.cancel();
    if (loadingOverlay.classList.contains("hidden")) return;
    if (!loadingOverlay.animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      loadingOverlay.classList.add("hidden");
      return;
    }
    const animation = loadingOverlay.animate(
      [{opacity: 1}, {opacity: 0}],
      {duration: 180, easing: "ease-in"}
    );
    loadingAnimation = animation;
    animation.onfinish = () => {
      if (loadingAnimation !== animation) return;
      loadingOverlay.classList.add("hidden");
      loadingAnimation = null;
    };
  };
  const dropNeedle = () => {
    playCard.classList.remove("needle-down");
    void playerTonearm.offsetWidth;
    requestAnimationFrame(() => playCard.classList.add("needle-down"));
  };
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
  const updatePlaybackVisual = playing => {
    playbackPlaying = playing;
    playCard.classList.toggle("needle-down", playing);
    if (playing) {
      vinyl.classList.add("spinning");
      vinyl.classList.remove("paused");
    } else if (vinyl.classList.contains("spinning")) {
      vinyl.classList.add("paused");
    }
    playerTonearm.classList.remove("dragging");
    playerTonearm.style.removeProperty("--needle-angle");
    playerTonearm.setAttribute("aria-valuenow", playing ? "100" : "0");
    playerTonearm.setAttribute("aria-valuetext", playing ? "Wiedergabe; Nadel auf der Platte" : "Gestoppt; Nadel angehoben");
  };
  const setPlayback = async playing => {
    if (playing === playbackPlaying) {
      updatePlaybackVisual(playing);
      return;
    }
    const previousPlayback = playbackPlaying;
    updatePlaybackVisual(playing);
    if (!await send("/toggle")) updatePlaybackVisual(previousPlayback);
  };
  playerTonearm.addEventListener("pointerdown", event => {
    if (playCard.classList.contains("hidden")) return;
    event.preventDefault();
    needleDrag = {
      pointerId: event.pointerId,
      startX: event.clientX,
      currentX: event.clientX,
      deckWidth: playerDeckWidth(),
      angle: playbackPlaying ? 60 : 0,
      startAngle: playbackPlaying ? 60 : 0
    };
    playerTonearm.setPointerCapture(event.pointerId);
    playerTonearm.classList.add("dragging");
  });
  playerTonearm.addEventListener("pointermove", event => {
    if (!needleDrag || event.pointerId !== needleDrag.pointerId) return;
    needleDrag.currentX = event.clientX;
    if (needleFrame) return;
    needleFrame = requestAnimationFrame(() => {
      needleFrame = 0;
      if (!needleDrag) return;
      const sensitivity = 60 / Math.max(100, needleDrag.deckWidth * 0.42);
      needleDrag.angle = Math.max(0, Math.min(60,
        needleDrag.startAngle - (needleDrag.currentX - needleDrag.startX) * sensitivity));
      playerTonearm.style.setProperty("--needle-angle", `${needleDrag.angle}deg`);
      playerTonearm.setAttribute("aria-valuenow", String(Math.round(needleDrag.angle / 60 * 100)));
    });
  });
  const finishNeedleDrag = async (event, cancelled = false) => {
    if (!needleDrag || event.pointerId !== needleDrag.pointerId) return;
    if (needleFrame) {
      cancelAnimationFrame(needleFrame);
      needleFrame = 0;
    }
    const sensitivity = 60 / Math.max(100, needleDrag.deckWidth * 0.42);
    const angle = Math.max(0, Math.min(60,
      needleDrag.startAngle - (needleDrag.currentX - needleDrag.startX) * sensitivity));
    const targetPlaying = cancelled ? playbackPlaying : angle >= 30;
    needleDrag = null;
    if (playerTonearm.hasPointerCapture(event.pointerId)) playerTonearm.releasePointerCapture(event.pointerId);
    await setPlayback(targetPlaying);
  };
  playerTonearm.addEventListener("pointerup", event => finishNeedleDrag(event));
  playerTonearm.addEventListener("pointercancel", event => finishNeedleDrag(event, true));
  playerTonearm.addEventListener("keydown", event => {
    if (event.key === "ArrowLeft") {
      event.preventDefault();
      setPlayback(true);
    } else if (event.key === "ArrowRight") {
      event.preventDefault();
      setPlayback(false);
    }
  });
  async function play(decoded) {
    if (!/^https?:\/\/open\.spotify\.com\/(track|episode)\/[A-Za-z0-9]+(?:\?[^\s]*)?$/.test(decoded)) {
      hideLoading();
      showAppCard(scanCard);
      message("Das ist kein gültiger Spotify-Musiklink.", true);
      return;
    }
    showAppCard(playCard);
    dropNeedle();
    const ok = await send("/play", {uri: decoded});
    if (ok) {
      currentLink = decoded;
      updatePlaybackVisual(true);
      message("Wiedergabe gestartet.");
    } else {
      updatePlaybackVisual(false);
      showAppCard(scanCard);
    }
  }
  const stopNativeCamera = () => {
    if (nativeFrame) cancelAnimationFrame(nativeFrame);
    nativeFrame = 0;
    nativeStream?.getTracks().forEach(track => track.stop());
    nativeStream = null;
    nativeVideo?.pause();
    if (nativeVideo) {
      nativeVideo.srcObject = null;
      nativeVideo.remove();
    }
    nativeVideo = null;
    nativeDetector = null;
  };
  const handleDetectedQr = async text => {
    if (!scanning || !/^https?:\/\/open\.spotify\.com\/(track|episode)\/[A-Za-z0-9]+(?:\?[^\s]*)?$/.test(text)) return;
    scanning = false;
    if (scanner) await scanner.stop().catch(() => {});
    stopNativeCamera();
    reader.classList.remove("visible");
    nextSongButton.disabled = false;
    if (cameraDialog.open) cameraDialog.close();
    if (navigator.vibrate) navigator.vibrate(80);
    await play(text);
  };
  async function startScan() {
    if (scanning || scanStartPending) return;
    const generation = ++scanGeneration;
    scanStartPending = true;
    scanningFromPlayer = !playCard.classList.contains("hidden");
    if (scanningFromPlayer) {
      hideLoading();
      playCard.classList.remove("needle-down");
      if (playbackPlaying) setPlayback(false);
    } else {
      scanButton?.classList.add("fading");
      showAppCard(playCard);
      vinyl.classList.remove("disc-enter");
      void vinyl.offsetWidth;
      vinyl.classList.add("disc-enter");
      vinyl.addEventListener("animationend", () => vinyl.classList.remove("disc-enter"), {once: true});
    }
    if (!window.Html5Qrcode && !("BarcodeDetector" in window)) {
      hideLoading();
      showAppCard(scanningFromPlayer ? playCard : scanCard);
      scanningFromPlayer = false;
      scanStartPending = false;
      message("QR-Scanner konnte nicht geladen werden. Internetverbindung prüfen.", true);
      return;
    }
    showAppCard(playCard);
    nextSongButton.disabled = true;
    reader.classList.add("visible");
    cameraDialog.showModal();
    try {
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      const readerBounds = reader.getBoundingClientRect();
      if (readerBounds.width < 80 || readerBounds.height < 60) {
        throw new Error("Kamerafenster ist zu klein");
      }
      let nativeStarted = false;
      if ("BarcodeDetector" in window && navigator.mediaDevices?.getUserMedia) {
        try {
          const formats = await BarcodeDetector.getSupportedFormats();
          if (formats.includes("qr_code")) {
            nativeDetector = new BarcodeDetector({formats: ["qr_code"]});
            nativeStream = await navigator.mediaDevices.getUserMedia({
              video: {
                facingMode: {ideal: "environment"},
                width: {ideal: 1920},
                height: {ideal: 1080}
              }
            });
            nativeVideo = document.createElement("video");
            nativeVideo.autoplay = true;
            nativeVideo.muted = true;
            nativeVideo.playsInline = true;
            nativeVideo.srcObject = nativeStream;
            reader.replaceChildren(nativeVideo);
            await nativeVideo.play();
            scanning = true;
            nativeStarted = true;
          }
        } catch (error) {
          console.info("Native BarcodeDetector unavailable; using html5-qrcode", error);
          stopNativeCamera();
          reader.replaceChildren();
        }
      }
      if (!nativeStarted) {
        if (!window.Html5Qrcode) throw new Error("Kein QR-Scanner im Browser verfügbar");
        scanner = new Html5Qrcode("reader");
        scanning = true;
        await scanner.start({facingMode: "environment"}, {
          fps: 10,
          qrbox: {width: 240, height: 240}
        }, handleDetectedQr, () => {});
      } else {
        const scanNativeFrame = async () => {
          if (!scanning || generation !== scanGeneration || !nativeDetector || !nativeVideo) return;
          try {
            const results = await nativeDetector.detect(nativeVideo);
            const valid = results.find(result =>
              /^https?:\/\/open\.spotify\.com\/(track|episode)\/[A-Za-z0-9]+(?:\?[^\s]*)?$/.test(result.rawValue || "")
            );
            if (valid) {
              await handleDetectedQr(valid.rawValue);
              return;
            }
          } catch {}
          if (scanning && generation === scanGeneration) {
            nativeFrame = requestAnimationFrame(scanNativeFrame);
          }
        };
        nativeFrame = requestAnimationFrame(scanNativeFrame);
      }
      scanStartPending = false;
      if (generation !== scanGeneration) {
        scanning = false;
        if (scanner) await scanner.stop().catch(() => {});
        stopNativeCamera();
        return;
      }
      try {
        const cameraTrack = nativeStream?.getVideoTracks?.()[0]
          || reader.querySelector("video")?.srcObject?.getVideoTracks?.()[0];
        const focusModes = cameraTrack?.getCapabilities?.().focusMode;
        if (focusModes?.includes("continuous")) {
          await cameraTrack.applyConstraints({advanced: [{focusMode: "continuous"}]});
        }
      } catch {}
      // Camera permission may interrupt the original gesture; request fullscreen
      // once the camera is active, before scanning begins.
      if (!scanningFromPlayer && !document.fullscreenElement && document.documentElement.requestFullscreen) {
        document.documentElement.requestFullscreen().catch(() => {});
      }
      hideLoading();
      message("Kamera aktiv – QR-Code scannen.");
    } catch (error) {
      scanStartPending = false;
      if (generation !== scanGeneration) return;
      scanning = false;
      hideLoading();
      reader.classList.remove("visible");
      nextSongButton.disabled = false;
      if (cameraDialog.open) cameraDialog.close();
      showAppCard(scanningFromPlayer ? playCard : scanCard);
      scanningFromPlayer = false;
      scanButton?.classList.remove("fading");
      console.error("QR scanner start failed", error);
      const detail = error?.message ? ` (${error.message})` : "";
      message(`Kamera konnte nicht gestartet werden. Verwende HTTPS/localhost und erlaube den Kamerazugriff.${detail}`, true);
    }
  }
  scanButton?.addEventListener("click", startScan);
  nextSongButton.addEventListener("click", () => {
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
    updatePlaybackVisual(false);
    if (document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch {}
    }
    vinyl.classList.remove("spinning");
    scanButton?.classList.remove("fading");
    showAppCard(scanCard);
    message("Player beendet.");
  });
  const closeScan = async () => {
    if (!scanning && !scanStartPending) return;
    scanGeneration += 1;
    scanning = false;
    hideLoading();
    if (scanner) await scanner.stop().catch(() => {});
    stopNativeCamera();
    reader.classList.remove("visible");
    nextSongButton.disabled = false;
    if (cameraDialog.open) cameraDialog.close();
    const returnToPlayer = scanningFromPlayer;
    scanningFromPlayer = false;
    scanButton?.classList.remove("fading");
    showAppCard(returnToPlayer ? playCard : scanCard);
    if (!returnToPlayer && document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch {}
    }
    message("Scan abgebrochen.");
  };
  document.getElementById("cancelScan").addEventListener("click", closeScan);
  cameraDialog.addEventListener("cancel", event => {
    event.preventDefault();
    closeScan();
  });
});
