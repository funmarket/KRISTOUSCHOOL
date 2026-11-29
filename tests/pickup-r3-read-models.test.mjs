import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { fetchPickupBoardCycles } from '../src/lib/domains/pickup.ts';
import { translations } from '../src/i18n/translations.ts';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const U = '11111111-1111-4111-8111-111111111111';
const V = '22222222-2222-4222-8222-222222222222';

test('R3 transport preserves healthy child/class summaries when no pickup cycle exists', async () => {
  const childRow = {
    cycle_id: null, student_id: U, student_label: 'Lina', class_id: null, class_label: null,
    state: null, version: null, school_date: '2026-11-29', window_start: null, window_end: null,
    eligible: false, eligibility_reason: 'class_unassigned', collectors: [], arrival_at: null,
    arrival_actor_label: null, collector_label: null, release_at: null, release_actor_label: null,
    can_announce_arrival: false, can_confirm_release: false, schedule_available: false, early_departure: null,
    read_model: { studentId: U, studentName: 'Lina', classId: null, className: '', level: '',
      attendanceState: 'NOT_MARKED', schoolDate: '2026-11-29', scheduleState: 'NO_SCHEDULE',
      opensAt: null, closesAt: null, timezone: 'Africa/Tunis', cycleState: null,
      earlyDeparture: null, collectors: [], disabledActionReason: 'CLASS_UNASSIGNED' },
  };
  const parent = await fetchPickupBoardCycles({ role: 'PARENT' }, { rpc: async () => ({ data: [childRow], error: null }) });
  assert.equal(parent.ok, true);
  assert.equal(parent.availability, 'READY');
  assert.equal(parent.records.length, 0);
  assert.equal(parent.parentChildren?.[0].attendanceState, 'NOT_MARKED');
  assert.equal(parent.parentChildren?.[0].disabledActionReason, 'CLASS_UNASSIGNED');

  const staffRow = {
    cycle_id: null, student_id: null, student_label: null, class_id: V, class_label: 'CE1',
    state: null, version: null, school_date: '2026-11-29', window_start: null, window_end: null,
    eligible: false, eligibility_reason: 'register_not_submitted', collectors: [], arrival_at: null,
    arrival_actor_label: null, collector_label: null, release_at: null, release_actor_label: null,
    can_announce_arrival: false, can_confirm_release: false, schedule_available: false, early_departure: null,
    read_model: { rowKind: 'CLASS_SUMMARY', classId: V, className: 'CE1', schoolDate: '2026-11-29',
      scheduleState: 'NO_SCHEDULE', opensAt: null, closesAt: null, timezone: 'Africa/Tunis',
      boardState: 'NO_SCHEDULE', attendanceSubmitted: false, activeCycleCount: 0, releasedCount: 0 },
  };
  const stateRows = ['NO_SCHEDULE', 'ATTENDANCE_NOT_SUBMITTED', 'QUEUE_EMPTY', 'ALL_RELEASED'].map((boardState, index) => ({
    ...staffRow,
    class_id: `${index + 1}`.padStart(8, '0'), class_label: `Class ${index + 1}`,
    read_model: { ...staffRow.read_model, classId: `class-${index}`, className: `Class ${index + 1}`,
      boardState, attendanceSubmitted: boardState !== 'ATTENDANCE_NOT_SUBMITTED',
      activeCycleCount: boardState === 'ALL_RELEASED' ? 2 : 0, releasedCount: boardState === 'ALL_RELEASED' ? 2 : 0,
      scheduleState: boardState === 'NO_SCHEDULE' ? 'NO_SCHEDULE' : 'AVAILABLE' },
  }));
  const staff = await fetchPickupBoardCycles({ role: 'TEACHER' }, { rpc: async () => ({ data: stateRows, error: null }) });
  assert.equal(staff.ok, true);
  assert.equal(staff.records.length, 0);
  assert.deepEqual(staff.staffClasses?.map((row) => row.boardState), ['NO_SCHEDULE', 'ATTENDANCE_NOT_SUBMITTED', 'QUEUE_EMPTY', 'ALL_RELEASED']);
  assert.equal(staff.staffClasses?.[0].className, 'Class 1');

  const malformed = await fetchPickupBoardCycles({ role: 'PARENT' }, { rpc: async () => ({ data: [{ cycle_id: null }], error: null }) });
  assert.equal(malformed.ok, false);
  assert.equal(malformed.availability, 'ERROR');
});

