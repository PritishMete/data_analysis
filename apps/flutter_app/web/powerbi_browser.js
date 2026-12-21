// This tab receives only permission to complete a handoff. The capability
// needed to claim a session never leaves the report and its HTTPS API call.
(() => {
  if (window.top !== window || location.origin !== 'https://insightflow-3e8.pages.dev' ||
      location.pathname !== '/') return;
  const key = 'insightflow.powerbi.pending.v1';
  const valid = /^(google|password)\.[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-8[a-f0-9]{3}-[a-f0-9]{12}\.[A-Za-z0-9_-]{43}$/;
  const params = new URLSearchParams(location.search);
  try {
    if (location.search === '?powerbi=connect' && location.hash.startsWith('#report=')) {
      const value = location.hash.slice(8);
      history.replaceState(null,'','/?powerbi=connect');
      sessionStorage.removeItem(key);
      if (!valid.test(value)) return;
      window.__powerBiPending = value;
      // A generic browser launch can also lead to Google on the website.
      sessionStorage.setItem(key, JSON.stringify({value,time:Date.now()}));
      if (value.startsWith('google.')) {
        window.__powerBiStartGoogle = true;
      }
    } else if (params.has('code') && !params.has('powerbi') && !location.hash) {
      const saved = sessionStorage.getItem(key);
      if (!saved) return;
      sessionStorage.removeItem(key);
      const {value,time} = JSON.parse(saved);
      const age = Date.now()-time;
      if (age>=0 && age<180000 && typeof value === 'string' && valid.test(value)) {
        window.__powerBiPending = value;
      }
    } else {
      sessionStorage.removeItem(key);
    }
  } catch (_) { /* No transfer without an explicit browser approval. */ }
})();
