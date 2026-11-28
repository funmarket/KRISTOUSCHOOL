import assert from 'node:assert/strict';
import fs from 'node:fs';
import { mkdtemp, rm } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { build } from 'esbuild';
import React, { act } from 'react';
import { createRoot } from 'react-dom/client';
import { renderToStaticMarkup } from 'react-dom/server';
import { installNodeDomShim } from './helpers/nodeDomShim.mjs';
import { translations } from '../src/i18n/translations.ts';
import {
  adjustClassSessionTiming,
  fetchClassSessionTiming,
  formatClassTimingWindowDisplay,
} from '../src/lib/domains/attendance.ts';

globalThis.__KRISTOU_SUPABASE_URL__ = '';
globalThis.__KRISTOU_SUPABASE_PUBLISHABLE_KEY__ = '';

const dom = installNodeDomShim();
const require = createRequire(import.meta.url);
const tempDir = await mkdtemp(path.join(tmpdir(), 'kristou-p1-ui-'));
after(() => rm(tempDir, { recursive: true, force: true }));

async function bundleTsModule(relPath, outName, stubMap = {}) {
  const outfile = path.join(tempDir, outName);
  await build({
    entryPoints: [new URL(relPath, import.meta.url).pathname],
    outfile,
    bundle: true,
    platform: 'node',
    format: 'cjs',
    loader: { '.css': 'empty' },
    define: { __KRISTOU_SUPABASE_URL__: '""', __KRISTOU_SUPABASE_PUBLISHABLE_KEY__: '""' },
    plugins: [
      {
        name: 'p1-ui-test-resolver',
        setup(builder) {
          for (const [pattern, contents] of Object.entries(stubMap)) {
            builder.onResolve({ filter: new RegExp(pattern) }, () => ({
              path: pattern,
              namespace: `stub-${pattern}`,
            }));
            builder.onLoad({ filter: /.*/, namespace: `stub-${pattern}` }, () => ({ contents }));
          }
          builder.onResolve({ filter: /^[^./]/ }, (args) => ({
            path: require.resolve(args.path),
            external: true,
          }));
        },
      },
    ],
  });
  return require(outfile);
}

const [{ ClassSessionTimingBar }, { useClassSessionTiming }, { PickupStaffQueueSection }] =
  await Promise.all([
    bundleTsModule('../src/components/views/attendance/ClassSessionTimingBar.tsx', 'timing-bar.cjs'),
    bundleTsModule('../src/components/views/attendance/useClassSessionTiming.ts', 'use-timing.cjs'),
    bundleTsModule('../src/components/views/pickup/PickupStaffQueueSection.tsx', 'pickup-staff.cjs'),
  ]);

const CLASS_ID = '11111111-1111-4111-8111-111111111111';
const REQ_ID = '22222222-2222-4222-8222-222222222222';
const CYCLE_ID = '33333333-3333-4333-8333-333333333333';
const STUDENT_ID = '44444444-4444-4444-8444-444444444444';

function makeTiming(overrides = {}) {
  return {
    classId: CLASS_ID,
    schoolDate: '2026-11-28',
    timezone: 'Africa/Tunis',
    hasBaseSchedule: true,
    hasOverride: false,
    baseOpensAt: '16:00:00',
    baseClosesAt: '16:30:00',
    opensAt: '16:00:00',
    closesAt: '16:30:00',
    deltaMinutesTotal: 0,
    version: 0,
    ...overrides,
  };
}

function makeCycle(overrides = {}) {
  return {
    cycleId: CYCLE_ID,
    studentId: STUDENT_ID,
    studentName: 'Salma Trabelsi',
    classId: CLASS_ID,
    className: 'CE1-A',
    schoolDate: '2026-11-28',
    windowId: `${CLASS_ID}:2026-11-28`,
    windowLabel: '16:00 - 16:30',
    windowStatus: 'OPEN',
    attendanceEligibility: 'ELIGIBLE',
    state: 'WAITING',
    version: 1,
    parentArrivedAt: null,
    arrivedByUserId: null,
    intendedCollectorId: null,
    intendedCollectorName: null,
    authorizedCollectors: [],
    releasedAt: null,
    releasedByUserId: null,
    releasedByName: null,
    releasedToCollectorId: null,
    releasedToCollectorName: null,
    actorCanAnnounceArrival: false,
    actorCanConfirmRelease: false,
    revocationStatus: 'NONE',
    outboxStatus: 'NONE',
    lastSyncedAt: '2026-11-28T15:00:00Z',
    ...overrides,
  };
}

