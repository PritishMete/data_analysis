/* Preload the provider on sign-in; render a fresh challenge only on an auth action. */
(() => {
  "use strict";
  const scripts = new Map();
  let pending = false;
  const retryable = code => /^(110600|110620|200500|300\d{3}|600\d{3})$/.test(code);
  const safeCode = code => /^(110100|110110|110200|110600|110620|200100|200500|300\d{3}|400020|400070|600\d{3})$/.test(String(code)) ? String(code) : "provider_unavailable";

  function loadProvider(name = "turnstile") {
    if (window[name] && typeof window[name].render === "function") {
      return Promise.resolve(window[name]);
    }
    if (scripts.has(name)) return scripts.get(name);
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
        resolve(window[name]);
      }
      if (name === "hcaptcha") window.insightFlowHCaptchaReady = () => finish(true);
      script.src = name === "hcaptcha"
        ? "https://js.hcaptcha.com/1/api.js?render=explicit&recaptchacompat=off&onload=insightFlowHCaptchaReady"
        : "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
      script.async = true;
      script.onerror = () => finish(false);
      script.onload = name === "hcaptcha" ? null : () => finish(
        !!window[name] && typeof window[name].render === "function"
      );
      try {
        document.head.appendChild(script);
      } catch (_) {
        finish(false);
      }
    });
    scripts.set(name, attempt);
    // Only the attempt that owns the cache may clear it. A later retry must
    // never be invalidated by a delayed callback from an older script.
    attempt.catch(() => {
      if (scripts.get(name) === attempt) scripts.delete(name);
    });
    return attempt;
  }

  function request(siteKey, action, onDiagnostic, providerName = "turnstile", fallbackEnabled = false) {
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
      let progressTimer;
      let lastProviderCode;
      const reported = new Set();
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

      function report(code) {
        if (settled || reported.size >= 4 || reported.has(code)) return;
        reported.add(code);
        try { if (typeof onDiagnostic === "function") onDiagnostic(code); } catch (_) {}
      }

      function finish(token, failure) {
        if (settled) return;
        settled = true;
        pending = false;
        window.clearTimeout(timer);
        window.clearTimeout(progressTimer);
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
          error.lastProviderCode = lastProviderCode;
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
      try { dialog.showModal(); } catch (_) { finish("", "dialog_unavailable"); return; }
      // Give the real provider time to complete its own retries. A single
      // overall safety bound closes abandoned requests without a bypass.
      timer = window.setTimeout(() => finish("", "challenge_timeout"), 180000);
      progressTimer = window.setTimeout(() => {
        if (settled) return;
        description.textContent = "Verification is taking longer than usual. You can cancel and try again if needed.";
        report("challenge_slow");
      }, 30000);

      loadProvider(providerName).then(turnstile => {
        if (settled) return;
        provider = turnstile;
        host.textContent = "";
        description.textContent = providerName === "hcaptcha"
          ? "Complete this alternative challenge to continue." : "Complete the security check to continue.";
        const options = {
          sitekey: siteKey,
          action,
          theme: "dark",
          size: window.innerWidth < 390 ? "compact" : "normal",
          appearance: "always",
          execution: "render",
          retry: fallbackEnabled ? "never" : "auto",
          "retry-interval": 8000,
          "refresh-expired": "auto",
          "refresh-timeout": "auto",
          "response-field": false,
          "before-interactive-callback": () => {
            if (!settled) description.textContent = "Complete the security check to continue.";
          },
          "after-interactive-callback": () => {
            if (!settled) description.textContent = "Verifying your security check…";
          },
          callback: token => {
            if (settled) return;
            if (typeof token !== "string" || !token.trim() || token.length > 2048) {
              finish("", "invalid_token");
            } else {
              finish(token, false);
            }
          },
          "error-callback": errorCode => {
            if (settled) return true;
            const code = safeCode(errorCode);
            lastProviderCode = code;
            report(code);
            if (fallbackEnabled || !retryable(code)) {
              finish("", code);
            } else {
              // Do not remove, recreate or reset a live provider challenge.
              description.textContent = "The security check is retrying automatically…";
            }
            return true;
          },
          "expired-callback": () => {
            if (settled) return;
            report("challenge_expired");
            description.textContent = "Refreshing the security check…";
          },
          "timeout-callback": () => {
            if (settled) return;
            report("interactive_timeout");
            description.textContent = "Refreshing the security check…";
          },
          "unsupported-callback": () => finish("", "unsupported_browser"),
        };
        const id = turnstile.render(host, providerName === "hcaptcha" ? {
          sitekey: siteKey, theme: "dark", size: options.size,
          callback: options.callback,
          "error-callback": () => finish("", "provider_unavailable"),
          "expired-callback": () => finish("", "challenge_expired"),
        } : options);
        // Handle synchronous callbacks as well as stale callbacks after close.
        if (!settled) widgetId = id;
        else if (id !== undefined) {
          try { turnstile.remove(id); } catch (_) {}
        }
      }, () => finish("", "script_load_failed"))
        .catch(() => finish("", "render_failed"));
    });
  }

  // A structured boundary gives Flutter a safe reason for a failed attempt.
  // Keep the existing request API for other callers and regression tests.
  function requestOutcome(siteKey, action, onDiagnostic, fallbackKey) {
    const enabled = action === "google_sign_in" && typeof fallbackKey === "string" && !!fallbackKey.trim();
    return request(siteKey, action, onDiagnostic, "turnstile", enabled).catch(async error => {
      if (!enabled || !(retryable(error.captchaCode) ||
          ["challenge_timeout", "script_load_failed", "render_failed", "unsupported_browser"].includes(error.captchaCode))) throw error;
      const token = await request(fallbackKey, action, onDiagnostic, "hcaptcha");
      return token ? "hcaptcha:" + token : "";
    }).then(
      token => JSON.stringify({token}),
      error => JSON.stringify({
        error: error.captchaCode || "provider_unavailable",
        ...(error.lastProviderCode ? {lastProviderCode: error.lastProviderCode} : {})
      })
    );
  }

  // Fetch only the public provider script, not a widget or token, before use.
  // A failed preload clears the shared promise so the actual request can retry.
  function preload() {
    return loadProvider().then(() => true, () => false);
  }

  window.InsightFlowAuthCaptcha = Object.freeze({request, requestOutcome, preload});
})();
