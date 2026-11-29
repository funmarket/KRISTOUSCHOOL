import React, { useEffect, useState } from 'react';
import { createPickupDismissalPolicy, fetchActivePickupClasses, fetchPickupDismissalPolicies,
  replacePickupDismissalPolicy, type PickupDismissalPolicy, type PickupPolicyInput } from '../../../lib/domains/pickup.ts';
import type { Language } from '../../../types.ts';
import { pickText } from '../../../i18n/homepages.ts';

const DAYS = [
  { en: 'Sunday', fr: 'Dimanche', ar: 'الأحد' }, { en: 'Monday', fr: 'Lundi', ar: 'الإثنين' },
  { en: 'Tuesday', fr: 'Mardi', ar: 'الثلاثاء' }, { en: 'Wednesday', fr: 'Mercredi', ar: 'الأربعاء' },
  { en: 'Thursday', fr: 'Jeudi', ar: 'الخميس' }, { en: 'Friday', fr: 'Vendredi', ar: 'الجمعة' },
  { en: 'Saturday', fr: 'Samedi', ar: 'السبت' },
];
const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Tunis', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const field = 'w-full rounded-xl border border-gray-200 dark:border-gray-700 bg-white dark:bg-gray-900 px-3 py-2';
const errorText = (e: unknown) => e instanceof Error ? e.message : 'Unable to verify dismissal policy operation.';
const words = (language: Language, en: string, fr: string, ar: string) => pickText({
  en, fr, ar, es: en, de: en, pt: en,
}, language);

export interface PickupPolicyClassOption { id: string; name: string }
export interface PickupDismissalPolicyCardProps {
  language?: Language;
  canManageSchoolwide?: boolean;
  /** When supplied, the caller has already narrowed these to server-authorized classes. */
  classOptions?: readonly PickupPolicyClassOption[];
  onSaved?: () => void;
}

