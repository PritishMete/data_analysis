import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ADMIN_VIEWS, adminNavigationSubject, readAdminNavigation,
  writeAdminNavigation, clearAdminNavigation,
} from '../src/navigation.js';

function tabStorage() {
  const values = new Map();
  return {
    getItem: key => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value),
    removeItem: key => values.delete(key),
    values,
  };
}

test('all admin panels are restored after reloading the same tab', () => {
  const storage = tabStorage();
  for (const view of ADMIN_VIEWS) {
    writeAdminNavigation(storage, 'admin_1', {
      view, page: 3, principal: 'principal_1',
      companyPrincipal: 'principal_2', failedOnly: true,
    });
    const restored = readAdminNavigation(storage, 'admin_1');
    assert.equal(restored.view, view);
    assert.equal(restored.page, 3);
    assert.equal(restored.principal, view === 'timeline' ? 'principal_1' : '');
    assert.equal(restored.companyPrincipal, view === 'company-timeline' ? 'principal_2' : '');
    assert.equal(restored.failedOnly, view === 'backend-requests');
  }
});

test('another account and explicit logout cannot restore old navigation', () => {
  const storage = tabStorage();
  writeAdminNavigation(storage, 'admin_1', { view: 'company-timeline', companyPrincipal: 'principal_2' });
  assert.equal(readAdminNavigation(storage, 'admin_2').view, 'company-overview');
  assert.equal(readAdminNavigation(storage, '').companyPrincipal, '');
  clearAdminNavigation(storage);
  assert.equal(readAdminNavigation(storage, 'admin_1').view, 'company-overview');
});

test('corrupted, unknown and sensitive fields are discarded', () => {
  const storage = tabStorage();
  writeAdminNavigation(storage, 'admin_1', {
    view: 'https://example.invalid', page: -1, principal: '../private',
    access_token: 'secret', q: 'private search',
  });
  assert.deepEqual(readAdminNavigation(storage, 'admin_1'), {
    view: 'company-overview', page: 1, principal: '', companyPrincipal: '', failedOnly: false,
  });
  assert.ok(!JSON.stringify([...storage.values]).includes('secret'));
  assert.ok(!JSON.stringify([...storage.values]).includes('private search'));
  storage.setItem('insightflow.admin.navigation.v1', '{broken');
  assert.equal(readAdminNavigation(storage, 'admin_1').view, 'company-overview');
  assert.equal(readAdminNavigation(null, 'admin_1').view, 'company-overview');
});

test('JWT subject is a namespace only and refresh tokens are never stored here', () => {
  const payload = Buffer.from(JSON.stringify({ sub: 'admin_1' })).toString('base64url');
  assert.equal(adminNavigationSubject('header.' + payload + '.signature'), 'admin_1');
  assert.equal(adminNavigationSubject('not-a-token'), '');
});
