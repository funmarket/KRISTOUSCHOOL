import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { build } from 'esbuild';
import { mapStaffClassDay } from '../src/lib/domains/pickupReadModelTransport.ts';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CLASS_ID = '10000000-0000-4000-9500-000000000020';

test('staff class-day read model carries server-authorized homeroom schedule capability', () => {
  const summary = mapStaffClassDay({ read_model: {
    rowKind: 'CLASS_SUMMARY', classId: CLASS_ID, className: 'CE1', schoolDate: '2026-11-29',
    scheduleState: 'AVAILABLE', opensAt: '14:00:00', closesAt: '16:00:00', timezone: 'Africa/Tunis',
    boardState: 'ATTENDANCE_NOT_SUBMITTED', attendanceSubmitted: false, activeCycleCount: 0, releasedCount: 0,
    canManageWeeklySchedule: true,
  } });
  assert.equal(summary?.canManageWeeklySchedule, true);
});

test('Pickup board shows base and adjusted effective windows with no cycles in EN, FR, and AR', async () => {
  const require = createRequire(import.meta.url);
  const outfile = '/tmp/kristouschool-r4-pickup-summary.cjs';
  await build({
    entryPoints: [path.join(ROOT, 'src/components/views/pickup/PickupClassDaySummaries.tsx')],
    outfile, bundle: true, platform: 'node', format: 'cjs', jsx: 'automatic',
    plugins: [{ name: 'external-packages', setup(builder) {
      builder.onResolve({ filter: /^[^./]/ }, (args) => ({ path: require.resolve(args.path), external: true }));
    } }],
  });
  const { PickupClassDaySummaries } = require(outfile);
  const expectedWindowCopy = {
    en: 'Base 14:00 – 16:00 · adjusted today 14:00 – 17:00 · Africa/Tunis',
    fr: 'Base 14:00 – 16:00 · ajusté aujourd’hui 14:00 – 17:00 · Africa/Tunis',
    ar: 'الأساسي 14:00 – 16:00 · المعدل اليوم 14:00 – 17:00 · Africa/Tunis',
  };
  for (const language of ['en', 'fr', 'ar']) {
    const html = renderToStaticMarkup(React.createElement(PickupClassDaySummaries, {
      language,
      items: [{
        classId: CLASS_ID, className: 'CE1', schoolDate: '2026-11-29', scheduleState: 'AVAILABLE',
        baseOpensAt: '14:00:00', baseClosesAt: '16:00:00', opensAt: '14:00:00', closesAt: '17:00:00',
        hasTimingOverride: true, canManageWeeklySchedule: true, timezone: 'Africa/Tunis',
        boardState: 'ATTENDANCE_NOT_SUBMITTED', attendanceSubmitted: false, activeCycleCount: 0, releasedCount: 0,
      }],
    }));
    assert.match(html, /14:00/);
    assert.match(html, /16:00/);
    assert.match(html, /17:00/);
    assert.ok(html.includes(expectedWindowCopy[language]), `${language} should show the base and overridden window`);
  }
});

test('weekly policy controls are scoped to homeroom classes and localized in EN, FR, and AR', async () => {
  const require = createRequire(import.meta.url);
  const outfile = '/tmp/kristouschool-r4-dismissal-policy-card.cjs';
  await build({
    entryPoints: [path.join(ROOT, 'src/components/views/pickup/PickupDismissalPolicyCard.tsx')],
    outfile, bundle: true, platform: 'node', format: 'cjs', jsx: 'automatic',
    plugins: [{ name: 'external-packages', setup(builder) {
      builder.onResolve({ filter: /^[^./]/ }, (args) => ({ path: require.resolve(args.path), external: true }));
    } }],
  });
  const { PickupDismissalPolicyCard } = require(outfile);
  const classOptions = [{ id: CLASS_ID, name: 'CE1' }];
  const expected = {
    en: { title: 'Dismissal schedules', schoolwide: 'Schoolwide' },
    fr: { title: 'Horaires de sortie', schoolwide: 'École entière' },
    ar: { title: 'جداول الخروج', schoolwide: 'على مستوى المدرسة' },
  };
  for (const language of ['en', 'fr', 'ar']) {
    const teacher = renderToStaticMarkup(React.createElement(PickupDismissalPolicyCard, {
      language, canManageSchoolwide: false, classOptions,
    }));
    assert.ok(teacher.includes(expected[language].title), `${language} heading should be localized`);
    assert.ok(teacher.includes('CE1'), `${language} should offer the authorized class`);
    assert.ok(!teacher.includes(expected[language].schoolwide), `${language} teacher must not be offered schoolwide scope`);
    const admin = renderToStaticMarkup(React.createElement(PickupDismissalPolicyCard, {
      language, canManageSchoolwide: true, classOptions,
    }));
    assert.ok(admin.includes(expected[language].schoolwide), `${language} APP_ADMIN should see schoolwide scope`);
  }
});
