// A tab-local navigation hint. It is not proof of identity or authorization.
export const ADMIN_VIEWS = Object.freeze([
  'company-overview', 'companies', 'company-users', 'backend-requests',
  'company-events', 'company-audit', 'overview', 'users', 'timeline',
  'support', 'export', 'audit', 'company-timeline',
]);
const KEY = 'insightflow.admin.navigation.v1';
const safeId = value => typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value) ? value : '';

export function adminNavigationSubject(token) {
  // Only a storage namespace; the API still independently verifies every JWT.
  try {
    const segment = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    return safeId(JSON.parse(atob(segment)).sub);
  } catch { return ''; }
}

export function normalizeAdminNavigation(value) {
  const view = ADMIN_VIEWS.includes(value?.view) ? value.view : 'company-overview';
  const page = Number.isSafeInteger(value?.page) && value.page >= 1 && value.page <= 10000 ? value.page : 1;
  return {
    view,
    page,
    principal: view === 'timeline' ? safeId(value?.principal) : '',
    companyPrincipal: view === 'company-timeline' ? safeId(value?.companyPrincipal) : '',
    failedOnly: view === 'backend-requests' && value?.failedOnly === true,
  };
}

export function readAdminNavigation(storage, subject) {
  try {
    const saved = JSON.parse(storage?.getItem(KEY) || 'null');
    if (subject && saved?.subject === subject) return normalizeAdminNavigation(saved);
  } catch { /* Ignore unavailable or malformed storage. */ }
  return normalizeAdminNavigation(null);
}

export function writeAdminNavigation(storage, subject, value) {
  if (!subject) return;
  try {
    // Never include search text, responses, tokens or credentials.
    storage?.setItem(KEY, JSON.stringify({ subject, ...normalizeAdminNavigation(value) }));
  } catch { /* Storage is optional. */ }
}

export function clearAdminNavigation(storage) {
  try { storage?.removeItem(KEY); } catch { /* Storage is optional. */ }
}