test('R3 Parent child/day states render in EN, FR and AR', async () => {
  const require = createRequire(import.meta.url);
  const outfile = path.join('/tmp', 'kristou-r3-parent-section.cjs');
  await build({
    entryPoints: [path.join(ROOT, 'src/components/views/pickup/PickupBoardSections.tsx')],
    outfile, bundle: true, platform: 'node', format: 'cjs', jsx: 'automatic',
    plugins: [{ name: 'external-packages', setup(builder) {
      builder.onResolve({ filter: /^[^./]/ }, (args) => ({ path: require.resolve(args.path), external: true }));
    } }],
  });
  const { PickupParentSection } = require(outfile);
  const formats = {
    date: new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Tunis', year: 'numeric', month: '2-digit', day: '2-digit' }),
    time: new Intl.DateTimeFormat('en-GB', { timeZone: 'Africa/Tunis', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }),
  };
  const dateAt = (date) => {
    const parts = formats.date.formatToParts(date);
    const p = (key) => parts.find((item) => item.type === key)?.value ?? '';
    return `${p('year')}-${p('month')}-${p('day')}`;
  };
  const render = (language, attendanceState, scheduleState = 'NO_SCHEDULE', options = {}) => {
    const now = new Date();
    const text = formats.time.format(now);
    const [hour, minute] = text.split(':').map(Number);
    const localMinutes = hour * 60 + minute + (options.offsetMinutes ?? 0);
    const dayShift = Math.floor(localMinutes / 1440);
    const normalized = (localMinutes % 1440 + 1440) % 1440;
    const opensAt = options.opensAt ?? `${String(Math.floor(normalized / 60)).padStart(2, '0')}:${String(normalized % 60).padStart(2, '0')}:00`;
    const closeMinutes = (hour * 60 + minute + (options.closeOffsetMinutes ?? options.offsetMinutes ?? 0) + 1440) % 1440;
    const closesAt = options.closesAt ?? `${String(Math.floor(closeMinutes / 60)).padStart(2, '0')}:${String(closeMinutes % 60).padStart(2, '0')}:00`;
    const schoolDay = dayShift === 0 ? dateAt(now) : dateAt(new Date(now.getTime() + dayShift * 86400000));
    const child = { studentId: U, studentName: 'Lina', classId: V, className: 'CE1', level: 'CE1', attendanceState,
      schoolDate: schoolDay, scheduleState, opensAt: scheduleState === 'AVAILABLE' ? opensAt : null,
      closesAt: scheduleState === 'AVAILABLE' ? closesAt : null, timezone: 'Africa/Tunis',
      cycleId: options.cycleState ? V : null, cycleState: options.cycleState ?? null, earlyDeparture: null,
      collectors: [{ collectorId: '33333333-3333-4333-8333-333333333333', fullName: 'Amira', relationshipLabel: 'Mother', status: 'ACTIVE' }],
      disabledActionReason: null };
    const cycle = options.cycleState ? [{ cycleId: V, studentId: U, studentName: 'Lina', classId: V, className: 'CE1',
      schoolDate: schoolDay, windowId: null, windowLabel: '08:00 - 16:00', windowStart: null, windowEnd: null,
      windowStatus: 'OPEN', attendanceEligibility: 'ELIGIBLE', state: options.cycleState, version: 1,
      parentArrivedAt: options.cycleState === 'PARENT_ARRIVED' ? now.toISOString() : null, arrivedByUserId: null,
      intendedCollectorId: '33333333-3333-4333-8333-333333333333', intendedCollectorName: 'Amira',
      authorizedCollectors: child.collectors, releasedAt: options.cycleState === 'RELEASED' ? now.toISOString() : null,
      releasedByUserId: null, releasedByName: 'Office', releasedToCollectorId: null, releasedToCollectorName: 'Amira',
      actorCanAnnounceArrival: options.cycleState === 'WAITING', actorCanConfirmRelease: false, revocationStatus: 'NONE' }] : [];
    return renderToStaticMarkup(React.createElement(PickupParentSection, {
      currentUserId: U, language, t: (key) => translations[language][key] ?? key,
      userChildren: [{ id: U, fullName: 'Lina', classId: V, className: 'CE1', photoUrl: '', pickupAuthorizedNames: ['Amira'] }],
      parentChildren: [child], pickupCycles: cycle, pickupAvailability: 'READY', pickupMutationState: {},
      isLoadingPickup: false, onRefresh: () => {}, onAnnounceArrival: () => {},
    }));
  };
  const expected = {
    en: ['Not marked present today', 'Absent today', 'Excused today', 'No dismissal schedule today', 'Ready for pickup', 'School notified'],
    fr: ['Présence non enregistrée aujourd’hui', 'Absent aujourd’hui', 'Absence justifiée aujourd’hui', 'Aucun horaire de sortie aujourd’hui', 'Prêt pour la sortie', 'École notifiée'],
    ar: ['لم يتم تسجيل الحضور اليوم', 'غائب اليوم', 'غياب بعذر اليوم', 'لا يوجد جدول خروج اليوم', 'جاهز للاستلام', 'تم إشعار المدرسة'],
  };
  for (const language of ['en', 'fr', 'ar']) {
    const html = [
      render(language, 'NOT_MARKED'), render(language, 'ABSENT'), render(language, 'EXCUSED'),
      render(language, 'PRESENT', 'NO_SCHEDULE'), render(language, 'PRESENT', 'AVAILABLE', { cycleState: 'WAITING' }),
      render(language, 'PRESENT', 'AVAILABLE', { cycleState: 'PARENT_ARRIVED' }),
    ];
    expected[language].forEach((phrase, index) => assert.ok(html[index].includes(phrase), `${language} should render ${phrase}`));
    assert.ok(!html.some((result) => result.includes('Unknown status')), html.join('\n---\n'));
  }
  const before = render('en', 'PRESENT', 'AVAILABLE', { offsetMinutes: 10 });
  assert.match(before, /Opens at/);
  const during = render('en', 'PRESENT', 'AVAILABLE', { offsetMinutes: -10, closeOffsetMinutes: 10, cycleState: 'WAITING' });
  assert.match(during, /Ready for pickup/);
  const after = render('en', 'PRESENT', 'AVAILABLE', { offsetMinutes: -10, opensAt: '00:00:00', closesAt: '00:00:00' });
  assert.match(after, /Pickup window closed/);
  const released = render('en', 'PRESENT', 'AVAILABLE', { cycleState: 'RELEASED' });
  assert.match(released, /Released/);
});

