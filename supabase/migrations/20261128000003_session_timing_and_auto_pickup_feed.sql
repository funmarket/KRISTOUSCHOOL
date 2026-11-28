-- P1: same-day Pickup arrival windows and attendance-driven cycle provisioning.
-- No change to physical release policy, dismissal-policy revisions, or Attendance API.
begin;

create table public.class_session_timing_overrides (
 class_id uuid not null references public.school_classes(id) on delete cascade,
 school_date date not null,
 active boolean not null default false,
 effective_opens_at time,
 effective_closes_at time,
 delta_minutes_total integer not null default 0 check(delta_minutes_total>=0),
 version integer not null default 1 check(version>=1),
 updated_by uuid not null references public.profiles(id) on delete restrict,
 updated_at timestamptz not null default now(),
 primary key(class_id,school_date),
 check((not active and effective_opens_at is null and effective_closes_at is null and delta_minutes_total=0)
  or (active and effective_opens_at is not null and effective_closes_at is not null and effective_closes_at>effective_opens_at))
);
create table public.class_session_timing_requests (
 request_id uuid primary key,
 actor_user_id uuid not null references public.profiles(id) on delete restrict,
 class_id uuid not null references public.school_classes(id) on delete restrict,
 school_date date not null,
 delta_minutes integer not null check(delta_minutes in(0,15,60)),
 expected_version integer not null check(expected_version>=0),
 normalized_reason text,
 response jsonb not null,
 created_at timestamptz not null default now()
);
create table public.class_session_timing_events (
 id uuid primary key default gen_random_uuid(),
 actor_user_id uuid not null references public.profiles(id) on delete restrict,
 actor_role public.app_role not null,
 class_id uuid not null references public.school_classes(id) on delete restrict,
 school_date date not null,
 action text not null check(action in('ADJUST','RESET')),
 delta_minutes integer not null check(delta_minutes in(0,15,60)),
 previous_version integer not null check(previous_version>=0),
 new_version integer not null check(new_version=previous_version+1),
 effective_opens_at time,
 effective_closes_at time,
 reason text,
 request_id uuid not null unique references public.class_session_timing_requests(request_id) deferrable initially deferred,
 occurred_at timestamptz not null default clock_timestamp()
);
create index class_session_timing_events_class_date_idx on public.class_session_timing_events(class_id,school_date,occurred_at);
alter table public.class_session_timing_overrides enable row level security;
alter table public.class_session_timing_events enable row level security;
alter table public.class_session_timing_requests enable row level security;
revoke all on public.class_session_timing_overrides,public.class_session_timing_events,public.class_session_timing_requests from public,anon,authenticated;

create function public.class_session_timing_events_immutable() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin raise exception 'class_session_timing_audit_immutable' using errcode='P0001'; end;
$$;
create trigger class_session_timing_events_immutable before update or delete on public.class_session_timing_events
for each row execute function public.class_session_timing_events_immutable();
revoke all on function public.class_session_timing_events_immutable() from public,anon,authenticated;

-- Single private clock dependency: always server-controlled in production. Isolated
-- rollback tests can replace this dependency without exposing a caller clock input.
create function public.pickup_class_timing_now() returns timestamptz
language sql volatile set search_path=pg_catalog as $$ select clock_timestamp(); $$;
revoke all on function public.pickup_class_timing_now() from public,anon,authenticated;

