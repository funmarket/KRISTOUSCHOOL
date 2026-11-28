import React, { useEffect, useState, useCallback } from 'react';
import { createPickupDismissalPolicy, fetchActivePickupClasses, fetchPickupDismissalPolicies,
  replacePickupDismissalPolicy, type PickupDismissalPolicy, type PickupPolicyInput } from '../../../lib/domains/pickup.ts';

const weekdays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Tunis', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
const blank = (): PickupPolicyInput => ({
  classId: null, weekday: 1, opensAt: '', closesAt: '', effectiveFrom: today(), effectiveUntil: null, reason: '',
});
const field = 'w-full rounded-xl border border-gray-200 dark:border-gray-700 bg-white dark:bg-gray-900 px-3 py-2';
const errorText = (e: unknown) => e instanceof Error ? e.message : 'Unable to verify dismissal policy operation.';

export function PickupDismissalPolicyCard({ onSaved }: { onSaved?: () => void }) {
  const [policies, setPolicies] = useState<PickupDismissalPolicy[]>([]);
  const [classes, setClasses] = useState<{ id: string; name: string }[]>([]);
  const [form, setForm] = useState<PickupPolicyInput>(blank);
  const [selected, setSelected] = useState<PickupDismissalPolicy | null>(null);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const reload = useCallback(async () => {
    setReady(false);
    const [rows, activeClasses] = await Promise.all([fetchPickupDismissalPolicies(), fetchActivePickupClasses()]);
    setPolicies(rows); setClasses(activeClasses); setReady(true);
  }, []);
  useEffect(() => {
    let active = true;
    void Promise.all([fetchPickupDismissalPolicies(), fetchActivePickupClasses()]).then(([rows, activeClasses]) => {
      if (active) { setPolicies(rows); setClasses(activeClasses); setReady(true); }
    }).catch(e => { if (active) setError(errorText(e)); });
    return () => { active = false; };
  }, []);
  const edit = (p: PickupDismissalPolicy) => {
    setSelected(p); setNotice(''); setError('');
    setForm({ classId: p.classId, weekday: p.weekday, opensAt: p.opensAt, closesAt: p.closesAt,
      effectiveFrom: p.effectiveFrom, effectiveUntil: p.effectiveUntil, reason: '' });
  };
  const change = <K extends keyof PickupPolicyInput,>(key: K, value: PickupPolicyInput[K]) =>
    setForm(prev => ({ ...prev, [key]: value }));
  const save = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!ready || busy) return;
    setBusy(true); setError(''); setNotice('');
    try {
      if (selected) await replacePickupDismissalPolicy(selected.id, form);
      else await createPickupDismissalPolicy(form);
      setSelected(null); setForm(blank()); setNotice('Policy saved on server.');
      onSaved?.();
      await reload();
    } catch (e) {
      setError(errorText(e) + ' Refresh the policy list before retrying if the outcome is uncertain.');
      setReady(false);
    } finally { setBusy(false); }
  };
  return <section data-testid="pickup-dismissal-policy-card" className="rounded-2xl border border-gray-200 dark:border-gray-800 p-4 space-y-3 text-xs">
    <h3 className="font-bold text-sm">Dismissal schedules — Africa/Tunis</h3>
    <button type="button" disabled={busy} className={field} onClick={() => {
      setBusy(true); setError(''); void reload().catch(e => setError(errorText(e))).finally(() => setBusy(false));
    }}>Refresh policies</button>
    {error && <p role="alert" className="text-red-700 dark:text-red-300">{error}</p>}
    {notice && <p role="status">{notice}</p>}
    {!ready && !error && <p>Loading schedules…</p>}
    {ready && policies.length === 0 && <p>No active dismissal policies configured.</p>}
    {ready && policies.map(p => <div key={p.id} className="rounded-xl border p-3 space-y-1">
      <div className="font-bold">{p.classId === null ? 'Schoolwide' : p.className} · {weekdays[p.weekday]} · Rev {p.revision}</div>
      <div>{p.opensAt} – {p.closesAt} · Africa/Tunis</div>
      <div>{p.effectiveFrom} – {p.effectiveUntil ?? 'No end date'}</div>
      {p.reason && <div>{p.reason}</div>}
      <button type="button" disabled={busy} className="underline" onClick={() => edit(p)}>Replace</button>
    </div>)}
    <form onSubmit={save} className="space-y-3">
      <h4 className="font-bold">{selected ? 'Replace policy (scope and weekday retained)' : 'Create policy'}</h4>
      <fieldset disabled={!ready || busy} className="grid grid-cols-1 sm:grid-cols-2 gap-3">
        <label>Scope<select className={field} value={form.classId ?? ''} disabled={Boolean(selected)}
          onChange={e => change('classId', e.target.value || null)}>
          <option value="">Schoolwide</option>
          {classes.map(c => <option key={c.id} value={c.id}>Class: {c.name}</option>)}
          {selected?.classId && !classes.some(c => c.id === selected.classId) &&
            <option value={selected.classId}>{selected.className}</option>}
        </select></label>
        <label>Weekday<select className={field} value={form.weekday} disabled={Boolean(selected)}
          onChange={e => change('weekday', Number(e.target.value))}>
          {weekdays.map((day, i) => <option key={day} value={i}>{day}</option>)}
        </select></label>
        <label>Opens at<input className={field} type="time" step="1" required value={form.opensAt}
          onChange={e => change('opensAt', e.target.value)} /></label>
        <label>Closes at<input className={field} type="time" step="1" required value={form.closesAt}
          onChange={e => change('closesAt', e.target.value)} /></label>
        <label>Effective from<input className={field} type="date" required value={form.effectiveFrom}
          onChange={e => change('effectiveFrom', e.target.value)} /></label>
        <label>Effective until (optional)<input className={field} type="date" min={form.effectiveFrom}
          value={form.effectiveUntil ?? ''} onChange={e => change('effectiveUntil', e.target.value || null)} /></label>
        <label className="sm:col-span-2">Reason<textarea className={field} required minLength={3} maxLength={500}
          value={form.reason} onChange={e => change('reason', e.target.value)} /></label>
        <button type="submit" className="rounded-xl bg-emerald-700 text-white p-2 font-bold">{busy ? 'Saving…' : selected ? 'Replace policy' : 'Create policy'}</button>
        {selected && <button type="button" className={field} onClick={() => { setSelected(null); setForm(blank()); }}>Cancel replacement</button>}
      </fieldset>
    </form>
  </section>;
}
