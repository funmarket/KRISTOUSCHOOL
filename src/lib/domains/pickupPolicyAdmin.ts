import { supabase } from '../supabase.ts';
import { invokeTelegramPrivateOperation } from '../telegramPrivateOperations.ts';
import { UUID_RE, ISO_DATE_RE } from './pickupTransportErrors.ts';

export interface PickupDismissalPolicy {
  id: string; classId: string | null; className: string | null;
  weekday: number; opensAt: string; closesAt: string;
  effectiveFrom: string; effectiveUntil: string | null;
  revision: number; reason: string | null; createdAt: string;
}
export interface PickupPolicyInput {
  classId: string | null; weekday: number; opensAt: string; closesAt: string;
  effectiveFrom: string; effectiveUntil: string | null; reason: string;
}
export interface PickupPolicyReceipt {
  policyId: string; revision: number; timezone: 'Africa/Tunis';
  effectiveFrom: string; effectiveUntil: string | null;
}
type Client = NonNullable<typeof supabase>;
function requireSupabaseClient(): Client {
  if (!supabase) throw new Error('pickup_backend_unavailable');
  return supabase;
}
type Row = Record<string, unknown>;
const isObject = (v: unknown): v is Row => Boolean(v && typeof v === 'object' && !Array.isArray(v));
const isId = (v: unknown): v is string => typeof v === 'string' && UUID_RE.test(v);
const isDate = (v: unknown): v is string => {
  if (typeof v !== 'string' || !ISO_DATE_RE.test(v)) return false;
  const date = new Date(v + 'T00:00:00Z');
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === v;
};
const isTime = (v: unknown): v is string => typeof v === 'string' && /^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d{1,6})?)?$/.test(v);
const seconds = (v: string) => v.split(':').reduce((a, b) => a * 60 + Number(b), 0) * (v.length === 5 ? 60 : 1);
const isDay = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v) && v >= 0 && v <= 6;
const isRevision = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v) && v > 0;
const validWindow = (open: unknown, close: unknown) => isTime(open) && isTime(close) && seconds(close) > seconds(open);
const validDates = (from: unknown, until: unknown) => isDate(from) && (until === null || (isDate(until) && until >= from));

export function parsePickupDismissalPolicies(data: unknown): PickupDismissalPolicy[] {
  if (!Array.isArray(data)) throw new Error('invalid_dismissal_policy_response');
  return data.map((r: unknown) => {
    if (!isObject(r) || !isId(r.id) || !(r.classId === null || isId(r.classId)) ||
        !(r.classId === null ? r.className === null : typeof r.className === 'string' && r.className.trim()) ||
        !isDay(r.weekday) || !validWindow(r.opensAt, r.closesAt) ||
        !validDates(r.effectiveFrom, r.effectiveUntil) || !isRevision(r.revision) ||
        !(r.reason === null || typeof r.reason === 'string') ||
        typeof r.createdAt !== 'string' || !Number.isFinite(Date.parse(r.createdAt))) {
      throw new Error('invalid_dismissal_policy_response');
    }
    return r as unknown as PickupDismissalPolicy;
  });
}

export async function fetchPickupDismissalPolicies(includeExpired = false, client: Client = requireSupabaseClient()) {
  const remote = await invokeTelegramPrivateOperation<unknown>(
    'pickup.dismissalPolicies', { includeExpired }, client,
  );
  if (remote.handled) return parsePickupDismissalPolicies(remote.data);
  const { data, error } = await client.rpc('list_pickup_dismissal_policies', { p_include_expired: includeExpired });
  if (error) throw new Error(error.message);
  return parsePickupDismissalPolicies(data);
}

