// Developer-only, metadata-only observability helpers. Never retain workbook data.
(function () {
  const audit = [];
  function confidence(result) { return (result && result.confidence) || 'Needs review'; }
  function cacheEvent(status, reason, source) {
    return { status, reason: reason || null, source: String(source || '').slice(0, 128) };
  }
  function chunkProgress(processed, total, startedAt, chunkSize = 512) {
    const safeTotal = Math.max(0, Number(total) || 0), done = Math.min(safeTotal, Math.max(0, Number(processed) || 0));
    return { progress: safeTotal ? Math.round(done / safeTotal * 100) : 100,
      rowsProcessed: done, totalRows: safeTotal,
      chunk: safeTotal ? Math.ceil(done / chunkSize) : 0,
      totalChunks: safeTotal ? Math.ceil(safeTotal / chunkSize) : 0,
      elapsedMs: Math.max(0, Date.now() - (Number(startedAt) || Date.now())) };
  }
  function recordAudit(meta) {
    const entry = { endpoint: String(meta && meta.endpoint || 'local'),
      requestType: String(meta && (meta.requestType || meta.method) || 'local'),
      timestamp: new Date().toISOString(), hostPlatform: 'Excel-Mac',
      rawValuesDetected: !!(meta && meta.rawValuesDetected), columnNamesDetected: !!(meta && meta.columnNamesDetected),
      workbookNamesDetected: !!(meta && meta.workbookNamesDetected), worksheetNamesDetected: !!(meta && meta.worksheetNamesDetected),
      queryTextDetected: !!(meta && meta.queryTextDetected), markersDetected: !!(meta && meta.markersDetected),
      credentialsDetected: !!(meta && meta.credentialsDetected), tokensDetected: !!(meta && meta.tokensDetected) };
    audit.push(entry); return Object.freeze(entry);
  }
  function auditSnapshot() { return audit.map(x => ({ ...x })); }
  window.InsightFlowMacObservability = { confidence, cacheEvent, chunkProgress, recordAudit, auditSnapshot };
})();
