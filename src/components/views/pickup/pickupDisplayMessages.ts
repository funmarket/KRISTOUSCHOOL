import { formatAttendanceTimestamp } from '../../../lib/attendance/dateUtils.ts';
import { pickText } from '../../../i18n/homepages.ts';
import type {
  EarlyDepartureStatus,
  PickupNotificationDeliveryStatus,
  PickupPresentationState,
  PickupReasonCode,
  PickupWindowStatus,
} from '../../../lib/domains/pickup.ts';
import type { Language } from '../../../types.ts';
import type { TranslationKey } from '../../../i18n/translations.ts';

export function getPickupBadgeMeta(
  state: PickupPresentationState,
  t: (key: TranslationKey) => string,
) {
  const map: Record<PickupPresentationState, { key: TranslationKey; cls: string }> = {
    WAITING: { key: 'waiting', cls: 'bg-blue-50 text-blue-800 dark:bg-blue-950/60 dark:text-blue-300' },
    PARENT_ARRIVED: { key: 'parentArrived', cls: 'bg-amber-100 text-amber-900 dark:bg-amber-950/60 dark:text-amber-300' },
    RELEASED: { key: 'released', cls: 'bg-emerald-100 text-emerald-800 dark:bg-emerald-950/60 dark:text-emerald-300' },
    CANCELLED: { key: 'pickupStateIneligible', cls: 'bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300' },
    PENDING_RETRY: { key: 'pickupStatePendingRetry', cls: 'bg-indigo-100 text-indigo-800 dark:bg-indigo-950/60 dark:text-indigo-300' },
    CONFLICT: { key: 'pickupStateConflict', cls: 'bg-orange-100 text-orange-900 dark:bg-orange-950/60 dark:text-orange-300' },
    DENIED: { key: 'pickupStateDenied', cls: 'bg-red-100 text-red-800 dark:bg-red-950/60 dark:text-red-300' },
    INELIGIBLE: { key: 'pickupStateIneligible', cls: 'bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300' },
    CLOSED_WINDOW: { key: 'pickupStateClosedWindow', cls: 'bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300' },
    UNKNOWN: { key: 'pickupStateUnknown', cls: 'bg-amber-100 text-amber-900 dark:bg-amber-950/60 dark:text-amber-300' },
    UNAVAILABLE: { key: 'pickupStateUnavailable', cls: 'bg-amber-100 text-amber-900 dark:bg-amber-950/60 dark:text-amber-300' },
  };
  const m = map[state] ?? map.UNAVAILABLE;
  return { label: t(m.key), toneClass: m.cls };
}

export function getEarlyDepartureBadgeMeta(
  status: EarlyDepartureStatus,
  t: (key: TranslationKey) => string,
) {
  const map: Record<EarlyDepartureStatus, { key: TranslationKey; cls: string }> = {
    PENDING: { key: 'pickupEarlyStatusPending', cls: 'bg-amber-100 text-amber-900 dark:bg-amber-950/60 dark:text-amber-300' },
    APPROVED: { key: 'pickupEarlyStatusApproved', cls: 'bg-blue-100 text-blue-900 dark:bg-blue-950/60 dark:text-blue-300' },
    REJECTED: { key: 'pickupEarlyStatusRejected', cls: 'bg-red-100 text-red-800 dark:bg-red-950/60 dark:text-red-300' },
    CANCELLED: { key: 'pickupEarlyStatusCancelled', cls: 'bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300' },
    COMPLETED: { key: 'pickupEarlyStatusCompleted', cls: 'bg-emerald-100 text-emerald-800 dark:bg-emerald-950/60 dark:text-emerald-300' },
  };
  const m = map[status] ?? map.PENDING;
  return { label: t(m.key), toneClass: m.cls };
}

export function getPickupDeliveryBadgeMeta(
  status: PickupNotificationDeliveryStatus,
  t: (key: TranslationKey) => string,
) {
  if (status === 'QUEUED') {
    return { label: t('pickupDeliveryQueued'), cls: 'bg-indigo-50 text-indigo-800 dark:bg-indigo-950/60 dark:text-indigo-300' };
  }
  if (status === 'RETRYING') {
    return { label: t('pickupDeliveryRetrying'), cls: 'bg-indigo-100 text-indigo-900 dark:bg-indigo-950/70 dark:text-indigo-200' };
  }
  if (status === 'DELIVERED') {
    return { label: t('pickupDeliveryDelivered'), cls: 'bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300' };
  }
  if (status === 'UNAVAILABLE') {
    return { label: t('pickupDeliveryUnavailable'), cls: 'bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300' };
  }
  return null;
}

export function resolvePickupWindowStatusLabel(
  status: PickupWindowStatus,
  t: (key: TranslationKey) => string,
): string {
  switch (status) {
    case 'OPEN':
      return t('pickupWindowOpen');
    case 'NOT_STARTED':
      return t('pickupWindowNotStarted');
    case 'CLOSED':
      return t('pickupWindowClosedLabel');
    case 'NO_WINDOW_CONFIGURED':
    case 'UNAVAILABLE':
    default:
      return t('pickupWindowUnavailable');
  }
}

