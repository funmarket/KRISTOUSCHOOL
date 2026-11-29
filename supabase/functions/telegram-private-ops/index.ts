// @ts-ignore Deno npm specifier resolved by the Supabase Edge Runtime.
import postgres from 'npm:postgres@3.4.7';
import { validateInitData } from '../_shared/telegram-init-data.ts';

declare const Deno:
  | {
      env?: { get?(key: string): string | undefined };
      serve?(handler: (request: Request) => Promise<Response> | Response): void;
    }
  | undefined;

type GatewayCode =
  | 'method_not_allowed'
  | 'origin_not_allowed'
  | 'unsupported_media_type'
  | 'request_too_large'
  | 'invalid_request'
  | 'invalid_telegram_auth'
  | 'telegram_auth_expired'
  | 'telegram_identity_conflict'
  | 'telegram_not_linked'
  | 'account_not_approved'
  | 'insufficient_governance_authority'
  | 'manager_delegation_required'
  | 'owner_only_operation'
  | 'target_not_found'
  | 'backend_unavailable'
  | 'active_academic_year_unavailable'
  | 'operation_failed';

class GatewayError extends Error {
  status: number;
  code: GatewayCode;

  constructor(code: GatewayCode, status: number) {
    super(code);
    this.name = 'GatewayError';
    this.code = code;
    this.status = status;
  }
}

type Query = (strings: TemplateStringsArray, ...values: unknown[]) => Promise<Record<string, unknown>[]>;
type Transaction = Query;
type Database = {
  begin<T>(callback: (transaction: Transaction) => Promise<T>): Promise<T>;
};

type GatewayOperation =
  | 'governance.actorScope'
  | 'governance.pendingAccounts'
  | 'governance.accountDirectory'
  | 'governance.accountDetail'
  | 'notifications.list'
  | 'notifications.markOne'
  | 'notifications.markAll'
  | 'preferences.load'
  | 'preferences.save'
  | 'school.context'
  | 'academics.classes'
  | 'academics.years'
  | 'academics.placeStudent'
  | 'people.students'
  | 'people.studentIdentity'
  | 'family.guardians'
  | 'family.reviewGuardian'
  | 'enrollment.list'
  | 'enrollment.reviewAccess'
  | 'enrollment.review'
  | 'enrollment.complete'
  | 'enrollment.submit'
  | 'pickup.board'
  | 'pickup.arrive'
  | 'pickup.receipt'
  | 'pickup.release'
  | 'pickup.provision'
  | 'pickup.openCycles'
  | 'pickup.revokeRelease'
  | 'pickup.reinstateRelease'
  | 'pickup.earlyDepartures'
  | 'pickup.requestEarly'
  | 'pickup.reviewEarly'
  | 'pickup.completeEarly'
  | 'pickup.outboxSummary'
  | 'pickup.retryOutbox'
  | 'pickup.dismissalPolicies'
  | 'pickup.activeClasses'
  | 'pickup.createDismissalPolicy'
  | 'pickup.replaceDismissalPolicy';

type RequestBody = {
  initData?: unknown;
  operation?: unknown;
  params?: unknown;
};

type GatewayDependencies = {
  sql?: Database;
  botToken?: string;
  allowedOrigins?: string[];
  supabaseUrl?: string;
  publishableKey?: string;
  fetcher?: typeof fetch;
  nowSeconds?: number;
};

const CANONICAL_ROLES = new Set([
  'APP_ADMIN', 'MANAGER', 'ADMINISTRATIVE_PERSONNEL', 'TEACHER', 'SCHOOL_STAFF', 'PARENT', 'STUDENT',
]);
const ACCOUNT_STATUSES = new Set(['APPROVED', 'PENDING', 'REJECTED', 'SUSPENDED', 'REVOKED']);
const LANGUAGES = new Set(['ar', 'fr', 'en', 'es', 'de', 'pt']);
const THEMES = new Set(['light', 'pitch-black']);
const SOUNDS = new Set(['Kristou Bell', 'Soft Chime', 'Classroom Bell', 'Gentle Pop', 'Silent']);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const MAX_INIT_DATA_AGE_SECONDS = 300;
const ALLOWED_FUTURE_SKEW_SECONDS = 30;

let pooledSql: Database | null = null;

function env(key: string): string | undefined {
  if (typeof Deno !== 'undefined' && Deno?.env && typeof Deno.env.get === 'function') return Deno.env.get(key);
  return undefined;
}

function createDatabase(): Database {
  const connectionString = env('SUPABASE_DB_URL');
  if (!connectionString) throw new GatewayError('backend_unavailable', 503);
  if (!pooledSql) {
    // prepare:false supports Supabase transaction pooler URLs. SET LOCAL role and
    // identity claims remain contained by the explicit transaction below.
    pooledSql = postgres(connectionString, {
      max: 1,
      idle_timeout: 10,
      connect_timeout: 5,
      prepare: false,
    }) as unknown as Database;
  }
  return pooledSql;
}