test('P1-UI Domain Adapter: validates args, omits p_timezone, parses timing, maps errors, and formats device TZ', async () => {
  const rpcCalls = [];
  const client = {
    rpc: async (fn, args) => {
      rpcCalls.push({ fn, args });
      if (fn === 'get_class_session_timing') {
        return { data: makeTiming(), error: null };
      }
      return {
        data: makeTiming({
          hasOverride: true,
          closesAt: '16:45:00',
          deltaMinutesTotal: 15,
          version: 1,
        }),
        error: null,
      };
    },
  };

  const fetchRes = await fetchClassSessionTiming(CLASS_ID, '2026-11-28', { language: 'en', client });
  assert.equal(fetchRes.ok, true);
  assert.equal(rpcCalls[0].fn, 'get_class_session_timing');
  assert.deepEqual(rpcCalls[0].args, { p_class_id: CLASS_ID, p_school_date: '2026-11-28' });
  assert.equal('p_timezone' in rpcCalls[0].args, false);

  const adjustRes = await adjustClassSessionTiming(
    {
      classId: CLASS_ID,
      deltaMinutes: 15,
      expectedVersion: 0,
      requestId: REQ_ID,
      schoolDate: '2026-11-28',
      reason: '  Teacher extended session  ',
      language: 'en',
    },
    client,
  );
  assert.equal(adjustRes.ok, true);
  assert.equal(adjustRes.data.deltaMinutesTotal, 15);
  assert.equal(adjustRes.data.version, 1);
  assert.deepEqual(rpcCalls[1].args, {
    p_class_id: CLASS_ID,
    p_delta_minutes: 15,
    p_expected_version: 0,
    p_request_id: REQ_ID,
    p_school_date: '2026-11-28',
    p_reason: 'Teacher extended session',
  });

  // Invalid delta rejected client-side without RPC call
  let calledInvalid = false;
  const badDelta = await adjustClassSessionTiming(
    { classId: CLASS_ID, deltaMinutes: 30, expectedVersion: 0, requestId: REQ_ID },
    { rpc: async () => { calledInvalid = true; return { data: null, error: null }; } },
  );
  assert.equal(badDelta.ok, false);
  assert.equal(badDelta.errorCode, 'invalid_timing_delta');
  assert.equal(calledInvalid, false);

  // Error mappings
  const authErr = await fetchClassSessionTiming(CLASS_ID, undefined, {
    client: { rpc: async () => ({ data: null, error: { code: 'P0001', message: 'timing_authority_required' } }) },
  });
  assert.equal(authErr.ok, false);
  assert.equal(authErr.status, 'UNAUTHORIZED');
  assert.equal(authErr.errorCode, 'timing_authority_required');

  for (const code of [
    'version_conflict',
    'same_day_timing_required',
    'schedule_window_max_reached',
    'schedule_unavailable',
    'idempotency_payload_mismatch',
  ]) {
    const errRes = await adjustClassSessionTiming(
      { classId: CLASS_ID, deltaMinutes: 15, expectedVersion: 0, requestId: REQ_ID },
      { rpc: async () => ({ data: null, error: { code: 'P0001', message: code } }) },
    );
    assert.equal(errRes.ok, false);
    assert.equal(errRes.errorCode, code);
  }

  // Malformed RPC payload fails closed
  const badPayload = await fetchClassSessionTiming(CLASS_ID, undefined, {
    client: { rpc: async () => ({ data: { classId: CLASS_ID }, error: null }) },
  });
  assert.equal(badPayload.ok, false);
  assert.equal(badPayload.errorCode, 'malformed_rpc_payload');

  // Timezone formatting (Africa/Tunis is UTC+1 -> 16:00-16:30 Tunis === 15:00-15:30 UTC)
  const tzDisplay = formatClassTimingWindowDisplay(makeTiming(), {
    deviceTimeZone: 'UTC',
    locale: 'en-GB',
  });
  assert.equal(tzDisplay.tunisWindow, '16:00 – 16:30');
  assert.equal(tzDisplay.isDifferentTimezone, true);
  assert.equal(tzDisplay.deviceWindow, '15:00 – 15:30');
});

