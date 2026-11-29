import React from 'react';
import type { Language } from '../../../types.ts';
import type { PickupStaffClassDay } from '../../../lib/domains/pickupTypes.ts';
import { pickText } from '../../../i18n/homepages.ts';

export function PickupClassDaySummaries({ items, language }: { items: readonly PickupStaffClassDay[]; language: Language }) {
  if (!items.length) return null;
  const copy = (state: PickupStaffClassDay['boardState']) => {
    const labels: Record<PickupStaffClassDay['boardState'], { ar: string; fr: string; en: string }> = {
      NO_SCHEDULE: { ar: 'لا يوجد جدول خروج اليوم', fr: 'Aucun horaire de sortie aujourd’hui', en: 'No schedule configured today' },
      ATTENDANCE_NOT_SUBMITTED: { ar: 'لم يتم إرسال سجل الحضور', fr: 'Le registre de présence n’est pas soumis', en: 'Attendance not submitted' },
      QUEUE_EMPTY: { ar: 'تم تسجيل الحضور ولا يوجد تلاميذ في قائمة الاستلام', fr: 'Présence soumise, aucun élève dans la file', en: 'Attendance submitted; pickup queue is empty' },
      ALL_RELEASED: { ar: 'تم تسليم جميع التلاميذ', fr: 'Tous les élèves ont été remis', en: 'All pupils released' },
      ACTIVE: { ar: 'قائمة الاستلام نشطة', fr: 'File de sortie active', en: 'Pickup queue active' },
    };
    return pickText({ ...labels[state], es: labels[state].en, de: labels[state].en, pt: labels[state].en }, language);
  };
  const time = (value: string | null) => value ? value.slice(0, 5) : '';
  const scheduleCopy = (item: PickupStaffClassDay) => {
    if (item.scheduleState !== 'AVAILABLE' || !item.opensAt || !item.closesAt) return null;
    const effective = `${time(item.opensAt)} – ${time(item.closesAt)} · Africa/Tunis`;
    if (!item.hasTimingOverride || !item.baseOpensAt || !item.baseClosesAt) return effective;
    const base = `${time(item.baseOpensAt)} – ${time(item.baseClosesAt)}`;
    const labels = {
      ar: `الأساسي ${base} · المعدل اليوم ${effective}`,
      fr: `Base ${base} · ajusté aujourd’hui ${effective}`,
      en: `Base ${base} · adjusted today ${effective}`,
    };
    return pickText({ ...labels, es: labels.en, de: labels.en, pt: labels.en }, language);
  };
  return (
    <section aria-label={pickText({ ar: 'حالة الأقسام اليوم', fr: 'État des classes aujourd’hui', en: 'Class status today', es: 'Class status today', de: 'Class status today', pt: 'Class status today' }, language)} className="space-y-2" data-testid="pickup-class-day-summaries">
      {items.map((item) => (
        <article key={item.classId} data-testid={`pickup-class-day-${item.classId}`} className="rounded-xl border border-slate-200 dark:border-zinc-700 bg-white/70 dark:bg-zinc-900/60 px-3 py-2">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <strong className="text-xs text-slate-900 dark:text-white">{item.className}</strong>
            <span className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">{copy(item.boardState)}</span>
          </div>
          {scheduleCopy(item) && <p className="mt-1 text-[11px] text-slate-500 dark:text-zinc-400">{scheduleCopy(item)}</p>}
        </article>
      ))}
    </section>
  );
}