function parsePublishableKey(): string | undefined {
  const legacyKey = env('SUPABASE_ANON_KEY');
  if (legacyKey) return legacyKey;
  const keySet = env('SUPABASE_PUBLISHABLE_KEYS');
  if (!keySet) return undefined;
  try {
    const parsed = JSON.parse(keySet) as Record<string, unknown>;
    const preferred = parsed.default;
    if (typeof preferred === 'string' && preferred) return preferred;
    const first = Object.values(parsed).find((value): value is string => typeof value === 'string' && Boolean(value));
    return first;
  } catch {
    return undefined;
  }
}

function getDependencies(overrides: GatewayDependencies): Required<Pick<GatewayDependencies, 'botToken' | 'allowedOrigins' | 'supabaseUrl' | 'fetcher'>> & GatewayDependencies {
  const configuredOrigins = overrides.allowedOrigins ?? (env('ALLOWED_ORIGINS') ?? env('ALLOWED_ORIGIN') ?? 'https://kristouschool.vercel.app,http://localhost:3000')
    .split(',').map((origin) => origin.trim()).filter(Boolean);
  return {
    ...overrides,
    botToken: overrides.botToken ?? env('TELEGRAM_BOT_TOKEN') ?? '',
    allowedOrigins: configuredOrigins,
    supabaseUrl: overrides.supabaseUrl ?? env('SUPABASE_URL') ?? '',
    publishableKey: overrides.publishableKey ?? parsePublishableKey(),
    fetcher: overrides.fetcher ?? fetch,
  };
}

function json(body: unknown, status: number, origin: string | null, allowed: string | null): Response {
  const headers = new Headers({
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
    'Content-Type': 'application/json; charset=utf-8',
  });
  if (origin && allowed) headers.set('Access-Control-Allow-Origin', allowed);
  return new Response(JSON.stringify(body), { status, headers });
}

function parseBearer(request: Request): string | null {
  const header = request.headers.get('authorization');
  if (!header) return null;
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match?.[1] ?? null;
}

function isAuthenticatedJwt(token: string): boolean {
  const parts = token.split('.');
  if (parts.length !== 3) return false;
  try {
    const encoded = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const payload = JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, '=')));
    return payload?.role === 'authenticated' && typeof payload?.sub === 'string';
  } catch {
    return false;
  }
}

async function verifyBrowserIdentity(
  request: Request,
  dependencies: ReturnType<typeof getDependencies>,
): Promise<string | null> {
  const token = parseBearer(request);
  if (!token || !isAuthenticatedJwt(token)) return null;
  if (!dependencies.supabaseUrl || !dependencies.publishableKey) {
    throw new GatewayError('backend_unavailable', 503);
  }
  let response: Response;
  try {
    response = await dependencies.fetcher(`${dependencies.supabaseUrl.replace(/\/$/, '')}/auth/v1/user`, {
      headers: { Authorization: `Bearer ${token}`, apikey: dependencies.publishableKey },
    });
  } catch {
    throw new GatewayError('backend_unavailable', 503);
  }
  if (response.status === 401 || response.status === 403) return null;
  if (!response.ok) throw new GatewayError('backend_unavailable', 503);
  const user = await response.json().catch(() => null) as { id?: unknown } | null;
  return typeof user?.id === 'string' ? user.id : null;
}

function requiredText(value: unknown, max: number): string {
  if(typeof value !== 'string' || !value.trim() || value.trim().length > max) throw new GatewayError('invalid_request',400);
  return value.trim();
}

function readParams(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new GatewayError('invalid_request', 400);
  return value as Record<string, unknown>;
}

function integer(value: unknown, fallback: number, minimum: number, maximum = Number.MAX_SAFE_INTEGER): number {
  if (value === undefined || value === null) return fallback;
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < minimum || value > maximum) {
    throw new GatewayError('invalid_request', 400);
  }
  return value;
}

function optionalEnum(value: unknown, allowed: Set<string>): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || !allowed.has(value)) throw new GatewayError('invalid_request', 400);
  return value;
}

function optionalSearch(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || value.trim().length > 160) throw new GatewayError('invalid_request', 400);
  return value.trim() || null;
}

function optionalIsoDate(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new GatewayError('invalid_request', 400);
  }
  return value;
}

function optionalIsoTimestamp(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || Number.isNaN(Date.parse(value))) {
    throw new GatewayError('invalid_request', 400);
  }
  return value;
}

function requirePickupReason(value: unknown): string {
  if (typeof value !== 'string' || value.trim().length < 3 || value.trim().length > 500) {
    throw new GatewayError('invalid_request', 400);
  }
  return value.trim();
}