create function public.pickup_actor_can_manage_class_timing(p_class_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select p_class_id is not null and exists(
  select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id and r.active
  where p.id=auth.uid() and p.account_status='APPROVED' and (
   r.role in('APP_ADMIN'::public.app_role,'ADMINISTRATIVE_PERSONNEL'::public.app_role)
   or (r.role='TEACHER'::public.app_role and exists(select 1 from public.teacher_class_assignments a
    where a.class_id=p_class_id and a.teacher_user_id=p.id and a.active))
   or (r.role='MANAGER'::public.app_role and exists(select 1 from public.manager_capability_grants g
    where g.manager_user_id=p.id and g.active and g.capability in('CLASSES_MANAGE','CLASSES_ROSTER_VIEW','FULL_ACCESS')))
  ));
$$;
revoke all on function public.pickup_actor_can_manage_class_timing(uuid) from public,anon,authenticated;

-- One Pickup-owned policy selector shared by pupil schedule resolution and class timing.
-- Preserve closure, effective-date, class/default precedence and ambiguity behavior.
create function public.pickup_class_timing_base(p_class_id uuid,p_school_date date) returns jsonb
language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_policy public.dismissal_policies%rowtype; v_count integer;
begin
 if not exists(select 1 from public.school_classes where id=p_class_id) then
  return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable');
 end if;
 if exists(select 1 from public.school_calendar_events e where e.category in('CLOSURE','HOLIDAY')
  and e.status='SCHEDULED' and p_school_date between e.start_date and e.end_date
  and (e.audience_mode='WHOLE_SCHOOL' or exists(select 1 from public.school_calendar_event_targets t
   where t.event_id=e.id and t.class_id=p_class_id))) then
  return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable','closure',true);
 end if;
 select count(*) into v_count from public.dismissal_policies d where d.active and d.class_id=p_class_id
  and d.weekday=extract(dow from p_school_date)::smallint and d.effective_from<=p_school_date
  and (d.effective_until is null or d.effective_until>=p_school_date);
 if v_count=0 then
  select count(*) into v_count from public.dismissal_policies d where d.active and d.class_id is null
   and d.weekday=extract(dow from p_school_date)::smallint and d.effective_from<=p_school_date
   and (d.effective_until is null or d.effective_until>=p_school_date);
  if v_count<>1 then return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable'); end if;
  select * into v_policy from public.dismissal_policies d where d.active and d.class_id is null
   and d.weekday=extract(dow from p_school_date)::smallint and d.effective_from<=p_school_date
   and (d.effective_until is null or d.effective_until>=p_school_date);
 elsif v_count<>1 then return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable');
 else
  select * into v_policy from public.dismissal_policies d where d.active and d.class_id=p_class_id
   and d.weekday=extract(dow from p_school_date)::smallint and d.effective_from<=p_school_date
   and (d.effective_until is null or d.effective_until>=p_school_date);
 end if;
 return jsonb_build_object('status','AVAILABLE','reasonCode',null,'dismissalPolicyId',v_policy.id,
  'policyRevision',v_policy.revision,'opensAt',v_policy.opens_at,'closesAt',v_policy.closes_at,'timezone','Africa/Tunis');
end;
$$;
revoke all on function public.pickup_class_timing_base(uuid,date) from public,anon,authenticated;

create function public.get_class_session_timing(p_class_id uuid,p_school_date date default null) returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_date date:=coalesce(p_school_date,(public.pickup_class_timing_now() at time zone 'Africa/Tunis')::date);
 v_base jsonb; v_ov public.class_session_timing_overrides%rowtype;
begin
 if not public.pickup_actor_can_manage_class_timing(p_class_id) then raise exception 'timing_authority_required' using errcode='P0001'; end if;
 v_base:=public.pickup_class_timing_base(p_class_id,v_date);
 select * into v_ov from public.class_session_timing_overrides where class_id=p_class_id and school_date=v_date;
 return jsonb_build_object('classId',p_class_id,'schoolDate',v_date,'timezone','Africa/Tunis',
  'hasBaseSchedule',v_base->>'status'='AVAILABLE','hasOverride',coalesce(v_ov.active,false),
  'baseOpensAt',v_base->>'opensAt','baseClosesAt',v_base->>'closesAt',
  'opensAt',coalesce(v_ov.effective_opens_at::text,v_base->>'opensAt'),
  'closesAt',coalesce(v_ov.effective_closes_at::text,v_base->>'closesAt'),
  'deltaMinutesTotal',coalesce(v_ov.delta_minutes_total,0),'version',coalesce(v_ov.version,0));
end;
$$;

create function public.adjust_class_session_timing(
 p_class_id uuid,p_delta_minutes integer,p_expected_version integer,p_request_id uuid,
 p_school_date date default null,p_reason text default null
) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
 v_actor uuid:=auth.uid(); v_role public.app_role; v_today date; v_fresh timestamp;
 v_ov public.class_session_timing_overrides%rowtype; v_req public.class_session_timing_requests%rowtype;
 v_cur integer; v_base jsonb; v_open time; v_close time; v_anchor time; v_applied integer:=0;
 v_total integer:=0; v_reason text:=nullif(btrim(coalesce(p_reason,'')),''); v_result jsonb;
begin
 if not public.pickup_actor_can_manage_class_timing(p_class_id) then raise exception 'timing_authority_required' using errcode='P0001'; end if;
 if p_request_id is null then raise exception 'invalid_request_id' using errcode='P0001'; end if;
 if p_delta_minutes is null or p_delta_minutes not in(0,15,60) then raise exception 'invalid_timing_delta' using errcode='P0001'; end if;
 if p_expected_version is null or p_expected_version<0 then raise exception 'version_conflict' using errcode='P0001'; end if;
 v_today:=(public.pickup_class_timing_now() at time zone 'Africa/Tunis')::date;
 if p_school_date is not null and p_school_date<>v_today then raise exception 'same_day_timing_required' using errcode='P0001'; end if;
 perform pg_advisory_xact_lock(hashtextextended('class_session_timing_req:'||p_request_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended('class_session_timing_key:'||p_class_id::text||':'||v_today::text,0));
 -- Authority locks also linearize revocation after the post-wait check.
 perform 1 from public.profiles where id=v_actor for share;
 perform 1 from public.role_assignments where user_id=v_actor and active order by id for share;
 perform 1 from public.school_classes where id=p_class_id for share;
 perform 1 from public.teacher_class_assignments where teacher_user_id=v_actor and class_id=p_class_id order by id for share;
 perform 1 from public.manager_capability_grants where manager_user_id=v_actor and active order by id for share;
 if not public.pickup_actor_can_manage_class_timing(p_class_id) then raise exception 'timing_authority_required' using errcode='P0001'; end if;
 v_fresh:=public.pickup_class_timing_now() at time zone 'Africa/Tunis';
 if v_fresh::date<>v_today then raise exception 'same_day_timing_required' using errcode='P0001'; end if;
 select * into v_req from public.class_session_timing_requests where request_id=p_request_id;
 if found then
  if row(v_req.actor_user_id,v_req.class_id,v_req.school_date,v_req.delta_minutes,v_req.expected_version,v_req.normalized_reason)
   is distinct from row(v_actor,p_class_id,v_today,p_delta_minutes,p_expected_version,v_reason) then
   raise exception 'idempotency_payload_mismatch' using errcode='P0001';
  end if;
  return v_req.response;
 end if;
 select * into v_ov from public.class_session_timing_overrides where class_id=p_class_id and school_date=v_today for update;
 v_cur:=coalesce(v_ov.version,0);
 if p_expected_version is distinct from v_cur then raise exception 'version_conflict' using errcode='P0001'; end if;
 v_base:=public.pickup_class_timing_base(p_class_id,v_today);
 if v_base->>'status'<>'AVAILABLE' then raise exception 'schedule_unavailable' using errcode='P0001'; end if;
 -- Refresh after every potentially blocking row lock; never switch the locked date.
 v_fresh:=public.pickup_class_timing_now() at time zone 'Africa/Tunis';
 if v_fresh::date<>v_today then raise exception 'same_day_timing_required' using errcode='P0001'; end if;
 if p_delta_minutes<>0 then
  v_anchor:=greatest(coalesce(case when v_ov.active then v_ov.effective_closes_at end,(v_base->>'closesAt')::time),v_fresh::time);
  if v_anchor>=time '23:59:00' then raise exception 'schedule_window_max_reached' using errcode='P0001'; end if;
  v_close:=least(v_today+time '23:59:00',v_today+v_anchor+make_interval(mins=>p_delta_minutes))::time;
  v_applied:=greatest(0,extract(epoch from ((v_today+v_close)-(v_today+v_anchor)))::integer/60);
  if v_applied<=0 then raise exception 'schedule_window_max_reached' using errcode='P0001'; end if;
  v_open:=coalesce(case when v_ov.active then v_ov.effective_opens_at end,(v_base->>'opensAt')::time);
  v_total:=coalesce(case when v_ov.active then v_ov.delta_minutes_total end,0)+v_applied;
 end if;
 insert into public.class_session_timing_overrides(class_id,school_date,active,effective_opens_at,effective_closes_at,delta_minutes_total,version,updated_by,updated_at)
 values(p_class_id,v_today,p_delta_minutes<>0,v_open,v_close,v_total,v_cur+1,v_actor,clock_timestamp())
 on conflict(class_id,school_date) do update set active=excluded.active,effective_opens_at=excluded.effective_opens_at,
  effective_closes_at=excluded.effective_closes_at,delta_minutes_total=excluded.delta_minutes_total,
  version=excluded.version,updated_by=excluded.updated_by,updated_at=excluded.updated_at;
 select role into v_role from public.role_assignments where user_id=v_actor and active
  order by case role when 'APP_ADMIN' then 0 when 'ADMINISTRATIVE_PERSONNEL' then 1 when 'MANAGER' then 2 else 3 end,id limit 1;
 insert into public.class_session_timing_events(actor_user_id,actor_role,class_id,school_date,action,delta_minutes,
  previous_version,new_version,effective_opens_at,effective_closes_at,reason,request_id)
 values(v_actor,v_role,p_class_id,v_today,case when p_delta_minutes=0 then 'RESET' else 'ADJUST' end,p_delta_minutes,
  v_cur,v_cur+1,v_open,v_close,v_reason,p_request_id);
 v_result:=public.get_class_session_timing(p_class_id,v_today);
 insert into public.class_session_timing_requests(request_id,actor_user_id,class_id,school_date,delta_minutes,expected_version,normalized_reason,response)
 values(p_request_id,v_actor,p_class_id,v_today,p_delta_minutes,p_expected_version,v_reason,v_result);
 return v_result;
end;
$$;
revoke all on function public.get_class_session_timing(uuid,date),public.adjust_class_session_timing(uuid,integer,integer,uuid,date,text) from public,anon;
grant execute on function public.get_class_session_timing(uuid,date),public.adjust_class_session_timing(uuid,integer,integer,uuid,date,text) to authenticated;

-- Attendance calls this private Pickup owner only after submission/correction is stored.
-- No UPDATE or SELECT FOR UPDATE on any existing pickup_cycles row occurs here.
create function public.pickup_feed_attendance_register(p_register_id uuid) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_r public.attendance_registers%rowtype; v_pupil record; v_elig record; v_sched jsonb;
 v_cycle uuid; v_role public.app_role;
begin
 select * into v_r from public.attendance_registers where id=p_register_id;
 if v_r.status is distinct from 'SUBMITTED' or v_r.school_date<>(clock_timestamp() at time zone 'Africa/Tunis')::date
  or not exists(select 1 from public.teacher_class_assignments a where a.class_id=v_r.class_id
   and a.teacher_user_id=v_r.teacher_user_id and a.active and a.is_homeroom) then return; end if;
 select role into v_role from public.role_assignments where user_id=auth.uid() and active
  order by case role when 'APP_ADMIN' then 0 when 'ADMINISTRATIVE_PERSONNEL' then 1 when 'MANAGER' then 2 else 3 end,id limit 1;
 for v_pupil in select e.student_id from public.attendance_entries e join public.students s on s.id=e.student_id and s.status='ACTIVE'
  where e.register_id=v_r.id and e.mark in('PRESENT','LATE') order by e.student_id
 loop
  v_sched:=public.pickup_resolve_schedule(v_pupil.student_id,v_r.school_date);
  select * into v_elig from public.get_pickup_student_eligibility(v_pupil.student_id,v_r.school_date);
  if v_sched->>'status'='AVAILABLE' and (v_sched->>'classId')::uuid=v_r.class_id
   and v_elig.eligible is true and v_elig.class_id=v_r.class_id and v_elig.academic_year_id=v_r.academic_year_id
   and v_elig.register_id=v_r.id and (v_sched->>'membershipId')::uuid=v_elig.membership_id
   and not exists(select 1 from public.early_departure_requests d where d.student_id=v_pupil.student_id
    and d.school_date=v_r.school_date and d.status='COMPLETED') then
   v_cycle:=null;
   insert into public.pickup_cycles(student_id,school_date,class_id,academic_year_id,membership_id,dismissal_policy_id,policy_revision,state,version)
   values(v_pupil.student_id,v_r.school_date,v_r.class_id,v_r.academic_year_id,v_elig.membership_id,
    (v_sched->>'dismissalPolicyId')::uuid,(v_sched->>'policyRevision')::integer,'WAITING',1)
   on conflict do nothing returning cycle_id into v_cycle;
   if v_cycle is not null then
    insert into public.pickup_events(actor_user_id,actor_role,student_id,cycle_id,class_id,action,prior_state,new_state,prior_version,new_version,request_id)
    values(auth.uid(),v_role,v_pupil.student_id,v_cycle,v_r.class_id,'CYCLE_PROVISIONED',null,'WAITING',null,1,v_cycle);
   end if;
  end if;
 end loop;
end;
$$;
revoke all on function public.pickup_feed_attendance_register(uuid) from public,anon,authenticated;

create or replace function public.pickup_resolve_schedule(p_student_id uuid,p_school_date date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_membership public.student_class_memberships%rowtype;
  v_base jsonb;
  v_ov public.class_session_timing_overrides%rowtype;
begin
  if p_student_id is null or p_school_date is null then
    return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable');
  end if;
  select m.* into v_membership
  from public.student_class_memberships m
  join public.school_classes c on c.id=m.class_id and c.academic_year_id=m.academic_year_id
  where m.student_id=p_student_id
    and m.started_at<=p_school_date
    and (m.ended_at is null or m.ended_at>=p_school_date)
    and (m.status='ACTIVE' or m.ended_at is not null)
  order by m.started_at desc,m.id limit 1;
  if not found then
    return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable');
  end if;
  v_base:=public.pickup_class_timing_base(v_membership.class_id,p_school_date);
  if v_base->>'status'<>'AVAILABLE' then return v_base; end if;
  select * into v_ov from public.class_session_timing_overrides where class_id=v_membership.class_id and school_date=p_school_date and active;
  return v_base || jsonb_build_object('classId',v_membership.class_id,'membershipId',v_membership.id,
   'opensAt',coalesce(v_ov.effective_opens_at,(v_base->>'opensAt')::time),
   'closesAt',coalesce(v_ov.effective_closes_at,(v_base->>'closesAt')::time));
end;
$$;
revoke all on function public.pickup_resolve_schedule(uuid,date) from public,anon,authenticated;

create or replace function public.save_attendance_register(
 p_class_id uuid,p_school_date date,p_expected_version integer,p_roster_fingerprint text,
 p_request_id uuid,p_entries jsonb,p_submit boolean default false,p_reason text default null,p_teacher_user_id uuid default null
)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
 uid uuid:=auth.uid(); tid uuid:=coalesce(p_teacher_user_id,auth.uid()); c public.school_classes%rowtype;
 r public.attendance_registers%rowtype; old_state jsonb; result jsonb; req public.attendance_requests%rowtype;
 fingerprint text; payload_hash text; item jsonb; sid uuid; mid uuid; next_version integer;
 staff boolean; changed integer:=0; event_kind text; today date:=(clock_timestamp() at time zone 'Africa/Tunis')::date;
begin
 if uid is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
 if not public.is_approved_school_member() then raise exception 'actor_not_approved' using errcode='P0001'; end if;
 if not public.attendance_can_staff_class(p_class_id,tid) then raise exception 'insufficient_authority' using errcode='P0001'; end if;
 if current_setting('transaction_isolation')<>'read committed' then raise exception 'attendance_requires_read_committed' using errcode='P0001'; end if;
 if p_request_id is null or p_expected_version is null or p_expected_version<0 or p_roster_fingerprint is null
 or p_school_date is null or p_entries is null or jsonb_typeof(p_entries)<>'array' or jsonb_array_length(p_entries)>100 then
  raise exception 'invalid_attendance_input' using errcode='P0001';
 end if;
 -- Lock existing authority rows in Academics-compatible order before register.
 -- Revocation that starts first wins; writes that acquire authority locks first
 -- linearize before revocation. New register writes serialize by natural key.
 perform id from public.profiles where id in(uid,tid) order by id for share;
 perform user_id from public.role_assignments where user_id in(uid,tid) and active order by user_id,id for share;
 select * into c from public.school_classes where id=p_class_id for share;
 if not found then raise exception 'class_not_found' using errcode='P0001'; end if;
 perform id from public.teacher_class_assignments where class_id=p_class_id and teacher_user_id=tid for share;
 if not public.is_approved_school_member() then raise exception 'actor_not_approved' using errcode='P0001'; end if;
 if not public.attendance_can_staff_class(p_class_id,tid) then raise exception 'insufficient_authority' using errcode='P0001'; end if;
 staff:=public.attendance_is_office();
 if not exists(select 1 from public.academic_years y where y.id=c.academic_year_id and p_school_date between y.starts_on and y.ends_on)
 or p_school_date>today then raise exception 'invalid_attendance_date' using errcode='P0001'; end if;
 lock table public.student_class_memberships in share mode;
 perform pg_advisory_xact_lock(hashtextextended('attendance:'||c.academic_year_id||':'||p_class_id||':'||tid||':'||p_school_date,0));
 perform pg_advisory_xact_lock(hashtextextended('attendance-request:'||uid||':'||p_request_id,0));
 -- Revalidate AFTER any wait, including register/request serialization waits.
 if not public.is_approved_school_member() then raise exception 'actor_not_approved' using errcode='P0001'; end if;
 if not public.attendance_can_staff_class(p_class_id,tid) then raise exception 'insufficient_authority' using errcode='P0001'; end if;
 payload_hash:=md5(jsonb_build_object('class',p_class_id,'teacher',tid,'date',p_school_date,'version',p_expected_version,'roster',p_roster_fingerprint,'entries',p_entries,'submit',coalesce(p_submit,false),'reason',p_reason)::text);
 select * into req from public.attendance_requests where actor_user_id=uid and request_id=p_request_id;
 if found then
  if req.payload_hash<>payload_hash then raise exception 'idempotency_conflict' using errcode='P0001'; end if;
  return req.result;
 end if;
 select * into r from public.attendance_registers where academic_year_id=c.academic_year_id and class_id=p_class_id and teacher_user_id=tid and school_date=p_school_date for update;
 if not (staff and r.id is not null) and not exists(select 1 from public.teacher_class_assignments a join public.profiles p on p.id=a.teacher_user_id
  join public.role_assignments z on z.user_id=p.id and z.active and z.role='TEACHER'::public.app_role
  where a.class_id=p_class_id and a.teacher_user_id=tid and a.active and p.account_status='APPROVED') then
  raise exception 'teacher_assignment_required' using errcode='P0001';
 end if;
 if c.is_archived and not (staff and r.id is not null) then raise exception 'attendance_class_archived' using errcode='P0001'; end if;
 if coalesce(r.version,0)<>p_expected_version then raise exception 'version_conflict' using errcode='P0001'; end if;
 if r.status='SUBMITTED' and not staff and clock_timestamp() >= ((r.school_date+1)::timestamp at time zone 'Africa/Tunis') then
  raise exception 'attendance_correction_window_closed' using errcode='P0001';
 end if;
 if r.status='SUBMITTED' and nullif(btrim(p_reason),'') is null then raise exception 'correction_reason_required' using errcode='P0001'; end if;
 if p_reason is not null and char_length(p_reason)>1000 then raise exception 'invalid_correction_reason' using errcode='P0001'; end if;
 fingerprint:=public.attendance_roster_fingerprint(p_class_id,p_school_date);
 if r.status<>'SUBMITTED' or r.id is null then
  if p_roster_fingerprint<>fingerprint then raise exception 'roster_conflict' using errcode='P0001'; end if;
 end if;
 if exists(select 1 from jsonb_array_elements(p_entries) e group by e->>'studentId' having count(*)>1) then raise exception 'duplicate_student' using errcode='P0001'; end if;
 old_state:=jsonb_build_object('status',r.status,'version',coalesce(r.version,0),'entries',coalesce((select jsonb_agg(to_jsonb(e) order by student_id) from public.attendance_entries e where e.register_id=r.id),'[]'::jsonb));
 next_version:=coalesce(r.version,0)+1;
 if r.id is null then
  insert into public.attendance_registers(academic_year_id,class_id,teacher_user_id,school_date) values(c.academic_year_id,p_class_id,tid,p_school_date) returning * into r;
 end if;
 if r.status='DRAFT' then
  delete from public.attendance_entries e where e.register_id=r.id and not exists(select 1 from public.attendance_roster(p_class_id,p_school_date) s where s.student_id=e.student_id);
 end if;
 for item in select value from jsonb_array_elements(p_entries) loop
  if jsonb_typeof(item)<>'object' or not(item ? 'studentId') or not(item ? 'mark')
   or (item->>'mark' is not null and item->>'mark' not in ('PRESENT','ABSENT','LATE','EXCUSED'))
   or char_length(coalesce(item->>'internalComment',''))>1000 then raise exception 'invalid_attendance_entry' using errcode='P0001'; end if;
  begin sid:=(item->>'studentId')::uuid; exception when invalid_text_representation then raise exception 'invalid_student_id' using errcode='P0001'; end;
  if r.status='SUBMITTED' then
   if item->>'mark' is null then raise exception 'submitted_mark_required' using errcode='P0001'; end if;
   select membership_id into mid from public.attendance_entries where register_id=r.id and student_id=sid;
  else
   select membership_id into mid from public.attendance_roster(p_class_id,p_school_date) where student_id=sid;
  end if;
  if mid is null then raise exception 'student_not_in_register_roster' using errcode='P0001'; end if;
  insert into public.attendance_entries(register_id,student_id,membership_id,mark,internal_comment,updated_by)
  values(r.id,sid,mid,item->>'mark',coalesce(item->>'internalComment',''),uid)
  on conflict(register_id,student_id) do update set mark=excluded.mark,
   internal_comment=case when item ? 'internalComment' then excluded.internal_comment else attendance_entries.internal_comment end,
   updated_by=uid,updated_at=clock_timestamp();
  changed:=changed+1;
 end loop;
 if coalesce(p_submit,false) and r.status='DRAFT' then
  if not exists(select 1 from public.attendance_roster(p_class_id,p_school_date)) then raise exception 'empty_attendance_roster' using errcode='P0001'; end if;
  if exists(select 1 from public.attendance_roster(p_class_id,p_school_date) s left join public.attendance_entries e on e.register_id=r.id and e.student_id=s.student_id where e.mark is null) then raise exception 'attendance_incomplete' using errcode='P0001'; end if;
  event_kind:='SUBMITTED';
  update public.attendance_registers set status='SUBMITTED',submitted_at=clock_timestamp(),submitted_by=uid where id=r.id;
 else event_kind:=case when r.status='SUBMITTED' then 'CORRECTED' else 'DRAFT_SAVED' end;
 end if;
 update public.attendance_registers set version=next_version,updated_at=clock_timestamp() where id=r.id;
 insert into public.attendance_events(register_id,register_version,actor_user_id,responsible_teacher_user_id,event_type,reason,before_state,after_state)
 values(r.id,next_version,uid,tid,event_kind,nullif(btrim(p_reason),''),old_state,jsonb_build_object('status',(select status from public.attendance_registers where id=r.id),'version',next_version,'entries',(select jsonb_agg(to_jsonb(e) order by student_id) from public.attendance_entries e where register_id=r.id)));
 if p_submit is true then perform public.pickup_feed_attendance_register(r.id); end if;
 result:=jsonb_build_object('registerId',r.id,'version',next_version,'status',(select status from public.attendance_registers where id=r.id),'requestId',p_request_id);
 insert into public.attendance_requests(actor_user_id,request_id,payload_hash,register_id,result) values(uid,p_request_id,payload_hash,r.id,result);
 return result;
end;
$$;


commit;