export async function fetchActivePickupClasses(client: Client = requireSupabaseClient()): Promise<{id: string; name: string}[]> {
  const remote = await invokeTelegramPrivateOperation<unknown>('pickup.activeClasses', {}, client);
  if (remote.handled) {
    if (!Array.isArray(remote.data)) {
      throw new Error('invalid_pickup_classes_response');
    }
    const classes = remote.data.map((value) => isObject(value)
      ? { id: value.id, name: value.name }
      : { id: undefined, name: undefined });
    if (classes.some((row) => !isId(row.id) || typeof row.name !== 'string' || !row.name.trim())) {
      throw new Error('invalid_pickup_classes_response');
    }
    return (classes as {id: string; name: string}[]).sort((left, right) => left.name.localeCompare(right.name));
  }
  const { data: years, error: yearError } = await client.from('academic_years').select('id').eq('is_active', true);
  if (yearError) throw new Error(yearError.message);
  if (!years || years.length !== 1 || !isId(years[0].id)) throw new Error('active_academic_year_unavailable');
  const { data, error } = await client.from('school_classes').select('id,name')
    .eq('academic_year_id', years[0].id).eq('is_archived', false).order('name');
  if (error) throw new Error(error.message);
  if (!Array.isArray(data) || data.some(r => !isId(r.id) || typeof r.name !== 'string' || !r.name.trim())) {
    throw new Error('invalid_pickup_classes_response');
  }
  return data;
}

export function pickupPolicyMutationArgs(input: PickupPolicyInput) {
  const reason = input.reason.trim();
  if (!(input.classId === null || isId(input.classId)) || !isDay(input.weekday) ||
      !validWindow(input.opensAt, input.closesAt) || !validDates(input.effectiveFrom, input.effectiveUntil) ||
      reason.length < 3 || reason.length > 500) throw new Error('invalid_dismissal_policy');
  return {
    p_opens_at: input.opensAt, p_closes_at: input.closesAt, p_effective_from: input.effectiveFrom,
    // Generated RPC types represent nullable SQL arguments as strings. Preserve SQL NULL on the wire.
    p_effective_until: input.effectiveUntil as string, p_reason: reason,
  };
}
function parseReceipt(data: unknown): PickupPolicyReceipt {
  if (!isObject(data) || !isId(data.policyId) || !isRevision(data.revision) ||
      data.timezone !== 'Africa/Tunis' || !validDates(data.effectiveFrom, data.effectiveUntil)) {
    throw new Error('invalid_dismissal_policy_receipt');
  }
  return data as unknown as PickupPolicyReceipt;
}
export async function createPickupDismissalPolicy(input: PickupPolicyInput, client: Client = requireSupabaseClient()) {
  const args = pickupPolicyMutationArgs(input);
  const remote = await invokeTelegramPrivateOperation<unknown>('pickup.createDismissalPolicy', {
    classId: input.classId, weekday: input.weekday, opensAt: args.p_opens_at, closesAt: args.p_closes_at,
    effectiveFrom: args.p_effective_from, effectiveUntil: input.effectiveUntil, reason: args.p_reason,
  }, client);
  if (remote.handled) return parseReceipt(remote.data);
  const { data, error } = await client.rpc('create_pickup_dismissal_policy', {
    ...args, p_class_id: input.classId as string, p_weekday: input.weekday,
  });
  if (error) throw new Error(error.message);
  return parseReceipt(data);
}
export async function replacePickupDismissalPolicy(policyId: string, input: PickupPolicyInput, client: Client = requireSupabaseClient()) {
  if (!isId(policyId)) throw new Error('invalid_dismissal_policy');
  const args = pickupPolicyMutationArgs(input);
  const remote = await invokeTelegramPrivateOperation<unknown>('pickup.replaceDismissalPolicy', {
    policyId, opensAt: args.p_opens_at, closesAt: args.p_closes_at,
    effectiveFrom: args.p_effective_from, effectiveUntil: input.effectiveUntil, reason: args.p_reason,
  }, client);
  if (remote.handled) return parseReceipt(remote.data);
  const { data, error } = await client.rpc('replace_pickup_dismissal_policy', {
    ...args, p_policy_id: policyId,
  });
  if (error) throw new Error(error.message);
  return parseReceipt(data);
}