export function PickupDismissalPolicyCard({
  language = 'en', canManageSchoolwide = true, classOptions, onSaved,
}: PickupDismissalPolicyCardProps) {
  const [policies, setPolicies] = useState<PickupDismissalPolicy[]>([]);
  const [classes, setClasses] = useState<PickupPolicyClassOption[]>(classOptions ? [...classOptions] : []);
  const newForm = (): PickupPolicyInput => ({
    classId: canManageSchoolwide ? null : classOptions?.[0]?.id ?? null,
    weekday: 1, opensAt: '', closesAt: '', effectiveFrom: today(), effectiveUntil: null, reason: '',
  });
  const [form, setForm] = useState<PickupPolicyInput>(newForm);
  const [selected, setSelected] = useState<PickupDismissalPolicy | null>(null);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const reload = async () => {
    setReady(false);
    const [rows, activeClasses] = await Promise.all([
      fetchPickupDismissalPolicies(),
      classOptions === undefined ? fetchActivePickupClasses() : Promise.resolve([...classOptions]),
    ]);
    setPolicies(rows); setClasses(activeClasses); setReady(true);
    if (!canManageSchoolwide && activeClasses.length) {
      setForm((prev) => prev.classId ? prev : { ...prev, classId: activeClasses[0].id });
    }
  };
  useEffect(() => {
    let active = true;
    void Promise.all([
      fetchPickupDismissalPolicies(),
      classOptions === undefined ? fetchActivePickupClasses() : Promise.resolve([...classOptions]),
    ]).then(([rows, activeClasses]) => {
      if (active) {
        setPolicies(rows); setClasses(activeClasses); setReady(true);
        if (!canManageSchoolwide && activeClasses.length) setForm((prev) => prev.classId ? prev : { ...prev, classId: activeClasses[0].id });
      }
    }).catch((e) => { if (active) setError(errorText(e)); });
    return () => { active = false; };
  }, [canManageSchoolwide, classOptions]);
  const edit = (policy: PickupDismissalPolicy) => {
    setSelected(policy); setNotice(''); setError('');
    setForm({ classId: policy.classId, weekday: policy.weekday, opensAt: policy.opensAt, closesAt: policy.closesAt,
      effectiveFrom: policy.effectiveFrom, effectiveUntil: policy.effectiveUntil, reason: '' });
  };
  const change = <K extends keyof PickupPolicyInput,>(key: K, value: PickupPolicyInput[K]) =>
    setForm((prev) => ({ ...prev, [key]: value }));
  const save = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!ready || busy) return;
    setBusy(true); setError(''); setNotice('');
    try {
      if (selected) await replacePickupDismissalPolicy(selected.id, form);
      else await createPickupDismissalPolicy(form);
      setSelected(null); setForm(newForm()); setNotice(words(language, 'Policy saved on server.', 'Horaire enregistré sur le serveur.', 'تم حفظ الجدول على الخادم.'));
      onSaved?.(); await reload();
    } catch (e) {
      setError(errorText(e) + ' ' + words(language,
        'Refresh the policy list before retrying if the outcome is uncertain.',
        'Actualisez la liste avant de réessayer si le résultat est incertain.',
        'حدّث قائمة الجداول قبل إعادة المحاولة إذا كانت النتيجة غير مؤكدة.'));
      setReady(false);
    } finally { setBusy(false); }
  };
  const dayName = (day: number) => pickText({ ...DAYS[day], es: DAYS[day].en, de: DAYS[day].en, pt: DAYS[day].en }, language);
  const canReplace = (policy: PickupDismissalPolicy) => canManageSchoolwide ||
    (policy.classId !== null && classes.some((item) => item.id === policy.classId));

  return <section data-testid="pickup-dismissal-policy-card" className="rounded-2xl border border-gray-200 dark:border-gray-800 p-4 space-y-3 text-xs">
    <h3 className="font-bold text-sm">{words(language, 'Dismissal schedules — Africa/Tunis', 'Horaires de sortie — Africa/Tunis', 'جداول الخروج — Africa/Tunis')}</h3>
    <button type="button" disabled={busy} className={field} onClick={() => {
      setBusy(true); setError(''); void reload().catch((e) => setError(errorText(e))).finally(() => setBusy(false));
    }}>{words(language, 'Refresh policies', 'Actualiser les horaires', 'تحديث الجداول')}</button>
    {error && <p role="alert" className="text-red-700 dark:text-red-300">{error}</p>}
    {notice && <p role="status">{notice}</p>}
    {!ready && !error && <p>{words(language, 'Loading schedules…', 'Chargement des horaires…', 'جارٍ تحميل الجداول…')}</p>}
    {ready && policies.length === 0 && <p>{words(language, 'No active dismissal policies configured.', 'Aucun horaire de sortie actif.', 'لا توجد جداول خروج نشطة.')}</p>}
    {ready && policies.map((policy) => <div key={policy.id} className="rounded-xl border p-3 space-y-1">
      <div className="font-bold">{policy.classId === null
        ? words(language, 'Schoolwide', 'École entière', 'على مستوى المدرسة') : policy.className} · {dayName(policy.weekday)} · Rev {policy.revision}</div>
      <div>{policy.opensAt} – {policy.closesAt} · Africa/Tunis</div>
      <div>{policy.effectiveFrom} – {policy.effectiveUntil ?? words(language, 'No end date', 'Sans date de fin', 'بلا تاريخ انتهاء')}</div>
      {policy.reason && <div>{policy.reason}</div>}
      {canReplace(policy) && <button type="button" disabled={busy} className="underline" onClick={() => edit(policy)}>
        {words(language, 'Replace', 'Remplacer', 'استبدال')}
      </button>}
    </div>)}
    <form onSubmit={save} className="space-y-3">
      <h4 className="font-bold">{selected
        ? words(language, 'Replace policy (scope and weekday retained)', 'Remplacer (portée et jour conservés)', 'استبدال الجدول (مع الحفاظ على النطاق واليوم)')
        : words(language, 'Create policy', 'Créer un horaire', 'إنشاء جدول')}</h4>
      <fieldset disabled={!ready || busy} className="grid grid-cols-1 sm:grid-cols-2 gap-3">
        <label>{words(language, 'Scope', 'Portée', 'النطاق')}<select className={field} value={form.classId ?? ''} disabled={Boolean(selected)}
          onChange={(e) => change('classId', e.target.value || null)}>
          {canManageSchoolwide && <option value="">{words(language, 'Schoolwide', 'École entière', 'على مستوى المدرسة')}</option>}
          {classes.map((cls) => <option key={cls.id} value={cls.id}>{words(language, 'Class', 'Classe', 'قسم')}: {cls.name}</option>)}
          {selected?.classId && !classes.some((cls) => cls.id === selected.classId) && <option value={selected.classId}>{selected.className}</option>}
        </select></label>
        <label>{words(language, 'Weekday', 'Jour', 'اليوم')}<select className={field} value={form.weekday} disabled={Boolean(selected)}
          onChange={(e) => change('weekday', Number(e.target.value))}>
          {DAYS.map((day, index) => <option key={day.en} value={index}>{dayName(index)}</option>)}
        </select></label>
        <label>{words(language, 'Opens at', 'Ouverture', 'يفتح عند')}<input className={field} type="time" step="1" required value={form.opensAt} onChange={(e) => change('opensAt', e.target.value)} /></label>
        <label>{words(language, 'Closes at', 'Fermeture', 'يغلق عند')}<input className={field} type="time" step="1" required value={form.closesAt} onChange={(e) => change('closesAt', e.target.value)} /></label>
        <label>{words(language, 'Effective from', 'Valide à partir du', 'ساري من')}<input className={field} type="date" required value={form.effectiveFrom} onChange={(e) => change('effectiveFrom', e.target.value)} /></label>
        <label>{words(language, 'Effective until (optional)', 'Valide jusqu’au (facultatif)', 'ساري حتى (اختياري)')}<input className={field} type="date" min={form.effectiveFrom}
          value={form.effectiveUntil ?? ''} onChange={(e) => change('effectiveUntil', e.target.value || null)} /></label>
        <label className="sm:col-span-2">{words(language, 'Reason', 'Motif', 'السبب')}<textarea className={field} required minLength={3} maxLength={500}
          value={form.reason} onChange={(e) => change('reason', e.target.value)} /></label>
        <button type="submit" className="rounded-xl bg-emerald-700 text-white p-2 font-bold">
          {busy ? words(language, 'Saving…', 'Enregistrement…', 'جارٍ الحفظ…') : selected
            ? words(language, 'Replace policy', 'Remplacer l’horaire', 'استبدال الجدول')
            : words(language, 'Create policy', 'Créer un horaire', 'إنشاء جدول')}
        </button>
        {selected && <button type="button" className={field} onClick={() => { setSelected(null); setForm(newForm()); }}>
          {words(language, 'Cancel replacement', 'Annuler le remplacement', 'إلغاء الاستبدال')}
        </button>}
      </fieldset>
    </form>
  </section>;
}
