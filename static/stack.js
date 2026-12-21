document.addEventListener("DOMContentLoaded", () => {
  const form = document.getElementById("stackForm");
  const shareButton = form.querySelector('button[value="share"]');

  if (!navigator.canShare || !navigator.share) {
    shareButton.hidden = true;
  } else {
    form.addEventListener("submit", async event => {
      if (event.submitter?.value !== "share") return;
      event.preventDefault();
      const originalLabel = shareButton.textContent;
      shareButton.disabled = true;
      shareButton.textContent = "PDF wird erstellt…";
      try {
        const formData = new FormData(form);
        formData.set("action", "share");
        const response = await fetch(form.getAttribute("action") || location.pathname, {
          method: "POST",
          body: formData,
          headers: {"X-Requested-With": "fetch"}
        });
        if (!response.ok || !response.headers.get("content-type")?.includes("application/pdf")) {
          throw new Error("PDF konnte nicht erstellt werden.");
        }
        const file = new File([await response.blob()], "josiejam-karten.pdf", {type: "application/pdf"});
        if (!navigator.canShare({files: [file]})) throw new Error("Datei teilen wird nicht unterstützt.");
        await navigator.share({files: [file], title: "JosieJam-Karten"});
      } catch (error) {
        if (error.name !== "AbortError") {
          alert(error.message || "Teilen fehlgeschlagen.");
        }
      } finally {
        shareButton.disabled = false;
        shareButton.textContent = originalLabel;
      }
    });
  }
});
