// This tab receives only permission to complete a handoff. The capability
// needed to claim a session never leaves the report and its HTTPS API call.
(() => {
  if (window.top !== window || location.origin !== 'https://insightflow-3e8.pages.dev' ||
      location.pathname !== '/') return;
  const key = 'insightflow.powerbi.pending.v1';
  const valid = /^(google|password)\.[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-8[a-f0-9]{3}-[a-f0-9]{12}\.[A-Za-z0-9_-]{43}$/;
  const params = new URLSearchParams(location.search);
  const live = record => record && typeof record.value === 'string' &&
    valid.test(record.value) && Number.isFinite(record.time) &&
    Date.now() >= record.time && Date.now()-record.time < 180000;
  // The server may reject a session still displayed by the website. Give
  // this tab one isolated sign-in without signing out other tabs or extending
  // the pending connection. Never put its capability back into the URL.
  window.__retryReportLogin = request => {
    try {
      const record = JSON.parse(sessionStorage.getItem(key));
      if (!live(record) || request !== window.__powerBiPending ||
          record.value !== request || record.fresh || record.retry) return false;
      sessionStorage.setItem(key, JSON.stringify({...record, retry:true}));
      location.reload();
      return true;
    } catch (_) { return false; }
  };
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
    } else if (location.search === '?powerbi=connect' && !location.hash) {
      const record = JSON.parse(sessionStorage.getItem(key));
      sessionStorage.removeItem(key);
      if (!live(record) || record.retry !== true || record.fresh) return;
      window.__powerBiPending = record.value;
      window.__freshReportLogin = true;
      sessionStorage.setItem(key, JSON.stringify({value:record.value,time:record.time,fresh:true}));
    } else if (params.has('code') && !params.has('powerbi') && !location.hash) {
      const saved = sessionStorage.getItem(key);
      if (!saved) return;
      sessionStorage.removeItem(key);
      const record = JSON.parse(saved);
      if (live(record) && !record.retry) {
        window.__powerBiPending = record.value;
        window.__freshReportLogin = record.fresh === true;
      }
    } else {
      sessionStorage.removeItem(key);
    }
  } catch (_) { /* No transfer without an explicit browser approval. */ }
})();