test('P1-UI ClassSessionTimingBar: renders today controls, unconfigured state, and hides controls on past dates', () => {
  const todayHtml = renderToStaticMarkup(
    React.createElement(ClassSessionTimingBar, {
      timing: makeTiming({ hasOverride: true, closesAt: '16:45:00', deltaMinutesTotal: 15, version: 1 }),
      status: 'READY',
      isToday: true,
      isAdjusting: false,
      errorMessage: null,
      feedback: null,
      language: 'en',
      onExtend15m: () => {},
      onExtend1h: () => {},
      onReset: () => {},
      onRetry: () => {},
    }),
  );
  assert.match(todayHtml, /16:00 – 16:45 \(Africa\/Tunis\)/);
  assert.match(todayHtml, /\+15 min/);
  assert.match(todayHtml, /class-timing-plus-15-btn/);
  assert.match(todayHtml, /class-timing-plus-60-btn/);
  assert.match(todayHtml, /class-timing-reset-btn/);

  const unconfiguredHtml = renderToStaticMarkup(
    React.createElement(ClassSessionTimingBar, {
      timing: makeTiming({ hasBaseSchedule: false, baseOpensAt: null, baseClosesAt: null, opensAt: null, closesAt: null }),
      status: 'READY',
      isToday: true,
      isAdjusting: false,
      errorMessage: null,
      feedback: null,
      language: 'en',
      onExtend15m: () => {},
      onExtend1h: () => {},
      onReset: () => {},
      onRetry: () => {},
    }),
  );
  assert.match(unconfiguredHtml, /class-timing-unconfigured/);
  assert.match(unconfiguredHtml, /disabled=""/);

  const pastHtml = renderToStaticMarkup(
    React.createElement(ClassSessionTimingBar, {
      timing: makeTiming({ schoolDate: '2026-11-27' }),
      status: 'READY',
      isToday: false,
      isAdjusting: false,
      errorMessage: null,
      feedback: null,
      language: 'en',
      onExtend15m: () => {},
      onExtend1h: () => {},
      onReset: () => {},
      onRetry: () => {},
    }),
  );
  assert.match(pastHtml, /class-timing-past-readonly/);
  assert.equal(/class-timing-plus-15-btn/.test(pastHtml), false);
  assert.equal(/class-timing-plus-60-btn/.test(pastHtml), false);
});

