import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import React, { act } from 'react';
import { installNodeDomShim } from './helpers/nodeDomShim.mjs';

const dom = installNodeDomShim();
const { createRoot } = await import('react-dom/client');
const require = createRequire(import.meta.url);
const repo = fileURLToPath(new URL('../', import.meta.url));
const scratch = mkdtempSync(path.join(tmpdir(), 'kristou-office-desk-save-'));
after(() => rmSync(scratch, { recursive: true, force: true }));
const outfile = path.join(scratch, 'office-desk.cjs');

// Keep the real homepage controls, save handler and Public Inquiry adapter.
// Substitute only its context provider and network boundary.
await build({
  entryPoints: [path.join(repo, 'src/components/homepages/AdministrativePersonnelHomePage.tsx')],
  outfile, bundle: true, platform: 'node', format: 'cjs', jsx: 'automatic',
  plugins: [{
    name: 'office-desk-boundaries',
    setup(builder) {
      builder.onResolve({ filter: /context\/AppContext$/ }, () => ({ path: 'context', namespace: 'office-test' }));
      builder.onResolve({ filter: /lib\/schoolOperations$/ }, () => ({ path: 'operations', namespace: 'office-test' }));
      builder.onResolve({ filter: /\/supabase\.ts$/ }, () => ({ path: 'supabase', namespace: 'office-test' }));
      builder.onLoad({ filter: /.*/, namespace: 'office-test' }, ({ path: name }) => ({
        loader: 'js', resolveDir: repo,
        contents: name === 'context'
          ? 'export const useApp = () => globalThis.__OFFICE_CONTEXT;'
          : name === 'operations'
            ? `export { respondPublicInquiry } from ${JSON.stringify(path.join(repo, 'src/lib/domains/publicInquiry.ts'))};`
            : `export const supabase = { rpc: (...args) => globalThis.__OFFICE_RPC(...args) };
               export const classifySupabaseError = () => ({ status: 'ERROR', errorCode: 'operation_failed' });`,
      }));
      builder.onResolve({ filter: /^[^./]/ }, (args) => ({ path: require.resolve(args.path), external: true }));
    },
  }],
});
const { AdministrativePersonnelHomePage } = require(outfile);

async function saveInquiry(t, { status, response, edits = {}, refreshedResponse }) {
  const inquiry = {
    id: 'inquiry-1', senderName: 'Synthetic family', phone: null, email: null,
    subject: 'School information', message: 'Please confirm the requested information.',
    status, staffResponse: response, respondedAt: null, createdAt: '2026-11-28T08:00:00Z',
  };
  let refreshes = 0;
  const calls = [];
  globalThis.__OFFICE_CONTEXT = {
    language: 'en', currentUser: { id: 'office-1', role: 'ADMINISTRATIVE_PERSONNEL', accountStatus: 'APPROVED' },
    operationalCounts: {}, operationalCountsLoaded: true, schoolContextError: null,
    publicInquiries: [inquiry], inquiriesStatus: 'READY', messages: [], messagesStatus: 'READY',
    refreshSchoolData: async () => { refreshes += 1; },
  };
  globalThis.__OFFICE_RPC = async (name, args) => {
    calls.push({ name, args });
    return { data: { id: inquiry.id, status: args.p_status, respondedAt: '2026-11-28T09:00:00Z' }, error: null };
  };
  const container = dom.document.createElement('div');
  dom.document.body.appendChild(container);
  const root = createRoot(container);
  t.after(async () => {
    await act(async () => root.unmount());
    dom.document.body.removeChild(container);
    delete globalThis.__OFFICE_CONTEXT;
    delete globalThis.__OFFICE_RPC;
  });
  const render = () => root.render(React.createElement(AdministrativePersonnelHomePage, { setActiveTab: () => {} }));
  await act(async () => render());
  await act(async () => container.querySelector('[data-testid="shortcut-card-admin-personnel-office-desk"]').click());
  if (refreshedResponse !== undefined) {
    globalThis.__OFFICE_CONTEXT = { ...globalThis.__OFFICE_CONTEXT, publicInquiries: [{ ...inquiry, staffResponse: refreshedResponse }] };
    await act(async () => render());
  }
  const statusInput = container.querySelector('select');
  const replyInput = container.querySelector('input');
  assert.equal(replyInput.value, refreshedResponse ?? response ?? '');
  if (edits.status !== undefined) await act(async () => dom.setInputValue(statusInput, edits.status));
  if (edits.response !== undefined) await act(async () => dom.setInputValue(replyInput, edits.response));
  await act(async () => [...container.querySelectorAll('button')].find(button => button.textContent === 'Save').click());
  assert.equal(refreshes, 1, 'successful save refreshes the canonical inquiry records');
  assert.equal(calls.length, 1);
  return calls[0];
}

for (const status of ['NEW', 'IN_PROGRESS']) {
  test(`untouched ${status} inquiry preserves its status and saved response on Save`, async (t) => {
    assert.deepEqual(await saveInquiry(t, { status, response: 'Réponse enregistrée\nيرجى التأكيد' }), {
      name: 'respond_public_inquiry',
      args: { p_inquiry_id: 'inquiry-1', p_status: status, p_staff_response: 'Réponse enregistrée\nيرجى التأكيد' },
    });
  });
}

for (const scenario of [
  { name: 'status-only edit preserves the saved response', edits: { status: 'RESOLVED' }, wantStatus: 'RESOLVED', wantResponse: 'Saved response' },
  { name: 'response-only edit preserves the displayed status', edits: { response: 'Updated response\nSecond line' }, wantStatus: 'IN_PROGRESS', wantResponse: 'Updated response\nSecond line' },
  { name: 'editing both fields saves both explicit values', edits: { status: 'RESOLVED', response: 'Confirmed by the office' }, wantStatus: 'RESOLVED', wantResponse: 'Confirmed by the office' },
  { name: 'explicitly clearing a response is not replaced by its saved value', edits: { response: '' }, wantStatus: 'IN_PROGRESS', wantResponse: '' },
]) {
  test(scenario.name, async (t) => {
    assert.deepEqual(await saveInquiry(t, { status: 'IN_PROGRESS', response: 'Saved response', edits: scenario.edits }), {
      name: 'respond_public_inquiry',
      args: { p_inquiry_id: 'inquiry-1', p_status: scenario.wantStatus, p_staff_response: scenario.wantResponse },
    });
  });
}

test('untouched form uses the currently loaded response after a record refresh', async (t) => {
  assert.deepEqual(await saveInquiry(t, { status: 'NEW', response: 'Old response', refreshedResponse: 'Latest saved response' }), {
    name: 'respond_public_inquiry',
    args: { p_inquiry_id: 'inquiry-1', p_status: 'NEW', p_staff_response: 'Latest saved response' },
  });
});