test('R3 My Kids projection renders server attendance and verified collector names', async () => {
  const require = createRequire(import.meta.url);
  const outfile = path.join('/tmp', 'kristou-r3-my-kids.cjs');
  await build({
    entryPoints: [path.join(ROOT, 'src/components/homepages/shared/ParentChildrenOverviewPanel.tsx')],
    outfile, bundle: true, platform: 'node', format: 'cjs', jsx: 'automatic',
    plugins: [{ name: 'external-packages', setup(builder) {
      builder.onResolve({ filter: /^[^./]/ }, (args) => ({ path: require.resolve(args.path), external: true }));
    } }],
  });
  const { ParentChildrenOverviewPanel } = require(outfile);
  const expectedAttendance = { en: 'Present', fr: 'Présent', ar: 'حاضر' };
  const attendanceLabels = { en: 'Today’s attendance:', fr: 'Présence du jour :', ar: 'حضور اليوم:' };
  for (const language of ['en', 'fr', 'ar']) {
    const html = renderToStaticMarkup(React.createElement(ParentChildrenOverviewPanel, {
      linkedChildren: [{ id: U, fullName: 'Lina', classId: V, className: 'CE1', level: 'CE1', birthDate: '', photoUrl: '',
        pickupAuthorizedNames: ['Amira Ben Ali'], pickupAttendanceState: 'PRESENT', pickupScheduleState: 'AVAILABLE',
        pickupOpensAt: '15:00:00', pickupClosesAt: '16:00:00' }], activeChildId: U, language,
      onClose: () => {}, onSelectChild: () => {}, onOpenClass: () => {}, onOpenPickup: () => {},
    }));
    assert.ok(html.includes(attendanceLabels[language]));
    assert.ok(html.includes(expectedAttendance[language]));
    assert.ok(html.includes('Amira Ben Ali'));
    assert.ok(html.includes('15:00 – 16:00'));
  }
});
