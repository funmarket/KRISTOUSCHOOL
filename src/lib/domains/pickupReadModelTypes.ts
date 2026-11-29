import type { PickupDurableState } from './pickupTypes.ts';

export type PickupParentAttendanceState = 'NOT_MARKED' | 'PRESENT' | 'LATE' | 'ABSENT' | 'EXCUSED';
export type PickupStaffBoardState = 'NO_SCHEDULE' | 'ATTENDANCE_NOT_SUBMITTED' | 'QUEUE_EMPTY' | 'ALL_RELEASED' | 'ACTIVE';

export interface PickupReadModelCollector {
  collectorId: string;
  fullName: string;
  relationshipLabel: string;
  status: 'ACTIVE' | 'REVOKED';
}

export interface PickupParentChildDay {
  studentId: string;
  studentName: string;
  classId: string | null;
  className: string;
  level: string;
  attendanceState: PickupParentAttendanceState;
  schoolDate: string;
  scheduleState: 'AVAILABLE' | 'NO_SCHEDULE';
  opensAt: string | null;
  closesAt: string | null;
  timezone: 'Africa/Tunis';
  cycleId: string | null;
  cycleState: PickupDurableState | null;
  earlyDeparture: Record<string, unknown> | null;
  collectors: PickupReadModelCollector[];
  disabledActionReason: string | null;
}

export interface PickupStaffClassDay {
  classId: string;
  className: string;
  schoolDate: string;
  scheduleState: 'AVAILABLE' | 'NO_SCHEDULE';
  opensAt: string | null;
  closesAt: string | null;
  baseOpensAt: string | null;
  baseClosesAt: string | null;
  hasTimingOverride: boolean;
  canManageWeeklySchedule: boolean;
  timezone: 'Africa/Tunis';
  boardState: PickupStaffBoardState;
  attendanceSubmitted: boolean;
  activeCycleCount: number;
  releasedCount: number;
}
