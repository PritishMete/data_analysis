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
  const host = ['excel','powerbi'].find(name => location.search === '?' + name + '=connect');
  const hostOf = record => record.host === 'excel' ? 'excel' : 'powerbi';
  const activate = record => {
    window.__powerBiPending = record.value;
    window.__excelConnection = hostOf(record) === 'excel';
    window.__freshReportLogin = record.fresh === true;
  };
  // A retry must reload the same connection route, even when the Flutter
  // router has added a hash. Keep the completion value out of the address.
  window.__retryReportLogin = request => {
    try {
      const record = JSON.parse(sessionStorage.getItem(key));
      if (!live(record) || request !== window.__powerBiPending ||
          record.value !== request || record.fresh || record.retry) return false;
      history.replaceState(null,'','/?' + hostOf(record) + '=connect');
      sessionStorage.setItem(key, JSON.stringify({...record, retry:true}));
      location.reload();
      return true;
    } catch (_) { return false; }
  };
  window.__finishReportLogin = request => {
    if (request !== window.__powerBiPending) return;
    try { sessionStorage.removeItem(key); } catch (_) {}
    delete window.__powerBiPending;
  };
  try {
    if (host && location.hash.startsWith('#report=')) {
      const value = location.hash.slice(8);
      history.replaceState(null,'','/?' + host + '=connect');
      sessionStorage.removeItem(key);
      if (!valid.test(value)) return;
      const record = {value,host,time:Date.now()};
      activate(record);
      sessionStorage.setItem(key, JSON.stringify(record));
      if (value.startsWith('google.')) window.__powerBiStartGoogle = true;
      return;
    }
    const record = JSON.parse(sessionStorage.getItem(key));
    sessionStorage.removeItem(key);
    if (!live(record)) return;
    if (host && (!location.hash || location.hash === '#/')) {
      if (hostOf(record) !== host) return;
      // Only an explicit recovery or a same-tab reload may resume a
      // password login. Opening a bare connection URL cannot start one.
      const reload = window.performance?.getEntriesByType?.('navigation')?.[0]?.type === 'reload';
      if (!record.retry && !reload) return;
      if (record.retry && record.fresh) return;
      const restored = {value:record.value, host, time:record.time,
        fresh:record.fresh === true || record.retry === true};
      activate(restored);
      sessionStorage.setItem(key, JSON.stringify(restored));
    } else if (params.has('code') && !location.hash && !record.retry) {
      if (params.has('excel') || params.has('powerbi')) {
        const expected = hostOf(record);
        if (params.get(expected) !== 'connect' ||
            params.has(expected === 'excel' ? 'powerbi' : 'excel')) return;
      }
      activate(record);
    }
  } catch (_) { /* No transfer without an explicit browser approval. */ }
})();
