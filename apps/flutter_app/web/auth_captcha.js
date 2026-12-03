/* Real Cloudflare Turnstile challenge, opened only after an auth action. */
(() => {
  "use strict";
  let scriptPromise;
  let pending = false;

  function loadTurnstile() {
    if (window.turnstile && typeof window.turnstile.render === "function") {
      return Promise.resolve(window.turnstile);
    }
    if (scriptPromise) return scriptPromise;
    const attempt = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      let finished = false;
      const timer = window.setTimeout(() => finish(false), 15000);
      function finish(ok) {
        // Ignore stale load/error events from a timed-out provider script.
        if (finished) return;
        finished = true;
        window.clearTimeout(timer);
        script.onload = null;
        script.onerror = null;
        if (!ok) {
          script.remove();
          reject(new Error("CAPTCHA provider unavailable"));
          return;
        }
        resolve(window.turnstile);
      }
      script.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
      script.async = true;
      script.onerror = () => finish(false);
      script.onload = () => finish(
        !!window.turnstile && typeof window.turnstile.render === "function"
      );
      try {
        document.head.appendChild(script);
      } catch (_) {
        finish(false);
      }
    });
    scriptPromise = attempt;
    // Only the attempt that owns the cache may clear it. A later retry must
    // never be invalidated by a delayed callback from an older script.
    attempt.catch(() => {
      if (scriptPromise === attempt) scriptPromise = undefined;
    });
    return attempt;
  }

  function request(siteKey, action) {
    if (pending || typeof siteKey !== "string" || !siteKey.trim() ||
        typeof action !== "string" || !/^[a-z_]{1,32}$/.test(action)) {
      return Promise.reject(new Error("CAPTCHA request unavailable"));
    }
    pending = true;
    const previousFocus = document.activeElement;
    return new Promise((resolve, reject) => {
      const dialog = document.createElement("dialog");
      const heading = document.createElement("h2");
      const description = document.createElement("p");
      const host = document.createElement("div");
      const cancel = document.createElement("button");
      let provider;
      let widgetId;
      let timer;
      let settled = false;

      dialog.setAttribute("aria-labelledby", "insightflow-captcha-title");
      dialog.setAttribute("aria-describedby", "insightflow-captcha-description");
      Object.assign(dialog.style, {
        boxSizing: "border-box", width: "min(420px, calc(100vw - 32px))",
        maxHeight: "calc(100vh - 32px)", overflow: "auto", padding: "24px",
        border: "1px solid #2B3344", borderRadius: "16px",
        background: "#151922", color: "#F3F5FA", margin: "auto",
        fontFamily: "Inter, system-ui, sans-serif", colorScheme: "dark"
      });
      heading.id = "insightflow-captcha-title";
      heading.textContent = "Verify that you're human";
      Object.assign(heading.style, {fontSize: "20px", fontWeight: "600", margin: "0 0 12px"});
      description.id = "insightflow-captcha-description";
      description.textContent = "Complete the security check to continue.";
      Object.assign(description.style, {fontSize: "14px", lineHeight: "1.5", color: "#A6B0C3", margin: "0 0 20px"});
      Object.assign(host.style, {minHeight: "65px", display: "flex", justifyContent: "center", alignItems: "center"});
      host.setAttribute("aria-live", "polite");
      host.textContent = "Loading security check…";
      cancel.type = "button";
      cancel.textContent = "Cancel";
      Object.assign(cancel.style, {
        display: "block", width: "100%", marginTop: "20px", minHeight: "44px",
        border: "1px solid #2B3344", borderRadius: "12px", cursor: "pointer",
        background: "#1C2230", color: "#F3F5FA", fontSize: "14px"
      });

      function finish(token, failure) {
        if (settled) return;
        settled = true;
        pending = false;
        window.clearTimeout(timer);
        if (provider && widgetId !== undefined) {
          try { provider.remove(widgetId); } catch (_) { /* already removed */ }
        }
        if (dialog.open) dialog.close();
        dialog.remove();
        try { if (previousFocus && previousFocus.focus) previousFocus.focus(); } catch (_) {}
        if (failure) reject(new Error("CAPTCHA verification unavailable"));
        else resolve(token);
      }
      cancel.addEventListener("click", () => finish("", false));
      dialog.addEventListener("cancel", event => {
        event.preventDefault();
        finish("", false);
      });
      dialog.addEventListener("close", () => finish("", false));
      dialog.append(heading, description, host, cancel);
      document.body.appendChild(dialog);
      try { dialog.showModal(); } catch (_) { finish("", true); return; }
      timer = window.setTimeout(() => finish("", true), 180000);

      loadTurnstile().then(turnstile => {
        if (settled) return;
        provider = turnstile;
        host.textContent = "";
        widgetId = turnstile.render(host, {
          sitekey: siteKey,
          action,
          theme: "dark",
          size: window.innerWidth < 390 ? "compact" : "normal",
          appearance: "always",
          callback: token => {
            if (typeof token !== "string" || !token.trim() || token.length > 2048) {
              finish("", true);
            } else {
              finish(token, false);
            }
          },
          "error-callback": () => { finish("", true); },
          "expired-callback": () => finish("", true),
          "timeout-callback": () => finish("", true),
          "unsupported-callback": () => finish("", true),
        });
        // A provider callback may finish synchronously in tests or an
        // already-solved challenge. Remove the returned widget in that case.
        if (settled && widgetId !== undefined) {
          try { turnstile.remove(widgetId); } catch (_) {}
        }
      }).catch(() => finish("", true));
    });
  }

  window.InsightFlowAuthCaptcha = Object.freeze({request});
})();
