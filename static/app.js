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
  const QR_PATTERN = /^https?:\/\/open\.spotify\.com\/(track|episode)\/[A-Za-z0-9]+(?:\?[^\s]*)?$/;
  let scanStream = null;
  let scanVideo = null;
  let scanCanvas = null;
  let scanWasm = null;
  let scanTimer = 0;
  let scanning = false;
  let scanStartPending = false;
  let scanGeneration = 0;
  let scanningFromPlayer = false;
  let resumePlaybackAfterScan = false;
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
  const toastContainer = document.getElementById("toastContainer");
  const notify = (text, error = false) => {
    if (!toastContainer || !text) return;
    const toast = document.createElement("div");
    toast.className = `toast ${error ? "toast-error" : "toast-success"}`;
    toast.setAttribute("role", error ? "alert" : "status");
    const label = document.createElement("span");
    label.className = "toast-text";
    label.textContent = text;
    const close = document.createElement("button");
    close.type = "button";
    close.className = "toast-close";
    close.setAttribute("aria-label", "Benachrichtigung schließen");
    close.textContent = "×";
    toast.append(label, close);
    toastContainer.append(toast);
    let removeTimer = 0;
    let leaving = false;
    const dismiss = () => {
      if (leaving) return;
      leaving = true;
      window.clearTimeout(removeTimer);
      toast.classList.remove("toast-visible");
      window.setTimeout(() => toast.remove(), 220);
    };
    close.addEventListener("click", dismiss);
    requestAnimationFrame(() => toast.classList.add("toast-visible"));
    removeTimer = window.setTimeout(dismiss, error ? 6000 : 3500);
  };
  const message = (text, error = false) => {
    if (error) notify(text, true);
  };
  if (toastContainer?.dataset.connectionError === "1") {
    notify("Spotify ist nicht verbunden. Verbinde dein Konto über die Einstellungen.", true);
  }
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
    if (!QR_PATTERN.test(decoded)) {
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
  const stopCamera = () => {
    if (scanTimer) {
      window.clearTimeout(scanTimer);
      scanTimer = 0;
    }
    scanStream?.getTracks().forEach(track => track.stop());
    scanStream = null;
    if (scanVideo) {
      scanVideo.pause();
      scanVideo.srcObject = null;
      scanVideo.remove();
    }
    scanVideo = null;
  };
  const startCamera = async () => {
    scanStream = await navigator.mediaDevices.getUserMedia({
      video: {
        facingMode: {ideal: "environment"},
        width: {ideal: 1920},
        height: {ideal: 1080}
      },
      audio: false
    });
    scanVideo = document.createElement("video");
    scanVideo.autoplay = true;
    scanVideo.muted = true;
    scanVideo.playsInline = true;
    scanVideo.setAttribute("playsinline", "");
    scanVideo.srcObject = scanStream;
    await scanVideo.play().catch(() => {});
    return scanVideo;
  };
  // The zxing-wasm IIFE is loaded with a defer tag; wait for it without blocking
  // the camera from starting in the background.
  const waitForZXing = async () => {
    const deadline = Date.now() + 8000;
    while (!window.ZXingWASM?.readBarcodes) {
      if (Date.now() > deadline) throw new Error("QR-Scanner konnte nicht geladen werden");
      await new Promise(resolve => window.setTimeout(resolve, 100));
    }
    const wasm = window.ZXingWASM;
    try {
      await wasm.prepareZXingModule?.({fireImmediately: true});
    } catch {}
    return wasm;
  };
  const waitForNeedleAnimation = () => new Promise(resolve => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      resolve();
      return;
    }
    window.setTimeout(resolve, 850);
  });
  const waitForDiscAnimation = () => new Promise(resolve => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      resolve();
      return;
    }
    window.setTimeout(resolve, 750);
  });
  const decodeFrame = async () => {
    if (!scanWasm || !scanVideo || scanVideo.readyState < 2 || !scanVideo.videoWidth) return null;
    const longest = Math.max(scanVideo.videoWidth, scanVideo.videoHeight);
    const scale = Math.min(1, 720 / longest);
    const width = Math.max(1, Math.round(scanVideo.videoWidth * scale));
    const height = Math.max(1, Math.round(scanVideo.videoHeight * scale));
    if (!scanCanvas) scanCanvas = document.createElement("canvas");
    if (scanCanvas.width !== width) scanCanvas.width = width;
    if (scanCanvas.height !== height) scanCanvas.height = height;
    const context = scanCanvas.getContext("2d", {willReadFrequently: true});
    context.drawImage(scanVideo, 0, 0, width, height);
    const imageData = context.getImageData(0, 0, width, height);
    const results = await scanWasm.readBarcodes(imageData, {
      formats: ["QRCode"],
      tryHarder: false,
      maxNumberOfSymbols: 1
    });
    const found = results
      .map(result => result.text || result.rawValue || "")
      .find(text => QR_PATTERN.test(text));
    return found || null;
  };
  const scanLoop = async generation => {
    if (!scanning || generation !== scanGeneration) return;
    const started = performance.now();
    let text = null;
    try {
      text = await decodeFrame();
    } catch {}
    if (text) {
      await handleDetectedQr(text);
      return;
    }
    if (!scanning || generation !== scanGeneration) return;
    const delay = Math.max(0, 90 - (performance.now() - started));
    scanTimer = window.setTimeout(() => scanLoop(generation), delay);
  };
  let pendingDetectedQr = null;
  let scanUiReady = false;
  const completeDetectedQr = async text => {
    if (!QR_PATTERN.test(text)) return;
    stopCamera();
    reader.replaceChildren();
    reader.classList.remove("visible");
    nextSongButton.disabled = false;
    scanButton?.classList.remove("fading");
    resumePlaybackAfterScan = false;
    if (cameraDialog.open) cameraDialog.close();
    if (navigator.vibrate) navigator.vibrate(80);
    await play(text);
  };
  const flushDetectedQr = async () => {
    if (!pendingDetectedQr || !scanUiReady) return;
    const text = pendingDetectedQr;
    pendingDetectedQr = null;
    await completeDetectedQr(text);
  };
  const handleDetectedQr = async text => {
    if (!scanning || !QR_PATTERN.test(text) || pendingDetectedQr) return;
    scanning = false;
    pendingDetectedQr = text;
    if (!scanUiReady) {
      // Keep camera/scan state quiet while the needle/disc animation finishes.
      return;
    }
    await flushDetectedQr();
  };
  async function startScan() {
    if (scanning || scanStartPending) return;
    const generation = ++scanGeneration;
    scanStartPending = true;
    scanUiReady = false;
    pendingDetectedQr = null;
    scanningFromPlayer = !playCard.classList.contains("hidden");
    const resumePlayback = scanningFromPlayer && playbackPlaying;
    resumePlaybackAfterScan = resumePlayback;

    if (scanningFromPlayer) {
      hideLoading();
      if (resumePlayback) {
        setPlayback(false);
      } else {
        playCard.classList.remove("needle-down");
      }
    } else {
      scanButton?.classList.add("fading");
      showAppCard(playCard);
      vinyl.classList.remove("disc-enter");
      void vinyl.offsetWidth;
      vinyl.classList.add("disc-enter");
      vinyl.addEventListener("animationend", () => vinyl.classList.remove("disc-enter"), {once: true});
    }
    showAppCard(playCard);
    nextSongButton.disabled = true;

    if (!navigator.mediaDevices?.getUserMedia) {
      scanStartPending = false;
      nextSongButton.disabled = false;
      scanningFromPlayer = false;
      scanButton?.classList.remove("fading");
      showAppCard(scanCard);
      message("Kamera wird von diesem Browser nicht unterstützt.", true);
      return;
    }

    try {
      // Start camera + decoder immediately; only delay the scan popup until the
      // needle/disc animation has finished.
      const cameraPromise = startCamera();
      const decoderPromise = waitForZXing();
      const animationPromise = scanningFromPlayer ? waitForNeedleAnimation() : waitForDiscAnimation();
      const cameraResult = await Promise.allSettled([cameraPromise, decoderPromise]);
      const failed = cameraResult.find(task => task.status === "rejected");
      if (failed) throw failed.reason;
      const [video, wasm] = cameraResult.map(task => task.value);
      if (generation !== scanGeneration) {
        stopCamera();
        return;
      }
      scanWasm = wasm;
      reader.replaceChildren(video);
      reader.classList.add("visible");
      if (video.isConnected) await video.play().catch(() => {});
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      if (generation !== scanGeneration) {
        stopCamera();
        return;
      }
      try {
        const cameraTrack = scanStream?.getVideoTracks?.()[0];
        const focusModes = cameraTrack?.getCapabilities?.().focusMode;
        if (focusModes?.includes("continuous")) {
          await cameraTrack.applyConstraints({advanced: [{focusMode: "continuous"}]});
        }
      } catch {}

      scanning = true;
      scanStartPending = false;
      scanLoop(generation);

      // Camera permission may interrupt the original gesture; request fullscreen
      // once the camera is active, before scanning begins.
      if (!scanningFromPlayer && !document.fullscreenElement && document.documentElement.requestFullscreen) {
        document.documentElement.requestFullscreen().catch(() => {});
      }
      hideLoading();

      await animationPromise;
      if (generation !== scanGeneration) return;

      if (pendingDetectedQr) {
        scanUiReady = true;
        await flushDetectedQr();
        return;
      }

      // Nothing found during animation: now show the scanner popup.
      scanUiReady = true;
      if (!cameraDialog.open) cameraDialog.showModal();
      if (video.isConnected) await video.play().catch(() => {});
      message("Kamera aktiv – QR-Code scannen.");
    } catch (error) {
      scanStartPending = false;
      if (generation !== scanGeneration) {
        stopCamera();
        return;
      }
      scanning = false;
      pendingDetectedQr = null;
      scanUiReady = false;
      stopCamera();
      reader.replaceChildren();
      reader.classList.remove("visible");
      nextSongButton.disabled = false;
      if (cameraDialog.open) cameraDialog.close();
      const startedFromPlayer = scanningFromPlayer;
      scanningFromPlayer = false;
      scanButton?.classList.remove("fading");
      showAppCard(startedFromPlayer ? playCard : scanCard);
      if (startedFromPlayer && resumePlaybackAfterScan) {
        resumePlaybackAfterScan = false;
        await setPlayback(true);
      }
      resumePlaybackAfterScan = false;
      console.error("QR scanner start failed", error);
      const detail = error?.message ? ` (${error.message})` : "";
      message(`Kamera oder QR-Scanner konnte nicht gestartet werden. Erlaube den Kamerazugriff und prüfe die Internetverbindung.${detail}`, true);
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
    if (!scanning && !scanStartPending && !pendingDetectedQr) return;
    scanGeneration += 1;
    scanning = false;
    scanStartPending = false;
    pendingDetectedQr = null;
    scanUiReady = false;
    hideLoading();
    stopCamera();
    reader.replaceChildren();
    reader.classList.remove("visible");
    nextSongButton.disabled = false;
    if (cameraDialog.open) cameraDialog.close();
    const returnToPlayer = scanningFromPlayer;
    const resumePlayback = returnToPlayer && resumePlaybackAfterScan;
    scanningFromPlayer = false;
    resumePlaybackAfterScan = false;
    scanButton?.classList.remove("fading");
    if (returnToPlayer) {
      showAppCard(playCard);
      if (resumePlayback) await setPlayback(true);
    } else {
      showAppCard(scanCard);
    }
    if (!returnToPlayer && document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch {}
    }
    message(resumePlayback ? "Scan abgebrochen. Wiedergabe läuft weiter." : "Scan abgebrochen.");
  };
  document.getElementById("cancelScan").addEventListener("click", closeScan);
  cameraDialog.addEventListener("cancel", event => {
    event.preventDefault();
    closeScan();
  });
});
