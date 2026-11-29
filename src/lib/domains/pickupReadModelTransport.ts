import type { PickupAuthorizedCollectorSummary, PickupDurableState, PickupParentChildDay, PickupStaffClassDay } from './pickupTypes.ts';
import { VALID_STATES } from './pickupTransportErrors.ts';

function parseCollectors(raw: unknown): PickupAuthorizedCollectorSummary[] | null {
  if (!Array.isArray(raw)) return null;
  const out: PickupAuthorizedCollectorSummary[] = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object') return null;
    const row = item as Record<string, unknown>;
    if (typeof row.id !== 'string' || !row.id || typeof row.displayName !== 'string' || !row.displayName) return null;
    out.push({ collectorId: row.id, fullName: row.displayName,
      relationshipLabel: typeof row.relationshipLabel === 'string' ? row.relationshipLabel : '', status: 'ACTIVE' });
  }
  return out;
}

export function mapParentDay(raw: Record<string, unknown>): PickupParentChildDay | null {
  const model = raw.read_model && typeof raw.read_model === 'object' ? raw.read_model as Record<string, unknown> : null;
  if (!model || typeof model.studentId !== 'string' || typeof model.studentName !== 'string' ||
      !['NOT_MARKED', 'PRESENT', 'LATE', 'ABSENT', 'EXCUSED'].includes(String(model.attendanceState)) ||
      typeof model.schoolDate !== 'string' || !['AVAILABLE', 'NO_SCHEDULE'].includes(String(model.scheduleState))) return null;
  const collectors = parseCollectors(model.collectors);
  if (!collectors) return null;
  return {
    studentId: model.studentId, studentName: model.studentName,
    classId: typeof model.classId === 'string' && model.classId ? model.classId : null,
    className: typeof model.className === 'string' ? model.className : '',
    level: typeof model.level === 'string' ? model.level : '',
    attendanceState: model.attendanceState as PickupParentChildDay['attendanceState'],
    schoolDate: model.schoolDate, scheduleState: model.scheduleState as PickupParentChildDay['scheduleState'],
    opensAt: typeof model.opensAt === 'string' ? model.opensAt : null,
    closesAt: typeof model.closesAt === 'string' ? model.closesAt : null,
    timezone: 'Africa/Tunis', cycleId: typeof raw.cycle_id === 'string' ? raw.cycle_id : null,
    cycleState: typeof raw.state === 'string' && VALID_STATES.has(raw.state as PickupDurableState)
      ? raw.state as PickupDurableState : null,
    earlyDeparture: model.earlyDeparture && typeof model.earlyDeparture === 'object' ? model.earlyDeparture as Record<string, unknown> : null,
    collectors, disabledActionReason: typeof model.disabledActionReason === 'string' ? model.disabledActionReason : null,
  };
}

export function mapStaffClassDay(raw: Record<string, unknown>): PickupStaffClassDay | null {
  const model = raw.read_model && typeof raw.read_model === 'object' ? raw.read_model as Record<string, unknown> : null;
  if (!model || model.rowKind !== 'CLASS_SUMMARY' || typeof model.classId !== 'string' || typeof model.className !== 'string' ||
      typeof model.schoolDate !== 'string' || !['AVAILABLE', 'NO_SCHEDULE'].includes(String(model.scheduleState)) ||
      !['NO_SCHEDULE', 'ATTENDANCE_NOT_SUBMITTED', 'QUEUE_EMPTY', 'ALL_RELEASED', 'ACTIVE'].includes(String(model.boardState)) ||
      typeof model.attendanceSubmitted !== 'boolean' || typeof model.activeCycleCount !== 'number' || typeof model.releasedCount !== 'number') return null;
  return {
    classId: model.classId, className: model.className, schoolDate: model.schoolDate,
    scheduleState: model.scheduleState as PickupStaffClassDay['scheduleState'],
    opensAt: typeof model.opensAt === 'string' ? model.opensAt : null,
    closesAt: typeof model.closesAt === 'string' ? model.closesAt : null,
    baseOpensAt: typeof model.baseOpensAt === 'string' ? model.baseOpensAt : null,
    baseClosesAt: typeof model.baseClosesAt === 'string' ? model.baseClosesAt : null,
    hasTimingOverride: model.hasTimingOverride === true,
    canManageWeeklySchedule: model.canManageWeeklySchedule === true,
    timezone: 'Africa/Tunis', boardState: model.boardState as PickupStaffClassDay['boardState'],
    attendanceSubmitted: model.attendanceSubmitted, activeCycleCount: model.activeCycleCount, releasedCount: model.releasedCount,
  };
}
