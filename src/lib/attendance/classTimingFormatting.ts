import type { BackendOpResult, BackendOpStatus, Language } from '../../types.ts';
import { extractSupabaseErrorParts } from './attendanceLogicErrors.ts';
import { isNonEmptyString, isPlainObject, isValidUuid } from './attendanceParsers.ts';
import { isValidIsoDate, TUNIS_TIMEZONE } from './dateUtils.ts';
import type { ClassSessionTiming, FormattedClassTimingWindow } from './classTimingQueries.ts';

const pickMsg = (msgs: Record<Language, string>, lang: Language): string => msgs[lang] ?? msgs.en;

const TIME_VALUE_RE = /^([01]\d|2[0-3]):([0-5]\d)(?::([0-5]\d)(?:\.\d+)?)?$/;

function parseOptionalClockTime(value: unknown): { ok: true; value: string | null } | { ok: false } {
  if (value === null || value === undefined) return { ok: true, value: null };
  if (typeof value === 'string' && TIME_VALUE_RE.test(value.trim())) return { ok: true, value: value.trim() };
  return { ok: false };
}

export function formatShortClockTime(timeValue: string | null | undefined): string {
  if (!timeValue) return '—';
  const match = TIME_VALUE_RE.exec(timeValue.trim());
  return match ? `${match[1]}:${match[2]}` : timeValue;
}

function tunisWallClockToDate(schoolDate: string, clockTime: string): Date | null {
  if (!isValidIsoDate(schoolDate)) return null;
  const match = TIME_VALUE_RE.exec(clockTime.trim());
  if (!match) return null;

  const [y, m, d] = schoolDate.split('-').map(Number);
  const utcGuess = Date.UTC(y, m - 1, d, Number(match[1]), Number(match[2]), match[3] ? Number(match[3]) : 0);
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: TUNIS_TIMEZONE,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hourCycle: 'h23',
    }).formatToParts(new Date(utcGuess));
    const readPart = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? '0');
    const tzAsUtc = Date.UTC(
      readPart('year'),
      readPart('month') - 1,
      readPart('day'),
      readPart('hour') % 24,
      readPart('minute'),
      readPart('second'),
    );
    return new Date(utcGuess - (tzAsUtc - utcGuess));
  } catch {
    return new Date(utcGuess - 3_600_000);
  }
}

export function formatClassTimingWindowDisplay(
  timing: ClassSessionTiming,
  options?: { deviceTimeZone?: string; locale?: string },
): FormattedClassTimingWindow {
  const tunisWindow =
    timing.opensAt && timing.closesAt
      ? `${formatShortClockTime(timing.opensAt)} – ${formatShortClockTime(timing.closesAt)}`
      : '—';
  const baseTunisWindow =
    timing.baseOpensAt && timing.baseClosesAt
      ? `${formatShortClockTime(timing.baseOpensAt)} – ${formatShortClockTime(timing.baseClosesAt)}`
      : null;

  let resolvedDeviceTz = options?.deviceTimeZone;
  if (!resolvedDeviceTz) {
    try {
      resolvedDeviceTz = Intl.DateTimeFormat().resolvedOptions().timeZone || TUNIS_TIMEZONE;
    } catch {
      resolvedDeviceTz = TUNIS_TIMEZONE;
    }
  }

  const isDifferentTimezone = Boolean(resolvedDeviceTz && resolvedDeviceTz !== TUNIS_TIMEZONE);
  if (!isDifferentTimezone || !timing.opensAt || !timing.closesAt) {
    return {
      tunisWindow,
      deviceWindow: null,
      deviceTimeZone: resolvedDeviceTz || TUNIS_TIMEZONE,
      isDifferentTimezone,
      baseTunisWindow,
    };
  }

  const openInstant = tunisWallClockToDate(timing.schoolDate, timing.opensAt);
  const closeInstant = tunisWallClockToDate(timing.schoolDate, timing.closesAt);
  if (!openInstant || !closeInstant) {
    return { tunisWindow, deviceWindow: null, deviceTimeZone: resolvedDeviceTz, isDifferentTimezone, baseTunisWindow };
  }

  try {
    const timeFmt = new Intl.DateTimeFormat(options?.locale || 'en-GB', {
      timeZone: resolvedDeviceTz,
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
    });
    const dateFmt = new Intl.DateTimeFormat('en-CA', {
      timeZone: resolvedDeviceTz,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    });
    const localOpenDate = dateFmt.format(openInstant);
    const dayOffsetSuffix = localOpenDate !== timing.schoolDate ? ` (${localOpenDate})` : '';
    return {
      tunisWindow,
      deviceWindow: `${timeFmt.format(openInstant)} – ${timeFmt.format(closeInstant)}${dayOffsetSuffix}`,
      deviceTimeZone: resolvedDeviceTz,
      isDifferentTimezone: true,
      baseTunisWindow,
    };
  } catch {
    return { tunisWindow, deviceWindow: null, deviceTimeZone: resolvedDeviceTz, isDifferentTimezone: false, baseTunisWindow };
  }
}