function pickupTimeSeconds(value: string): number | null {
  const match = /^(?:([01]\d|2[0-3])):([0-5]\d)(?::([0-5]\d)(?:\.(\d{1,6}))?)?$/.exec(value);
  if (!match) return null;
  return Number(match[1]) * 3600 + Number(match[2]) * 60 + Number(match[3] ?? 0) +
    Number(match[4] ? `0.${match[4]}` : 0);
}

function pickupDate(value: unknown, optional = false): string | null {
  if (optional && (value === undefined || value === null || value === '')) return null;
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new GatewayError('invalid_request', 400);
  }
  const parsed = new Date(`${value}T00:00:00.000Z`);
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) {
    throw new GatewayError('invalid_request', 400);
  }
  return value;
}

function requireUuid(value: unknown): string {
  if (typeof value !== 'string' || !UUID.test(value)) throw new GatewayError('invalid_request', 400);
  return value;
}

function requireRow<T extends Record<string, unknown>>(rows: T[]): T {
  if (!rows.length) throw new GatewayError('target_not_found', 404);
  return rows[0];
}

async function withAuthenticatedTelegramActor<T>(
  sql: Database,
  telegramUserId: number,
  expectedUserId: string | null,
  callback: (transaction: Transaction, userId: string) => Promise<T>,
): Promise<T> {
  return sql.begin(async (transaction) => {
    // This narrowly scoped pre-auth query resolves only a signed Telegram ID to
    // its existing canonical account. No school-domain data is returned here.
    const identities = await transaction`
      select user_id::text as user_id
        from public.telegram_identities
       where telegram_user_id = ${telegramUserId}::bigint
       limit 2
    `;
    if (identities.length !== 1 || typeof identities[0].user_id !== 'string') {
      throw new GatewayError('telegram_not_linked', 403);
    }
    const userId = identities[0].user_id;
    if (expectedUserId && expectedUserId !== userId) throw new GatewayError('telegram_identity_conflict', 409);

    const authAccount = requireRow(await transaction`
      select coalesce(banned_until > now(), false) as is_banned
        from auth.users
       where id = ${userId}::uuid
       limit 1
    `);
    if (authAccount.is_banned === true) throw new GatewayError('account_not_approved', 403);

    await transaction`select set_config('request.jwt.claim.sub', ${userId}, true)`;
    await transaction`select set_config('request.jwt.claim.role', 'authenticated', true)`;
    await transaction`select set_config('request.jwt.claims', ${JSON.stringify({ sub: userId, role: 'authenticated', aud: 'authenticated' })}, true)`;
    await transaction`set local role authenticated`;

    const profile = requireRow(await transaction`
      select id::text as id, account_status::text as account_status
        from public.profiles
       where id = auth.uid()
       limit 1
    `);
    if (profile.account_status !== 'APPROVED') throw new GatewayError('account_not_approved', 403);

    const roles = await transaction`
      select role::text as role
        from public.role_assignments
       where user_id = auth.uid() and active = true
    `;
    if (!roles.some((row) => typeof row.role === 'string' && CANONICAL_ROLES.has(row.role))) {
      throw new GatewayError('account_not_approved', 403);
    }

    return callback(transaction, userId);
  });
}