const ATTENDANCE_PENDING_CODES = new Set<PickupReasonCode>([
  'register_missing',
  'register_not_submitted',
  'attendance_mark_missing',
  'attendance_mark_unknown',
  'attendance_entry_missing_or_conflicting',
  'conflicting_registers',
  'conflicting_effective_memberships',
  'responsible_teacher_unavailable',
  'attendance_unavailable',
]);

export function resolvePickupReasonText(
  code: PickupReasonCode | null | undefined,
  t: (key: TranslationKey) => string,
  fallback?: string | null,
): string {
  if (!code) return fallback || t('pickupStateUnavailable');
  if (code === 'attendance_absent') return t('pickupEligibilityAbsent');
  if (code === 'attendance_excused') return t('pickupEligibilityExcused');
  if (code === 'attendance_ineligible') return t('pickupStateIneligible');
  if (ATTENDANCE_PENDING_CODES.has(code)) return t('pickupEligibilityAttendancePending');
  if (code === 'outside_dismissal_window' || code === 'window_closed') return t('pickupWindowClosedLabel');
  if (code === 'window_not_started') return t('pickupWindowNotStarted');
  if (code === 'schedule_unavailable') return t('pickupScheduleUnavailableNotice');
  if (code === 'idempotency_conflict') return t('pickupReasonIdempotencyConflict');
  if (code === 'arrival_required') return t('pickupReasonArrivalRequired');
  if (code === 'version_conflict' || code === 'already_arrived' || code === 'already_released') {
    return t('pickupStateConflict');
  }
  if (code === 'attestation_required' || code === 'handoff_attestation_required') {
    return t('pickupReasonAttestationRequired');
  }
  if (code === 'collector_invalid') return t('pickupReasonCollectorInvalid');
  if (
    code === 'pickup_release_authority_required' ||
    code === 'pickup_provision_authority_required' ||
    code === 'pickup_app_admin_required'
  ) {
    return t('pickupReasonReleaseAuthorityRequired');
  }
  if (code === 'pickup_release_authority_revoked' || code === 'release_authority_revoked') {
    return t('pickupReleaseRevokedNotice');
  }
  if (code === 'release_authority_target_ineligible' || code === 'invalid_pickup_authority_request') {
    return t('pickupReasonAuthorityRequestInvalid');
  }
  if (code === 'pickup_release_authority_already_revoked' || code === 'pickup_release_authority_not_revoked') {
    return t('pickupReasonAuthorityStateConflict');
  }
  if (code === 'early_departure_already_open') return t('pickupEarlyReasonAlreadyOpen');
  if (code === 'early_departure_terminal') return t('pickupEarlyReasonTerminal');
  if (code === 'early_departure_not_approved') return t('pickupEarlyReasonNotApproved');
  if (code === 'early_departure_not_found') return t('pickupEarlyReasonNotFound');
  if (code === 'cycle_date_mismatch') return t('pickupEarlyReasonDateMismatch');
  if (
    code === 'actor_not_authorized' ||
    code === 'collector_not_authorized' ||
    code === 'collector_revoked' ||
    code === 'pickup_cycle_not_found' ||
    code === 'pickup_receipt_unavailable' ||
    code === 'invalid_pickup_request'
  ) {
    return t('pickupStateDenied');
  }
  if (code === 'unknown_outcome_verify_required') return t('pickupUnknownOutcomeHint');
  if (code === 'pickup_backend_unavailable') return t('pickupStateUnavailable');
  return fallback || t('pickupStateUnavailable');
}

export function formatTunisPickupTime(
  isoTimestamp: string | null | undefined,
  language: Language,
): string {
  return formatAttendanceTimestamp(isoTimestamp, language);
}

