// Deterministic, metadata-only verification for local Excel answers.
(function () {
  function verify(sourceRows, result, query) {
    const rows = Array.isArray(sourceRows) ? sourceRows : [];
    const headers = Array.isArray(rows[0]) ? rows[0].map(String) : [];
    const diagnostics = result && result.diagnostics || {};
    const requested = (diagnostics.schema_columns || []).map(String);
    const columnsExist = requested.length === 0 || requested.every(c => headers.includes(c));
    const clarification = result && result.operation && result.operation.action === 'clarification';
    const success = result && result.success === true;
    const checks = {
      requested_columns: columnsExist,
      filter_logic: !success || diagnostics.filter_validation !== false,
      row_counts: !success || diagnostics.row_count_validated !== false,
      aggregates: !success || diagnostics.aggregate_validated !== false,
      duplicates: !success || diagnostics.duplicate_count_validated !== false,
      source_consistency: !success || diagnostics.source_consistent !== false
    };
    const passed = Object.values(checks).every(Boolean);
    const confidence = clarification ? 'Needs review' : !passed ? 'Needs review' :
      (success && diagnostics.statistic_verified === true ? 'High' : success ? 'Medium' : 'Low');
    return { verified: passed && !clarification, confidence, checks,
      clarification_required: clarification, query: query == null ? '' : String(query) };
  }
  window.InsightFlowAnswerVerification = { verify };
})();