async function executeOperation(
  transaction: Transaction,
  userId: string,
  operation: GatewayOperation,
  params: Record<string, unknown>,
): Promise<unknown> {
  switch (operation) {
    case 'school.context':
      return requireRow(await transaction`select public.get_my_school_context() as data`).data;
    case 'academics.classes':
      return requireRow(await transaction`select public.list_school_classes_with_rosters() as data`).data;
    case 'academics.years':
      return requireRow(await transaction`select public.list_academic_years() as data`).data;
    case 'enrollment.list':
      return requireRow(await transaction`select public.list_enrollment_applications() as data`).data;
    case 'enrollment.reviewAccess':
      return requireRow(await transaction`select public.get_enrollment_review_access() as data`).data;
    case 'enrollment.complete': {
      const id = requireUuid(params.applicationId);
      const studentId = params.existingStudentId == null ? null : requireUuid(params.existingStudentId);
      const version = integer(params.expectedVersion, -1, 1);
      const verify = params.verifyGuardian ?? true;
      if (version < 1 || typeof verify !== 'boolean') throw new GatewayError('invalid_request',400);
      return requireRow(await transaction`select public.complete_enrollment_admission(${id}::uuid,${studentId}::uuid,${verify},${version}) as data`).data;
    }
    case 'enrollment.review': {
      const id = requireUuid(params.applicationId);
      const version = integer(params.expectedVersion, -1, 1);
      const decision = optionalEnum(params.decision,new Set(['UNDER_REVIEW','NEED_DOCUMENTS','ACCEPTED','WAITLIST','REJECTED']));
      const note = optionalSearch(params.reviewNote);
      if(version < 1 || !decision) throw new GatewayError('invalid_request',400);
      return requireRow(await transaction`select public.review_enrollment_application(${id}::uuid,${decision},${note},${version}) as data`).data;
    }
    case 'enrollment.submit': {
      const name = requiredText(params.studentFullName,120);
      const birthDate = optionalIsoDate(params.birthDate);
      const level = requiredText(params.desiredLevelCode,20);
      const parent = requiredText(params.parentFullName,120);
      const phone = requiredText(params.phone,32);
      const email = params.email ? requiredText(params.email,254) : null;
      const notes = params.notes ? requiredText(params.notes,1500) : null;
      if(!birthDate) throw new GatewayError('invalid_request',400);
      return requireRow(await transaction`select public.submit_enrollment_application(${name},${birthDate}::date,${level},${parent},${phone},${email},${notes}) as data`).data;
    }
    case 'people.students': {
      const search = optionalSearch(params.p_search);
      const year = params.p_academic_year_id ? requireUuid(params.p_academic_year_id) : null;
      const cls = params.p_class_id ? requireUuid(params.p_class_id) : null;
      const status = optionalEnum(params.p_status,new Set(['ACTIVE','ARCHIVED','ALL'])) ?? 'ALL';
      const limit = integer(params.p_limit,25,1,100), offset = integer(params.p_offset,0,0,100000);
      return requireRow(await transaction`select public.list_school_students(${search},${year}::uuid,${cls}::uuid,${status},${limit},${offset}) as data`).data;
    }
    case 'people.studentIdentity': {
      const id = requireUuid(params.studentId);
      return requireRow(await transaction`select public.get_school_student_identity(${id}::uuid) as data`).data;
    }
    case 'academics.placeStudent': {
      const student = requireUuid(params.studentId), cls = requireUuid(params.classId);
      const previous = params.expectedMembershipId == null ? null : requireUuid(params.expectedMembershipId);
      return requireRow(await transaction`select public.assign_existing_student_to_class(${student}::uuid,${cls}::uuid,${previous}::uuid) as data`).data;
    }
    case 'family.guardians': {
      const student = requireUuid(params.studentId);
      return requireRow(await transaction`select public.list_student_guardians(${student}::uuid) as data`).data;
    }
    case 'family.reviewGuardian': {
      const student = requireUuid(params.studentId), link = requireUuid(params.linkId);
      const action = optionalEnum(params.action,new Set(['VERIFY','REVOKE']));
      const stamp = optionalIsoTimestamp(params.expectedUpdatedAt), reason = requirePickupReason(params.reason);
      if(!action || !stamp) throw new GatewayError('invalid_request',400);
      return requireRow(await transaction`select public.review_student_guardian(${student}::uuid,${link}::uuid,${action},${stamp}::timestamptz,${reason}) as data`).data;
    }
    case 'governance.actorScope':
      return requireRow(await transaction`select public.governance_get_actor_scope() as data`).data;
    case 'governance.pendingAccounts': {
      const limit = integer(params.limit, 25, 1, 100);
      const offset = integer(params.offset, 0, 0);
      const role = optionalEnum(params.requestedRole, CANONICAL_ROLES);
      const search = optionalSearch(params.search);
      return requireRow(await transaction`
        select public.governance_list_pending_accounts(
          ${limit}, ${offset}, ${role}::public.app_role, ${search}
        ) as data
      `).data;
    }
    case 'governance.accountDirectory': {
      const limit = integer(params.limit, 25, 1, 100);
      const offset = integer(params.offset, 0, 0);
      const status = optionalEnum(params.status, ACCOUNT_STATUSES);
      const role = optionalEnum(params.role, CANONICAL_ROLES);
      const search = optionalSearch(params.search);
      return requireRow(await transaction`
        select public.governance_list_account_directory(
          ${limit}, ${offset}, ${status}::public.account_approval_status,
          ${role}::public.app_role, ${search}
        ) as data
      `).data;
    }
    case 'governance.accountDetail': {
      const targetUserId = requireUuid(params.targetUserId);
      return requireRow(await transaction`
        select public.governance_get_account_detail(${targetUserId}::uuid) as data
      `).data;
    }
    case 'notifications.list':
      return transaction`
        select id::text as id, category, title, body, target_tab, target_ref_id,
               is_read, created_at
          from public.user_notifications
         where recipient_user_id = auth.uid()
         order by created_at desc
         limit 40
      `;
    case 'notifications.markOne': {
      const notificationId = requireUuid(params.notificationId);
      return requireRow(await transaction`
        select public.mark_user_notification_read(${notificationId}::uuid) as data
      `).data;
    }
    case 'notifications.markAll':
      return requireRow(await transaction`select public.mark_all_user_notifications_read() as data`).data;
    case 'preferences.load': {
      const requestedUserId = requireUuid(params.expectedUserId);
      if (requestedUserId !== userId) throw new GatewayError('telegram_identity_conflict', 409);
      const rows = await transaction`
        select language, theme, notification_sound, sound_muted, vibration_enabled
          from public.user_preferences
         where user_id = auth.uid()
         limit 1
      `;
      return rows[0] ?? null;
    }
    case 'preferences.save': {
      const language = optionalEnum(params.language, LANGUAGES);
      const theme = optionalEnum(params.theme, THEMES);
      const sound = optionalEnum(params.notificationSound, SOUNDS);
      if (params.soundMuted !== undefined && params.soundMuted !== null && typeof params.soundMuted !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
      if (params.vibrationEnabled !== undefined && params.vibrationEnabled !== null && typeof params.vibrationEnabled !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select language, theme, notification_sound, sound_muted, vibration_enabled
          from public.upsert_my_preferences(
          ${language}, ${theme}, ${sound},
          ${params.soundMuted ?? null}, ${params.vibrationEnabled ?? null}
        )
      `);
    }
    case 'pickup.board': {
      const requestedClassId = params.classId === undefined || params.classId === null
        ? null
        : requireUuid(params.classId);
      const roleRows = await transaction`
        select role::text as role
          from public.role_assignments
         where user_id = auth.uid() and active = true
      `;
      const isParent = roleRows.some((row) => row.role === 'PARENT');
      if (isParent && requestedClassId) throw new GatewayError('invalid_request', 400);
      return isParent
        ? transaction`select * from public.get_pickup_parent_board()`
        : transaction`select * from public.get_pickup_staff_board(${requestedClassId}::uuid)`;
    }
    case 'pickup.arrive': {
      const cycleId = requireUuid(params.cycleId);
      const collectorId = requireUuid(params.collectorId);
      const requestId = requireUuid(params.requestId);
      const expectedVersion = integer(params.expectedVersion, -1, 1);
      if (expectedVersion < 1) throw new GatewayError('invalid_request', 400);
      return requireRow(await transaction`
        select public.parent_arrived(
          ${cycleId}::uuid, ${collectorId}::uuid, ${requestId}::uuid, ${expectedVersion}
        ) as data
      `).data;
    }
    case 'pickup.receipt': {
      const requestId = requireUuid(params.requestId);
      const cycleId = params.cycleId === undefined || params.cycleId === null
        ? null
        : requireUuid(params.cycleId);
      return requireRow(await transaction`
        select public.get_pickup_operation_receipt(${requestId}::uuid, ${cycleId}::uuid) as data
      `).data;
    }
    case 'pickup.release': {
      const cycleId = requireUuid(params.cycleId);
      const collectorId = requireUuid(params.collectorId);
      const requestId = requireUuid(params.requestId);
      const expectedVersion = integer(params.expectedVersion, -1, 1);
      if (expectedVersion < 1) throw new GatewayError('invalid_request', 400);
      const inPersonVerified = params.inPersonVerified === undefined ? null : params.inPersonVerified;
      if (inPersonVerified !== null && typeof inPersonVerified !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
      const handoffNotes = params.handoffNotes === undefined ? null : params.handoffNotes;
      if (handoffNotes !== null && typeof handoffNotes !== 'string') {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select public.release_pupil(
          ${cycleId}::uuid, ${collectorId}::uuid, ${requestId}::uuid,
          ${expectedVersion}, ${inPersonVerified}::boolean, ${handoffNotes}::text
        ) as data
      `).data;
    }
    case 'pickup.provision':
    case 'pickup.openCycles': {
      const schoolDate = optionalIsoDate(params.schoolDate);
      return requireRow(await transaction`
        select public.provision_pickup_cycles(${schoolDate}::date) as data
      `).data;
    }
    case 'pickup.revokeRelease': {
      const targetUserId = requireUuid(params.targetUserId);
      const reason = requirePickupReason(params.reason);
      return requireRow(await transaction`
        select public.revoke_pickup_release_authority(${targetUserId}::uuid, ${reason}) as data
      `).data;
    }
    case 'pickup.reinstateRelease': {
      const targetUserId = requireUuid(params.targetUserId);
      const reason = requirePickupReason(params.reason);
      return requireRow(await transaction`
        select public.reinstate_pickup_release_authority(${targetUserId}::uuid, ${reason}) as data
      `).data;
    }
    case 'pickup.earlyDepartures': {
      const requestedClassId = params.classId === undefined || params.classId === null
        ? null
        : requireUuid(params.classId);
      return requireRow(await transaction`
        select public.get_pickup_early_departures(${requestedClassId}::uuid) as data
      `).data;
    }
    case 'pickup.requestEarly': {
      const studentId = requireUuid(params.studentId);
      const collectorId = requireUuid(params.collectorId);
      const requestId = requireUuid(params.requestId);
      const reason = requirePickupReason(params.reason);
      const requestedPickupAt = optionalIsoTimestamp(params.requestedPickupAt);
      return requireRow(await transaction`
        select public.request_early_departure(
          ${studentId}::uuid, ${collectorId}::uuid, ${reason},
          ${requestId}::uuid, ${requestedPickupAt}::timestamptz
        ) as data
      `).data;
    }
    case 'pickup.reviewEarly': {
      const earlyDepartureId = requireUuid(params.earlyDepartureId);
      const requestId = requireUuid(params.requestId);
      const decision = params.decision;
      if (decision !== 'APPROVED' && decision !== 'REJECTED') {
        throw new GatewayError('invalid_request', 400);
      }
      const expectedVersion = integer(params.expectedVersion, -1, 1);
      if (expectedVersion < 1) throw new GatewayError('invalid_request', 400);
      const rawReason = params.reviewReason === undefined || params.reviewReason === null
        ? null
        : typeof params.reviewReason === 'string'
          ? params.reviewReason.trim() || null
          : (() => { throw new GatewayError('invalid_request', 400); })();
      if (rawReason !== null && rawReason.length > 500) {
        throw new GatewayError('invalid_request', 400);
      }
      if (decision === 'REJECTED' && (!rawReason || rawReason.length < 3)) {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select public.review_early_departure(
          ${earlyDepartureId}::uuid, ${decision}, ${requestId}::uuid,
          ${expectedVersion}, ${rawReason}::text
        ) as data
      `).data;
    }
    case 'pickup.completeEarly': {
      const earlyDepartureId = requireUuid(params.earlyDepartureId);
      const collectorId = requireUuid(params.collectorId);
      const requestId = requireUuid(params.requestId);
      const expectedVersion = integer(params.expectedVersion, -1, 1);
      if (expectedVersion < 1) throw new GatewayError('invalid_request', 400);
      const inPersonVerified = params.inPersonVerified === undefined ? null : params.inPersonVerified;
      if (inPersonVerified !== null && typeof inPersonVerified !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
      const handoffNotes = params.handoffNotes === undefined ? null : params.handoffNotes;
      if (handoffNotes !== null && (typeof handoffNotes !== 'string' || handoffNotes.trim().length > 500)) {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select public.complete_early_departure_release(
          ${earlyDepartureId}::uuid, ${collectorId}::uuid, ${requestId}::uuid,
          ${expectedVersion}, ${inPersonVerified}::boolean, ${handoffNotes}::text
        ) as data
      `).data;
    }
    case 'pickup.outboxSummary': {
      return requireRow(await transaction`
        select public.get_pickup_outbox_summary() as data
      `).data;
    }
    case 'pickup.retryOutbox': {
      const requestId = requireUuid(params.requestId);
      return requireRow(await transaction`
        select public.retry_failed_pickup_notifications(${requestId}::uuid) as data
      `).data;
    }
    case 'pickup.dismissalPolicies': {
      const includeExpired = params.includeExpired ?? false;
      if (typeof includeExpired !== 'boolean') throw new GatewayError('invalid_request', 400);
      return requireRow(await transaction`
        select public.list_pickup_dismissal_policies(${includeExpired}::boolean) as data
      `).data;
    }
    case 'pickup.activeClasses': {
      const activeYears = await transaction`
        select id::text as id
          from public.academic_years
         where is_active = true
      `;
      if (activeYears.length !== 1 || typeof activeYears[0]?.id !== 'string') {
        throw new GatewayError('active_academic_year_unavailable', 422);
      }
      return requireRow(await transaction`
        select coalesce(jsonb_agg(
          jsonb_build_object('id', sc.id::text, 'name', sc.name) order by sc.name
        ), '[]'::jsonb) as data
          from public.school_classes sc
         where sc.academic_year_id = ${activeYears[0].id}::uuid
           and sc.is_archived = false
      `).data;
    }
    case 'pickup.createDismissalPolicy': {
      const classId = params.classId === null ? null : requireUuid(params.classId);
      const weekday = integer(params.weekday, -1, 0);
      const opensAt = requiredText(params.opensAt, 16);
      const closesAt = requiredText(params.closesAt, 16);
      const effectiveFrom = pickupDate(params.effectiveFrom);
      const effectiveUntil = pickupDate(params.effectiveUntil, true);
      const reason = requirePickupReason(params.reason);
      const openSeconds = pickupTimeSeconds(opensAt);
      const closeSeconds = pickupTimeSeconds(closesAt);
      if (weekday < 0 || weekday > 6 || !effectiveFrom || openSeconds === null || closeSeconds === null || closeSeconds <= openSeconds ||
          (effectiveUntil !== null && effectiveUntil < effectiveFrom)) {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select public.create_pickup_dismissal_policy(
          ${classId}::uuid, ${weekday}::smallint, ${opensAt}::time, ${closesAt}::time,
          ${effectiveFrom}::date, ${effectiveUntil}::date, ${reason}::text
        ) as data
      `).data;
    }
    case 'pickup.replaceDismissalPolicy': {
      const policyId = requireUuid(params.policyId);
      const opensAt = requiredText(params.opensAt, 16);
      const closesAt = requiredText(params.closesAt, 16);
      const effectiveFrom = pickupDate(params.effectiveFrom);
      const effectiveUntil = pickupDate(params.effectiveUntil, true);
      const reason = requirePickupReason(params.reason);
      const openSeconds = pickupTimeSeconds(opensAt);
      const closeSeconds = pickupTimeSeconds(closesAt);
      if (!effectiveFrom || openSeconds === null || closeSeconds === null || closeSeconds <= openSeconds ||
          (effectiveUntil !== null && effectiveUntil < effectiveFrom)) {
        throw new GatewayError('invalid_request', 400);
      }
      return requireRow(await transaction`
        select public.replace_pickup_dismissal_policy(
          ${policyId}::uuid, ${opensAt}::time, ${closesAt}::time,
          ${effectiveFrom}::date, ${effectiveUntil}::date, ${reason}::text
        ) as data
      `).data;
    }
    default:
      throw new GatewayError('invalid_request', 400);
  }
}

export async function handleTelegramPrivateOps(
  request: Request,
  overrides: GatewayDependencies = {},
): Promise<Response> {
  const dependencies = getDependencies(overrides);
  const origin = request.headers.get('origin');
  const allowedOrigin = origin && dependencies.allowedOrigins.includes(origin) ? origin : null;
  if (origin && !allowedOrigin) return json({ error: 'origin_not_allowed' }, 403, origin, null);
  if (request.method === 'OPTIONS') return new Response('ok', {
    status: 200,
    headers: {
      'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
      'Access-Control-Allow-Methods': 'POST, OPTIONS',
      ...(allowedOrigin ? { 'Access-Control-Allow-Origin': allowedOrigin } : {}),
      Vary: 'Origin',
    },
  });
  if (request.method !== 'POST') return json({ error: 'method_not_allowed' }, 405, origin, allowedOrigin);
  if (!request.headers.get('content-type')?.toLowerCase().includes('application/json')) {
    return json({ error: 'unsupported_media_type' }, 415, origin, allowedOrigin);
  }

  try {
    const bodyText = await request.text();
    if (bodyText.length > 20_000) throw new GatewayError('request_too_large', 413);
    let body: RequestBody;
    try {
      body = JSON.parse(bodyText) as RequestBody;
    } catch {
      throw new GatewayError('invalid_request', 400);
    }
    if (typeof body.initData !== 'string' || !body.initData || typeof body.operation !== 'string') {
      throw new GatewayError('invalid_request', 400);
    }
    const params = readParams(body.params ?? {});
    const operation = body.operation as GatewayOperation;
    const knownOperations = new Set<GatewayOperation>([
      'governance.actorScope', 'governance.pendingAccounts', 'governance.accountDirectory',
      'governance.accountDetail', 'notifications.list', 'notifications.markOne',
      'notifications.markAll', 'preferences.load', 'preferences.save',
      'school.context', 'academics.classes', 'academics.years', 'academics.placeStudent', 'people.students', 'people.studentIdentity', 'family.guardians', 'family.reviewGuardian', 'enrollment.list', 'enrollment.reviewAccess', 'enrollment.review', 'enrollment.complete', 'enrollment.submit',
      'pickup.board', 'pickup.arrive', 'pickup.receipt', 'pickup.release',
      'pickup.provision', 'pickup.openCycles', 'pickup.revokeRelease', 'pickup.reinstateRelease',
      'pickup.earlyDepartures', 'pickup.requestEarly', 'pickup.reviewEarly', 'pickup.completeEarly',
      'pickup.outboxSummary', 'pickup.retryOutbox', 'pickup.dismissalPolicies', 'pickup.activeClasses',
      'pickup.createDismissalPolicy', 'pickup.replaceDismissalPolicy',
    ]);
    if (!knownOperations.has(operation)) throw new GatewayError('invalid_request', 400);
    if (!dependencies.botToken) throw new GatewayError('backend_unavailable', 503);

    const nowSeconds = dependencies.nowSeconds ?? Math.floor(Date.now() / 1000);
    const validated = await validateInitData(body.initData, dependencies.botToken, nowSeconds);
    if (!validated) {
      const authDate = Number(new URLSearchParams(body.initData).get('auth_date'));
      const stale = Number.isSafeInteger(authDate) && authDate > 0 &&
        nowSeconds - authDate > MAX_INIT_DATA_AGE_SECONDS;
      throw new GatewayError(stale ? 'telegram_auth_expired' : 'invalid_telegram_auth', 401);
    }

    if (operation === 'preferences.save') {
      optionalEnum(params.language, LANGUAGES);
      optionalEnum(params.theme, THEMES);
      optionalEnum(params.notificationSound, SOUNDS);
      if (params.soundMuted !== undefined && params.soundMuted !== null && typeof params.soundMuted !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
      if (params.vibrationEnabled !== undefined && params.vibrationEnabled !== null && typeof params.vibrationEnabled !== 'boolean') {
        throw new GatewayError('invalid_request', 400);
      }
    }

    const browserUserId = await verifyBrowserIdentity(request, dependencies);
    const sql = overrides.sql ?? createDatabase();
    const expectedUserId = typeof params.expectedUserId === 'string' ? params.expectedUserId : null;
    const result = await withAuthenticatedTelegramActor(sql, validated.user.id, expectedUserId, async (transaction, userId) => {
      if (browserUserId && browserUserId !== userId) throw new GatewayError('telegram_identity_conflict', 409);
      return executeOperation(transaction, userId, operation, params);
    });
    return json(result, 200, origin, allowedOrigin);
  } catch (error) {
    if (error instanceof GatewayError) return json({ error: error.code }, error.status, origin, allowedOrigin);
    const message = typeof error === 'object' && error !== null && 'message' in error
      ? String((error as { message?: unknown }).message ?? '')
      : '';
    if (message.includes('insufficient_governance_authority')) {
      return json({ error: 'insufficient_governance_authority' }, 403, origin, allowedOrigin);
    }
    if (message.includes('manager_delegation_required')) {
      return json({ error: 'manager_delegation_required' }, 403, origin, allowedOrigin);
    }
    if (message.includes('owner_only_operation')) return json({ error: 'owner_only_operation' }, 403, origin, allowedOrigin);
    if (message.includes('target_not_found')) return json({ error: 'target_not_found' }, 404, origin, allowedOrigin);
    if (message==='actor_unauthenticated') return json({error:message},401,origin,allowedOrigin);
    if (message==='insufficient_authority' || message==='actor_not_approved') return json({error:message},403,origin,allowedOrigin);
    if (message==='dismissal_policy_authority_required' || message==='pickup_app_admin_required') return json({error:message},403,origin,allowedOrigin);
    if (message==='invalid_dismissal_policy') return json({error:message},400,origin,allowedOrigin);
    if (message==='dismissal_policy_overlaps_existing') return json({error:message},409,origin,allowedOrigin);
    if (message==='dismissal_policy_class_unavailable' || message==='dismissal_policy_unavailable') return json({error:message},422,origin,allowedOrigin);
    if (message==='active_academic_year_unavailable') return json({error:message},422,origin,allowedOrigin);
    if (['admission_completion_conflict','guardian_student_conflict','class_capacity_reached'].includes(message)) return json({error:message},409,origin,allowedOrigin);
    if (['invalid_transition','application_not_accepted','admission_completion_required','student_not_available','class_not_found','invalid_parent_account','invalid_guardian_request','invalid_admission_request'].includes(message)) return json({error:message},422,origin,allowedOrigin);
    const pickupConflictCodes = new Set([
      'version_conflict', 'idempotency_conflict', 'arrival_required', 'already_released',
      'early_departure_already_open', 'early_departure_terminal', 'early_departure_not_approved',
    ]);
    const pickupDeniedCodes = new Set([
      'pickup_parent_required', 'pickup_parent_child_link_required', 'collector_or_parent_not_authorized',
      'insufficient_pickup_scope', 'pickup_receipt_unavailable', 'pickup_release_authority_required',
      'pickup_release_authority_revoked', 'pickup_provision_authority_required', 'pickup_app_admin_required',
    ]);
    const pickupUnavailableCodes = new Set([
      'schedule_unavailable', 'outside_dismissal_window', 'cycle_date_mismatch',
      'attendance_absent', 'attendance_excused', 'attendance_mark_missing', 'attendance_mark_unknown',
      'attendance_entry_missing_or_conflicting', 'register_missing', 'register_not_submitted',
      'conflicting_registers', 'conflicting_effective_memberships', 'responsible_teacher_unavailable',
      'attestation_required', 'collector_invalid', 'attendance_ineligible',
      'pickup_cycle_not_found', 'early_departure_not_found', 'release_authority_target_ineligible',
    ]);
    if (message === 'invalid_pickup_request') return json({ error: message }, 400, origin, allowedOrigin);
    if (pickupConflictCodes.has(message)) return json({ error: message }, 409, origin, allowedOrigin);
    if (pickupDeniedCodes.has(message)) return json({ error: message }, 403, origin, allowedOrigin);
    if (pickupUnavailableCodes.has(message)) return json({ error: message }, 422, origin, allowedOrigin);
    return json({ error: 'operation_failed' }, 500, origin, allowedOrigin);
  }
}

if (typeof Deno !== 'undefined' && typeof Deno?.serve === 'function') {
  Deno.serve((request) => handleTelegramPrivateOps(request));
}