export function resolvePickupStaffQueueEmptyCopy(params: {
  scheduleUnavailable: boolean;
  isFilteredEmpty: boolean;
  totalScopedCount: number;
  language: Language;
  t: (key: TranslationKey) => string;
}): { title: string; body: string } {
  const { scheduleUnavailable, isFilteredEmpty, totalScopedCount, language, t } = params;
  if (scheduleUnavailable) {
    return {
      title: pickText(
        {
          ar: 'لا يوجد جدول خروج مفعّل لهذا اليوم',
          fr: 'Aucun horaire de sortie configuré pour aujourd’hui',
          en: 'No dismissal schedule configured for today',
          es: 'No hay horario de salida configurado para hoy',
          de: 'Für heute ist kein Abholplan konfiguriert',
          pt: 'Não existe horário de saída configurado para hoje',
        },
        language,
      ),
      body: t('pickupScheduleUnavailableNotice'),
    };
  }
  if (isFilteredEmpty) {
    return {
      title: pickText(
        {
          ar: 'لا يوجد تلاميذ مطابقون للتصفية المحددة',
          fr: 'Aucun élève ne correspond au filtre sélectionné',
          en: 'No pupils match the selected status filter',
          es: 'Ningún alumno coincide con el filtro seleccionado',
          de: 'Keine Schüler entsprechen dem ausgewählten Statusfilter',
          pt: 'Nenhum aluno corresponde ao filtro selecionado',
        },
        language,
      ),
      body: pickText(
        {
          ar: `يوجد ${totalScopedCount} تلميذ(اً) في قائمة اليوم. اختر «الكل» لعرض جميع الحالات.`,
          fr: `${totalScopedCount} élève(s) présent(s) dans la file du jour. Sélectionnez « Tout voir » pour tout afficher.`,
          en: `${totalScopedCount} pupil(s) are active in today’s queue. Switch back to All to inspect every status.`,
          es: `${totalScopedCount} alumno(s) en la cola de hoy. Cambie a Todos para ver cada estado.`,
          de: `${totalScopedCount} Schüler sind heute in der Warteschlange aktiv. Wählen Sie Alle, um alle Status zu sehen.`,
          pt: `${totalScopedCount} aluno(s) ativos na fila de hoje. Mude para Tudo para ver todos os estados.`,
        },
        language,
      ),
    };
  }
  return {
    title: pickText(
      {
        ar: 'قائمة الاستلام متزامنة مع الخادم وفارغة حالياً',
        fr: 'File de sortie synchronisée et actuellement vide',
        en: 'Today’s pickup queue is synced and currently empty',
        es: 'La cola de recogida de hoy está sincronizada y vacía',
        de: 'Die heutige Abholwarteschlange ist synchronisiert und derzeit leer',
        pt: 'A fila de recolha de hoje está sincronizada e atualmente vazia',
      },
      language,
    ),
    body: pickText(
      {
        ar: 'يتم إدراج التلاميذ الحاضرين والمتأخرين تلقائياً فور اعتماد سجل الحضور اليومي، أو يمكن للإدارة فتح دورات اليوم بعد ضبط جدول الخروج.',
        fr: 'Les élèves marqués présents ou en retard apparaissent automatiquement dès la soumission du registre de présence, ou la direction peut ouvrir les cycles après configuration de l’horaire.',
        en: 'Present and late pupils appear here automatically once homeroom attendance is submitted, or administration can open today’s pickup cycles once a dismissal schedule is configured.',
        es: 'Los alumnos presentes o con retraso aparecen automáticamente al enviar la asistencia diaria, o administración puede abrir los ciclos del día tras configurar el horario.',
        de: 'Anwesende und verspätete Schüler erscheinen hier automatisch nach Einreichen des Tagesregisters, oder die Verwaltung öffnet die Zyklen nach Einrichtung des Abholplans.',
        pt: 'Os alunos presentes e atrasados surgem aqui automaticamente assim que o registo diário é submetido, ou a administração pode abrir os ciclos após configurar o horário.',
      },
      language,
    ),
  };
}

export function resolvePickupStaffQueueNonReadyCopy(language: Language): {
  title: string;
  body: string;
} {
  return {
    title: pickText(
      {
        ar: 'لوحة الاستلام الفوري في انتظار تفعيل خدمة الخادم (Supabase Pickup Queue).',
        fr: 'File d’attente de sortie en attente d’activation du service serveur (Supabase Pickup Queue).',
        en: 'Real-time pickup queue is awaiting the server-verified Supabase pickup contract.',
        es: 'La cola de recogida en tiempo real espera la activación del contrato de recogida verificado en Supabase.',
        de: 'Die Echtzeit-Abholwarteschlange wartet auf die Freischaltung des servergeprüften Supabase-Abholvertrags.',
        pt: 'A fila de recolha em tempo real aguarda a ativação do contrato de recolha verificado no Supabase.',
      },
      language,
    ),
    body: pickText(
      {
        ar: 'لا يتم عرض أي سجلات تلاميذ تجريبية أو أزرار تسليم غير متصلة بالخادم. عند تفعيل العقد الخلفي، سيظهر هنا فقط التلاميذ الفعليون مع التحقق الإلزامي من هوية المستلم المخول وصلاحية الموظف قبل الانتقال الذري إلى حالة RELEASED.',
        fr: 'Aucun élève fictif ni bouton de remise non connecté au serveur n’est affiché. Dès le déploiement backend, seuls les élèves réels et les personnes autorisées vérifiées apparaîtront ici.',
        en: 'No mock student records or unverified release buttons are displayed in authenticated mode. Once the backend contract is deployed, only verified student pickup events and atomic staff release transitions will appear here.',
        es: 'No se muestran alumnos ficticios ni botones de entrega sin conexión al servidor. Una vez desplegado el contrato backend, aquí solo aparecerán eventos de recogida verificados y entregas atómicas del personal.',
        de: 'Im authentifizierten Modus werden keine fiktiven Schülerdatensätze oder ungeprüften Freigabe-Schaltflächen angezeigt. Nach Bereitstellung des Backends erscheinen hier nur verifizierte Abholereignisse.',
        pt: 'Não são apresentados registos fictícios de alunos nem botões de entrega não verificados. Após a implantação no servidor, apenas surgirão aqui eventos de recolha verificados e entregas atómicas.',
      },
      language,
    ),
  };
}