test('P1-UI useClassSessionTiming hook: extends +15m, triggers Pickup refresh, and recovers from version_conflict', async () => {
  const container = dom.document.createElement('div');
  dom.document.body.appendChild(container);
  const root = createRoot(container);

  let serverVersion = 0;
  let adjustedCallbacks = 0;
  let conflictOnce = true;

  function Harness() {
    const state = useClassSessionTiming({
      activeClassId: CLASS_ID,
      schoolDate: '2026-11-28',
      canManageTiming: true,
      language: 'en',
      onTimingAdjusted: () => { adjustedCallbacks += 1; },
      adapters: {
        getTodayIso: () => '2026-11-28',
        createRequestId: () => REQ_ID,
        fetchTiming: async () => ({
          ok: true,
          status: 'READY',
          data: makeTiming({
            version: serverVersion,
            hasOverride: serverVersion > 0,
            closesAt: serverVersion > 0 ? '17:30:00' : '16:30:00',
            deltaMinutesTotal: serverVersion > 0 ? 60 : 0,
          }),
        }),
        adjustTiming: async ({ deltaMinutes, expectedVersion }) => {
          if (conflictOnce) {
            conflictOnce = false;
            serverVersion = 2;
            return {
              ok: false,
              status: 'ERROR',
              errorCode: 'version_conflict',
              errorMessage: 'Session timing was updated elsewhere.',
            };
          }
          serverVersion = expectedVersion + 1;
          return {
            ok: true,
            status: 'READY',
            data: makeTiming({
              version: serverVersion,
              hasOverride: true,
              closesAt: '17:45:00',
              deltaMinutesTotal: 60 + deltaMinutes,
            }),
          };
        },
      },
    });
    return React.createElement(ClassSessionTimingBar, {
      timing: state.timing,
      status: state.status,
      isToday: state.isToday,
      isAdjusting: state.isAdjusting,
      errorMessage: state.errorMessage,
      feedback: state.feedback,
      language: 'en',
      onExtend15m: state.extend15m,
      onExtend1h: state.extend1h,
      onReset: state.resetTiming,
      onRetry: () => void state.reloadTiming(),
    });
  }

  await act(async () => {
    root.render(React.createElement(Harness));
  });
  assert.match(container.textContent, /16:00 – 16:30/);

  // First click hits version_conflict -> auto reloads serverVersion=2 (17:30)
  const plus15Btn = container.querySelector('[data-testid="class-timing-plus-15-btn"]');
  await act(async () => {
    plus15Btn.click();
  });
  assert.match(container.textContent, /16:00 – 17:30/);
  assert.match(container.textContent, /updated elsewhere/);
  assert.equal(adjustedCallbacks, 0);

  // Second click succeeds with expectedVersion=2 -> advances to 17:45 & fires onTimingAdjusted
  await act(async () => {
    container.querySelector('[data-testid="class-timing-plus-15-btn"]').click();
  });
  assert.match(container.textContent, /16:00 – 17:45/);
  assert.equal(adjustedCallbacks, 1);

  await act(async () => { root.unmount(); });
  dom.document.body.removeChild(container);
});

test('P1-UI PickupStaffQueueSection: honest empty queue, unconfigured schedule, filtered empty, and error states', async () => {
  const t = (key) => translations.en[key] ?? key;

  // 1. HTTP 200 READY empty queue must NEVER show Pending backend / unavailable fallback
  const readyEmptyHtml = renderToStaticMarkup(
    React.createElement(PickupStaffQueueSection, {
      currentRole: 'TEACHER',
      language: 'en',
      t,
      pickupCycles: [],
      pickupAvailability: 'READY',
      pickupMutationState: {},
      isLoadingPickup: false,
      onRefresh: () => {},
      onConfirmRelease: () => {},
    }),
  );
  assert.match(readyEmptyHtml, /pickup-staff-empty-state/);
  assert.match(readyEmptyHtml, /synced and currently empty/i);
  assert.equal(readyEmptyHtml.includes(translations.en.pickupStateUnavailable), false);
  assert.equal(readyEmptyHtml.includes(translations.en.pickupNoCycleNotice), false);

  // 2. Unconfigured schedule state
  const noScheduleHtml = renderToStaticMarkup(
    React.createElement(PickupStaffQueueSection, {
      currentRole: 'APP_ADMIN',
      language: 'en',
      t,
      pickupCycles: [],
      pickupAvailability: 'READY',
      hasDismissalSchedule: false,
      pickupMutationState: {},
      isLoadingPickup: false,
      onRefresh: () => {},
      onConfirmRelease: () => {},
    }),
  );
  assert.match(noScheduleHtml, /No dismissal schedule configured for today/i);
  assert.equal(noScheduleHtml.includes('Pending backend'), false);

  // 3. Error & Loading states when pickupAvailability !== 'READY'
  const errHtml = renderToStaticMarkup(
    React.createElement(PickupStaffQueueSection, {
      currentRole: 'MANAGER',
      language: 'en',
      t,
      pickupCycles: [],
      pickupAvailability: 'ERROR',
      pickupMutationState: {},
      isLoadingPickup: false,
      onRefresh: () => {},
      onConfirmRelease: () => {},
    }),
  );
  assert.match(errHtml, /pickup-staff-read-error/);
  assert.equal(errHtml.includes('awaiting the server-verified Supabase pickup contract'), false);

  // 4. Filtered empty when active cycles exist in another status
  const container = dom.document.createElement('div');
  dom.document.body.appendChild(container);
  const root = createRoot(container);
  await act(async () => {
    root.render(
      React.createElement(PickupStaffQueueSection, {
        currentRole: 'MANAGER',
        language: 'en',
        t,
        pickupCycles: [makeCycle()],
        pickupAvailability: 'READY',
        pickupMutationState: {},
        isLoadingPickup: false,
        onRefresh: () => {},
        onConfirmRelease: () => {},
      }),
    );
  });
  const buttons = [...container.querySelectorAll('button')];
  const releasedFilterBtn = buttons.find((b) => b.textContent.includes('Released'));
  assert.ok(releasedFilterBtn);
  await act(async () => { releasedFilterBtn.click(); });
  assert.match(container.textContent, /No pupils match the selected status filter/i);
  await act(async () => { root.unmount(); });
  dom.document.body.removeChild(container);
});