export function parseClassSessionTimingPayload(
  data: unknown,
  expectedClassId: string,
): BackendOpResult<ClassSessionTiming> {
  if (!isPlainObject(data)) {
    return { ok: false, status: 'ERROR', errorCode: 'malformed_rpc_payload', errorMessage: 'Class session timing payload is invalid.' };
  }
  const baseOpens = parseOptionalClockTime(data.baseOpensAt);
  const baseCloses = parseOptionalClockTime(data.baseClosesAt);
  const opens = parseOptionalClockTime(data.opensAt);
  const closes = parseOptionalClockTime(data.closesAt);

  if (
    !isValidUuid(data.classId) ||
    data.classId !== expectedClassId ||
    !isValidIsoDate(data.schoolDate) ||
    !isNonEmptyString(data.timezone) ||
    typeof data.hasBaseSchedule !== 'boolean' ||
    typeof data.hasOverride !== 'boolean' ||
    !baseOpens.ok ||
    !baseCloses.ok ||
    !opens.ok ||
    !closes.ok ||
    typeof data.deltaMinutesTotal !== 'number' ||
    !Number.isInteger(data.deltaMinutesTotal) ||
    data.deltaMinutesTotal < 0 ||
    typeof data.version !== 'number' ||
    !Number.isInteger(data.version) ||
    data.version < 0
  ) {
    return { ok: false, status: 'ERROR', errorCode: 'malformed_rpc_payload', errorMessage: 'Class session timing payload metadata is malformed.' };
  }

  return {
    ok: true,
    status: 'READY',
    data: {
      classId: data.classId,
      schoolDate: data.schoolDate,
      timezone: data.timezone.trim(),
      hasBaseSchedule: data.hasBaseSchedule,
      hasOverride: data.hasOverride,
      baseOpensAt: baseOpens.value,
      baseClosesAt: baseCloses.value,
      opensAt: opens.value,
      closesAt: closes.value,
      deltaMinutesTotal: data.deltaMinutesTotal,
      version: data.version,
    },
  };
}

