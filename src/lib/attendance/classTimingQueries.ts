import type { BackendOpResult, Language } from '../../types.ts';
import { supabase, isSupabaseConfigured } from '../supabase.ts';
import { isValidUuid } from './attendanceParsers.ts';
import {
  classifyClassTimingError,
  formatClassTimingWindowDisplay,
  formatShortClockTime,
  parseClassSessionTimingPayload,
} from './classTimingFormatting.ts';
import { isValidIsoDate } from './dateUtils.ts';

export type ClassSessionTimingDelta = 0 | 15 | 60;

export interface ClassSessionTiming {
  classId: string;
  schoolDate: string;
  timezone: string;
  hasBaseSchedule: boolean;
  hasOverride: boolean;
  baseOpensAt: string | null;
  baseClosesAt: string | null;
  opensAt: string | null;
  closesAt: string | null;
  deltaMinutesTotal: number;
  version: number;
}

export interface AdjustClassSessionTimingParams {
  classId: string;
  deltaMinutes: ClassSessionTimingDelta;
  expectedVersion: number;
  requestId: string;
  schoolDate?: string;
  reason?: string | null;
  language?: Language;
}

export interface ClassTimingRpcClient {
  rpc: (
    fn: string,
    args?: Record<string, unknown>,
  ) => Promise<{ data: unknown; error: unknown }>;
}

export interface FormattedClassTimingWindow {
  tunisWindow: string;
  deviceWindow: string | null;
  deviceTimeZone: string;
  isDifferentTimezone: boolean;
  baseTunisWindow: string | null;
}

export {
  classifyClassTimingError,
  formatClassTimingWindowDisplay,
  formatShortClockTime,
  parseClassSessionTimingPayload,
};

const MAX_TIMING_REASON_LENGTH = 500;

function resolveRpcClient(clientOverride?: ClassTimingRpcClient): ClassTimingRpcClient | null {
  if (clientOverride) return clientOverride;
  if (!isSupabaseConfigured || !supabase) return null;
  return supabase as unknown as ClassTimingRpcClient;
}

export async function fetchClassSessionTiming(
  classId: string,
  schoolDate?: string,
  options?: { language?: Language; client?: ClassTimingRpcClient },
): Promise<BackendOpResult<ClassSessionTiming>> {
  const lang = options?.language ?? 'en';
  if (!isValidUuid(classId)) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_input',
      errorMessage: 'Valid class identifier is required.',
    };
  }
  if (schoolDate !== undefined && !isValidIsoDate(schoolDate)) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_input',
      errorMessage: 'Valid school date (YYYY-MM-DD) is required.',
    };
  }

  const client = resolveRpcClient(options?.client);
  if (!client) {
    return {
      ok: false,
      status: 'BLOCKED_BACKEND',
      errorCode: 'backend_unavailable',
      errorMessage: 'Class session timing backend service is unavailable.',
    };
  }

  try {
    const args: { p_class_id: string; p_school_date?: string } = { p_class_id: classId };
    if (schoolDate) args.p_school_date = schoolDate;

    const { data, error } = await client.rpc('get_class_session_timing', args);
    if (error) {
      return { ok: false, ...classifyClassTimingError(error, lang) };
    }
    return parseClassSessionTimingPayload(data, classId);
  } catch (err) {
    return { ok: false, ...classifyClassTimingError(err, lang) };
  }
}

export async function adjustClassSessionTiming(
  params: AdjustClassSessionTimingParams,
  clientOverride?: ClassTimingRpcClient,
): Promise<BackendOpResult<ClassSessionTiming>> {
  const lang = params.language ?? 'en';
  if (
    !isValidUuid(params.classId) ||
    !isValidUuid(params.requestId) ||
    typeof params.expectedVersion !== 'number' ||
    !Number.isInteger(params.expectedVersion) ||
    params.expectedVersion < 0
  ) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_input',
      errorMessage: 'Valid class, request identifier, and version are required.',
    };
  }

  if (params.deltaMinutes !== 0 && params.deltaMinutes !== 15 && params.deltaMinutes !== 60) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_delta',
      errorMessage: 'Timing delta must be +15m, +1h, or reset (0).',
    };
  }

  if (params.schoolDate !== undefined && !isValidIsoDate(params.schoolDate)) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_input',
      errorMessage: 'Valid school date (YYYY-MM-DD) is required.',
    };
  }

  const trimmedReason = params.reason?.trim() || undefined;
  if (trimmedReason && trimmedReason.length > MAX_TIMING_REASON_LENGTH) {
    return {
      ok: false,
      status: 'ERROR',
      errorCode: 'invalid_timing_input',
      errorMessage: `Timing reason exceeds maximum length of ${MAX_TIMING_REASON_LENGTH} characters.`,
    };
  }

  const client = resolveRpcClient(clientOverride);
  if (!client) {
    return {
      ok: false,
      status: 'BLOCKED_BACKEND',
      errorCode: 'backend_unavailable',
      errorMessage: 'Class session timing backend service is unavailable.',
    };
  }

  try {
    const args: {
      p_class_id: string;
      p_delta_minutes: number;
      p_expected_version: number;
      p_request_id: string;
      p_school_date?: string;
      p_reason?: string;
    } = {
      p_class_id: params.classId,
      p_delta_minutes: params.deltaMinutes,
      p_expected_version: params.expectedVersion,
      p_request_id: params.requestId,
    };
    if (params.schoolDate) args.p_school_date = params.schoolDate;
    if (trimmedReason) args.p_reason = trimmedReason;

    const { data, error } = await client.rpc('adjust_class_session_timing', args);
    if (error) {
      return { ok: false, ...classifyClassTimingError(error, lang) };
    }
    return parseClassSessionTimingPayload(data, params.classId);
  } catch (err) {
    return { ok: false, ...classifyClassTimingError(err, lang) };
  }
}