test('P1-UI Post-Submit Pickup Refresh: useRegisterDraftAndSave invokes onAttendanceSubmitted after submitted save', async () => {
  const { useRegisterDraftAndSave } = await bundleTsModule(
    '../src/components/views/attendance/useRegisterDraftAndSave.ts',
    'draft-save.cjs',
    {
      'lib\\/attendance\\/api$': `
        export async function fetchAttendanceRegister() {
          return {
            ok: true,
            status: 'READY',
            data: {
              registerId: '99999999-9999-4999-8999-999999999999',
              academicYearId: '88888888-8888-4888-8888-888888888888',
              classId: '${CLASS_ID}',
              teacherUserId: '77777777-7777-4777-8777-777777777777',
              schoolDate: '2026-11-28',
              version: 1,
              status: 'DRAFT',
              rosterFingerprint: 'fp-1',
              submittedAt: null,
              entries: [
                { studentId: '${STUDENT_ID}', membershipId: '66666666-6666-4666-8666-666666666666', fullName: 'Salma', studentCode: 'S1', mark: 'PRESENT', internalComment: '' },
              ],
            },
          };
        }
        export async function saveAttendanceRegister() {
          return { ok: true, status: 'READY', data: { registerId: '99999999-9999-4999-8999-999999999999', version: 2, status: 'SUBMITTED', requestId: '${REQ_ID}' } };
        }
      `,
    },
  );

  let pickupRefreshed = 0;
  let hookApi = null;
  const mountedRef = { current: true };
  const auditRegisterIdRef = { current: '' };

  const invalidateAuditState = () => {};
  function SaveHarness() {
    hookApi = useRegisterDraftAndSave({
      actorScopeKey: 'TEACHER:t1',
      accessMode: 'STAFF_TEACHER',
      isOffice: false,
      activeClassId: CLASS_ID,
      schoolDate: '2026-11-28',
      activeTeacherUserIdParam: '',
      canReadRegisterNow: true,
      language: 'en',
      t: (k) => k,
      mountedRef,
      auditRegisterIdRef,
      invalidateAuditState,
      showAuditPanel: false,
      loadAuditHistory: async () => {},
      onOfficeSaved: () => {},
      onAttendanceSubmitted: () => { pickupRefreshed += 1; },
    });
    return null;
  }

  const container = dom.document.createElement('div');
  dom.document.body.appendChild(container);
  const root = createRoot(container);
  await act(async () => { root.render(React.createElement(SaveHarness)); });
  assert.ok(hookApi.visibleRegister);

  await act(async () => { await hookApi.handleSaveOrSubmit(false); });
  assert.equal(pickupRefreshed, 0);

  await act(async () => { await hookApi.handleSaveOrSubmit(true); });
  assert.equal(pickupRefreshed, 1);

  // Confirm ARCH-08 StaffAttendanceRegisterPanel wires onAttendanceSubmitted -> ClassSessionTimingBar
  const panelSrc = fs.readFileSync(
    path.join(process.cwd(), 'src/components/views/attendance/StaffAttendanceRegisterPanel.tsx'),
    'utf8',
  );
  assert.match(panelSrc, /<ClassSessionTimingBar/);

  await act(async () => { root.unmount(); });
  dom.document.body.removeChild(container);
});