export function classifyClassTimingError(
  error: unknown,
  language: Language = 'en',
): { status: BackendOpStatus; errorCode: string; errorMessage: string } {
  const { code, message } = extractSupabaseErrorParts(error);
  const lowerMsg = message.toLowerCase();

  if (
    code === '42P01' ||
    code === '42883' ||
    code === 'PGRST202' ||
    lowerMsg.includes('does not exist') ||
    lowerMsg.includes('could not find the function') ||
    lowerMsg.includes('relation "')
  ) {
    return {
      status: 'BLOCKED_BACKEND',
      errorCode: 'backend_unavailable',
      errorMessage: pickMsg({
        ar: 'خدمة ضبط أوقات الخروج غير متوفرة حالياً على الخادم.',
        fr: 'Le service de réglage des horaires de sortie est indisponible sur le serveur.',
        en: 'Class session timing service is not deployed on the backend yet.',
        es: 'El servicio de horarios de salida aún no está disponible en el servidor.',
        de: 'Der Dienst für Sitzungszeiten ist auf dem Server noch nicht verfügbar.',
        pt: 'O serviço de horários da sessão ainda não está disponível no servidor.',
      }, language),
    };
  }

  if (
    code === '42501' ||
    code === 'PGRST301' ||
    lowerMsg.includes('timing_authority_required') ||
    lowerMsg.includes('actor_unauthenticated') ||
    lowerMsg.includes('actor_not_approved') ||
    lowerMsg.includes('jwt expired') ||
    lowerMsg.includes('permission') ||
    lowerMsg.includes('unauthorized') ||
    lowerMsg.includes('forbidden')
  ) {
    return {
      status: 'UNAUTHORIZED',
      errorCode: 'timing_authority_required',
      errorMessage: pickMsg({
        ar: 'ليس لديك صلاحية إدارة توقيت هذا القسم.',
        fr: 'Vous n’êtes pas autorisé à gérer l’horaire de cette classe.',
        en: 'You do not have permission to manage session timing for this class.',
        es: 'No tiene permiso para gestionar el horario de esta clase.',
        de: 'Sie haben keine Berechtigung, die Zeiten dieser Klasse zu verwalten.',
        pt: 'Não tem permissão para gerir o horário desta turma.',
      }, language),
    };
  }

  if (lowerMsg.includes('version_conflict')) {
    return {
      status: 'ERROR',
      errorCode: 'version_conflict',
      errorMessage: pickMsg({
        ar: 'تغير توقيت القسم في جلسة أخرى. تم تحديث البيانات من الخادم.',
        fr: 'L’horaire a été modifié ailleurs. Actualisation depuis le serveur effectuée.',
        en: 'Session timing was updated elsewhere. Reloaded latest server timing.',
        es: 'El horario cambió en otra sesión. Se ha recargado la última versión.',
        de: 'Die Sitzungszeit wurde anderweitig geändert. Aktueller Stand geladen.',
        pt: 'O horário foi atualizado noutra sessão. Última versão carregada.',
      }, language),
    };
  }

  if (lowerMsg.includes('same_day_timing_required')) {
    return {
      status: 'ERROR',
      errorCode: 'same_day_timing_required',
      errorMessage: pickMsg({
        ar: 'يمكن تعديل توقيت الحصة لليوم الدراسي الحالي فقط (بتوقيت تونس).',
        fr: 'L’ajustement d’horaire n’est autorisé que pour la journée scolaire en cours (Africa/Tunis).',
        en: 'Session timing adjustments are only permitted for today’s school date (Africa/Tunis).',
        es: 'Los ajustes de horario solo se permiten para la fecha escolar de hoy (Africa/Tunis).',
        de: 'Zeitanpassungen sind nur für das heutige Schuldatum (Africa/Tunis) erlaubt.',
        pt: 'Os ajustes de horário só são permitidos para a data escolar de hoje (Africa/Tunis).',
      }, language),
    };
  }

  if (lowerMsg.includes('schedule_window_max_reached')) {
    return {
      status: 'ERROR',
      errorCode: 'schedule_window_max_reached',
      errorMessage: pickMsg({
        ar: 'بلغت نافذة الخروج الحد الأقصى لليوم (23:59 بتوقيت تونس).',
        fr: 'La fenêtre de sortie a atteint la limite maximale du jour (23:59 Africa/Tunis).',
        en: 'Pickup window has reached the maximum daily limit (23:59 Africa/Tunis).',
        es: 'La ventana de salida alcanzó el límite diario máximo (23:59 Africa/Tunis).',
        de: 'Das Abholfenster hat das Tagesmaximum erreicht (23:59 Africa/Tunis).',
        pt: 'A janela de recolha atingiu o limite máximo diário (23:59 Africa/Tunis).',
      }, language),
    };
  }

  if (lowerMsg.includes('schedule_unavailable')) {
    return {
      status: 'ERROR',
      errorCode: 'schedule_unavailable',
      errorMessage: pickMsg({
        ar: 'لا يوجد جدول خروج مفعّل لهذا القسم اليوم (أو المدرسة في عطلة/إغلاق).',
        fr: 'Aucun horaire de sortie actif pour cette classe aujourd’hui (ou établissement fermé).',
        en: 'No active dismissal schedule is configured for this class today.',
        es: 'No hay un horario de salida activo para esta clase hoy.',
        de: 'Für diese Klasse ist heute kein Abholplan hinterlegt.',
        pt: 'Não existe horário de saída ativo configurado para esta turma hoje.',
      }, language),
    };
  }

  if (lowerMsg.includes('idempotency_payload_mismatch')) {
    return {
      status: 'ERROR',
      errorCode: 'idempotency_payload_mismatch',
      errorMessage: pickMsg({
        ar: 'تعارض في معرف الطلب. يرجى تحديث الصفحة والمحاولة مجدداً.',
        fr: 'Conflit d’identifiant de requête. Veuillez actualiser et réessayer.',
        en: 'Request identifier conflict with a different timing payload. Please refresh and retry.',
        es: 'Conflicto de identificador de solicitud. Actualice e intente de nuevo.',
        de: 'Anfrage-ID-Konflikt mit abweichenden Daten. Bitte neu laden.',
        pt: 'Conflito de identificador de pedido. Atualize e tente novamente.',
      }, language),
    };
  }

  if (lowerMsg.includes('invalid_timing_delta')) {
    return { status: 'ERROR', errorCode: 'invalid_timing_delta', errorMessage: 'Timing delta must be +15m, +1h, or reset (0).' };
  }
  if (lowerMsg.includes('invalid_request_id')) {
    return { status: 'ERROR', errorCode: 'invalid_request_id', errorMessage: 'A valid request identifier is required.' };
  }
  return { status: 'ERROR', errorCode: code || 'class_timing_error', errorMessage: message };
}
