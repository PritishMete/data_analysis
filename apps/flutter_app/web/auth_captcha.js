/* Real Cloudflare Turnstile challenge, opened only after an auth action. */
(() => {
  "use strict";
  let scriptPromise;
  let pending = false;
  const retryable = code => /^(110600|110620|200500|300\d{3}|600\d{3})$/.test(code);
  const safeCode = code => /^\d{6}$/.test(String(code)) ? String(code) : "provider_unavailable";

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
      let attemptTimer;
      let retryTimer;
      let generation = 0;
      let retries = 0;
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

      function removeWidget() {
        const id = widgetId;
        widgetId = undefined;
        if (provider && id !== undefined) {
          try { provider.remove(id); } catch (_) { /* already removed */ }
        }
      }

      function finish(token, failure) {
        if (settled) return;
        settled = true;
        generation++;
        pending = false;
        window.clearTimeout(timer);
        window.clearTimeout(attemptTimer);
        window.clearTimeout(retryTimer);
        removeWidget();
        if (dialog.open) dialog.close();
        dialog.remove();
        try { if (previousFocus && previousFocus.focus) previousFocus.focus(); } catch (_) {}
        if (failure) {
          const code = typeof failure === "string" ? failure : "provider_unavailable";
          // Only an allowlisted diagnostic code, never tokens or provider payloads.
          window.console?.warn("[InsightFlow CAPTCHA]", code);
          const error = new Error("CAPTCHA verification unavailable");
          error.captchaCode = code;
          reject(error);
        } else resolve(token);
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
      // Bound the whole request, including script loading and interactive time.
      timer = window.setTimeout(() => finish("", "challenge_timeout"), 90000);

      function renderAttempt(turnstile) {
        if (settled) return;
        const attempt = ++generation;
        const active = () => !settled && generation === attempt;
        provider = turnstile;
        host.textContent = "";

        function retryOrFinish(code, allowRetry) {
          if (!active()) return;
          window.clearTimeout(attemptTimer);
          if (!allowRetry || retries >= 1) {
            finish("", code);
            return;
          }
          retries++;
          generation++; // Ignore every callback from the removed challenge.
          removeWidget();
          description.textContent = "The security check was interrupted. Retrying once…";
          host.textContent = "Reconnecting to the security check…";
          retryTimer = window.setTimeout(() => {
            try { renderAttempt(turnstile); }
            catch (_) { finish("", "provider_unavailable"); }
          }, 1000);
        }

        function startPassiveTimer() {
          window.clearTimeout(attemptTimer);
          attemptTimer = window.setTimeout(
            () => retryOrFinish("challenge_timeout", true), 25000
          );
        }
        startPassiveTimer();
        const id = turnstile.render(host, {
          sitekey: siteKey,
          action,
          theme: "dark",
          size: window.innerWidth < 390 ? "compact" : "normal",
          appearance: "always",
          retry: "never", // This bridge owns the single bounded retry.
          "refresh-expired": "never",
          "refresh-timeout": "never",
          "response-field": false,
          "before-interactive-callback": () => {
            if (!active()) return;
            window.clearTimeout(attemptTimer);
            description.textContent = "Complete the security check to continue.";
          },
          "after-interactive-callback": () => {
            if (active()) startPassiveTimer();
          },
          callback: token => {
            if (!active()) return;
            if (typeof token !== "string" || !token.trim() || token.length > 2048) {
              finish("", "invalid_token");
            } else {
              finish(token, false);
            }
          },
          "error-callback": errorCode => {
            const code = safeCode(errorCode);
            retryOrFinish(code, retryable(code));
          },
          "expired-callback": () => retryOrFinish("challenge_expired", true),
          "timeout-callback": () => retryOrFinish("challenge_timeout", true),
          "unsupported-callback": () => { if (active()) finish("", "unsupported_browser"); },
        });
        // The provider may call back synchronously. Do not keep an obsolete
        // widget or let a stale callback complete a newer challenge.
        if (active()) widgetId = id;
        else if (id !== undefined) {
          try { turnstile.remove(id); } catch (_) {}
        }
      }

      loadTurnstile().then(turnstile => {
        if (settled) return;
        description.textContent = "Complete the security check to continue.";
        renderAttempt(turnstile);
      }).catch(() => finish("", "provider_unavailable"));
    });
  }

  // A structured boundary gives Flutter a safe reason for a failed attempt.
  // Keep the existing request API for other callers and regression tests.
  function requestOutcome(siteKey, action) {
    return request(siteKey, action).then(
      token => JSON.stringify({token}),
      error => JSON.stringify({error: error.captchaCode || "provider_unavailable"})
    );
  }

  window.InsightFlowAuthCaptcha = Object.freeze({request, requestOutcome});
})();
