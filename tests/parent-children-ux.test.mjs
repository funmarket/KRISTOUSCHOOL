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
const scratch = mkdtempSync(path.join(tmpdir(), 'kristou-parent-children-'));
after(() => rmSync(scratch, { recursive: true, force: true }));
const outfile = path.join(scratch, 'parent-home.cjs');

await build({
  entryPoints: [path.join(repo, 'src/components/homepages/ParentHomePage.tsx')],
  outfile,
  bundle: true,
  platform: 'node',
  format: 'cjs',
  jsx: 'automatic',
  plugins: [
    {
      name: 'parent-home-boundaries',
      setup(builder) {
        builder.onResolve({ filter: /context\/AppContext$/ }, () => ({
          path: 'context',
          namespace: 'parent-test',
        }));
        builder.onLoad({ filter: /.*/, namespace: 'parent-test' }, () => ({
          loader: 'js',
          resolveDir: repo,
          contents: 'export const useApp = () => globalThis.__PARENT_CONTEXT;',
        }));
        builder.onResolve({ filter: /^[^./]/ }, (args) => ({
          path: require.resolve(args.path),
          external: true,
        }));
      },
    },
  ],
});

const { ParentHomePage } = require(outfile);

test('ParentHomePage renders Unassigned badge without empty parentheses, opens My Children overview, and clears sibling class when selecting unassigned child', async (t) => {
  let selectedChildId = 'child-amir';
  let selectedClassId = 'class-gesmain';

  const childrenList = [
    {
      id: 'child-amir',
      fullName: 'Amir Belakhdhar',
      classId: 'class-gesmain',
      className: 'GESMAIN',
      level: '1ère année (CP)',
      pickupAuthorizedNames: ['Bashir'],
    },
    {
      id: 'child-momo',
      fullName: 'MOMO MYARTVISION',
      classId: '',
      className: '',
      level: 'CE1',
      pickupAuthorizedNames: ['Bashir'],
    },
  ];

  const container = dom.document.createElement('div');
  dom.document.body.appendChild(container);
  const root = createRoot(container);

  t.after(async () => {
    await act(async () => root.unmount());
    dom.document.body.removeChild(container);
    delete globalThis.__PARENT_CONTEXT;
  });

  const render = () => {
    globalThis.__PARENT_CONTEXT = {
      language: 'en',
      currentUser: {
        id: 'parent-bashir',
        role: 'PARENT',
        accountStatus: 'APPROVED',
        linkedChildrenIds: ['child-amir', 'child-momo'],
      },
      childrenList,
      selectedChildId,
      setSelectedChildId: (next) => {
        selectedChildId = next;
      },
      selectedClassId,
      setSelectedClassId: (next) => {
        selectedClassId = next;
      },
      messages: [],
      messagesStatus: 'READY',
    };
    return root.render(React.createElement(ParentHomePage, { setActiveTab: () => {} }));
  };

  await act(async () => render());

  // 1. No empty parentheses "()" for unassigned MOMO
  assert.ok(!container.textContent.includes('()'), 'must not render empty parentheses for unassigned child');
  assert.ok(container.textContent.includes('MOMO MYARTVISION • Unassigned'));

  // 2. Selecting unassigned MOMO clears Amir's classId instead of leaving GESMAIN active
  const momoPill = [...container.querySelectorAll('button')].find((b) =>
    b.textContent.includes('MOMO MYARTVISION'),
  );
  await act(async () => {
    momoPill.click();
  });
  await act(async () => render());
  assert.equal(selectedChildId, 'child-momo');
  assert.equal(selectedClassId, '');

  // 3. Clicking My Children opens dedicated overview showing both children
  const myChildrenCard = container.querySelector('[data-testid="shortcut-card-parent-my-children"]');
  await act(async () => {
    myChildrenCard.click();
  });
  const overview = container.querySelector('[data-testid="parent-my-children-overview"]');
  assert.ok(overview, 'My Children overview panel opens');
  assert.ok(overview.textContent.includes('Amir Belakhdhar'));
  assert.ok(overview.textContent.includes('MOMO MYARTVISION'));
});
