import React, { useMemo } from 'react';
import type { Language } from '../../../types.ts';
import type { PickupStaffClassDay } from '../../../lib/domains/pickupTypes.ts';
import { PickupDismissalPolicyCard } from './PickupDismissalPolicyCard.tsx';

export function PickupTeacherWeeklyScheduleCard({
  language, summaries, onSaved,
}: { language: Language; summaries: readonly PickupStaffClassDay[]; onSaved: () => void }) {
  const classOptions = useMemo(() => summaries.filter((item) => item.canManageWeeklySchedule)
    .map(({ classId, className }) => ({ id: classId, name: className })), [summaries]);
  if (!classOptions.length) return null;
  return <PickupDismissalPolicyCard language={language} canManageSchoolwide={false}
    classOptions={classOptions} onSaved={onSaved} />;
}
