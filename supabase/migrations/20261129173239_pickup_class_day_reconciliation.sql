-- R2: one Pickup-owned, serialized class/day reconciliation path.
begin;

alter table public.pickup_cycles
  drop constraint pickup_cycles_state_check,
  add constraint pickup_cycles_state_check check (state in ('WAITING','PARENT_ARRIVED','RELEASED','CANCELLED')),
  add column cancelled_at timestamptz,
  add column cancelled_by uuid references public.profiles(id) on delete restrict,
  add column cancellation_reason text,
  drop constraint pickup_cycles_check;

alter table public.pickup_cycles
  add constraint pickup_cycles_state_evidence_check check (
    (state='WAITING' and arrival_at is null and arrival_actor_user_id is null and release_at is null and release_actor_user_id is null and collector_id is null and cancelled_at is null and cancelled_by is null and cancellation_reason is null)
    or (state='PARENT_ARRIVED' and arrival_at is not null and arrival_actor_user_id is not null and collector_id is not null and release_at is null and release_actor_user_id is null and cancelled_at is null and cancelled_by is null and cancellation_reason is null)
    or (state='RELEASED' and release_at is not null and release_actor_user_id is not null and collector_id is not null and cancelled_at is null and cancelled_by is null and cancellation_reason is null
      and ((arrival_at is null and arrival_actor_user_id is null) or (arrival_at is not null and arrival_actor_user_id is not null)))
    or (state='CANCELLED' and arrival_at is null and arrival_actor_user_id is null and collector_id is null and release_at is null and release_actor_user_id is null
      and cancelled_at is not null and cancelled_by is not null and char_length(btrim(coalesce(cancellation_reason,''))) between 3 and 500)
  );

drop index public.pickup_cycles_one_open_per_student;
create unique index pickup_cycles_one_open_per_student
  on public.pickup_cycles (student_id) where state in ('WAITING','PARENT_ARRIVED');
drop index public.pickup_cycles_one_per_student_date;
create unique index pickup_cycles_one_active_per_student_date
  on public.pickup_cycles (student_id, school_date) where state in ('WAITING','PARENT_ARRIVED');

alter table public.pickup_events drop constraint pickup_events_action_check;
alter table public.pickup_events add constraint pickup_events_action_check check (action in (
  'CYCLE_PROVISIONED','CYCLE_CANCELLED','ARRIVAL_ANNOUNCED','CHILD_RELEASED',
  'EARLY_DEPARTURE_REQUESTED','EARLY_DEPARTURE_REVIEWED','EARLY_DEPARTURE_COMPLETED',
  'EARLY_DEPARTURE_CANCELLED','OUTAGE_RECONCILED','OUTBOX_DELIVERY_FAILED','OUTBOX_RETRY_QUEUED'
));
alter table public.pickup_events drop constraint pickup_events_prior_state_check;
alter table public.pickup_events add constraint pickup_events_prior_state_check
  check (prior_state is null or prior_state in ('WAITING','PARENT_ARRIVED','RELEASED','CANCELLED'));
alter table public.pickup_events drop constraint pickup_events_new_state_check;
alter table public.pickup_events add constraint pickup_events_new_state_check
  check (new_state is null or new_state in ('WAITING','PARENT_ARRIVED','RELEASED','CANCELLED'));

create or replace function public.pickup_protect_cycle_identity()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if old.state in ('RELEASED','CANCELLED') then
    raise exception 'pickup_cycle_terminal' using errcode='P0001';
  end if;
  if new.cycle_id is distinct from old.cycle_id or new.student_id is distinct from old.student_id
     or new.school_date is distinct from old.school_date or new.class_id is distinct from old.class_id
     or new.academic_year_id is distinct from old.academic_year_id or new.membership_id is distinct from old.membership_id
     or new.dismissal_policy_id is distinct from old.dismissal_policy_id or new.policy_revision is distinct from old.policy_revision
     or new.created_at is distinct from old.created_at then
    raise exception 'pickup_cycle_identity_immutable' using errcode='P0001';
  end if;
  if new.version<>old.version+1 then raise exception 'pickup_cycle_version_must_increment' using errcode='P0001'; end if;
  if not ((old.state='WAITING' and new.state in ('PARENT_ARRIVED','RELEASED','CANCELLED'))
      or (old.state='PARENT_ARRIVED' and new.state='RELEASED')) then
    raise exception 'pickup_cycle_transition_invalid' using errcode='P0001';
  end if;
  if old.state='PARENT_ARRIVED' and (new.arrival_at is distinct from old.arrival_at
     or new.arrival_actor_user_id is distinct from old.arrival_actor_user_id
     or new.collector_id is distinct from old.collector_id) then
    raise exception 'pickup_arrival_evidence_immutable' using errcode='P0001';
  end if;
  if new.state='CANCELLED' and (new.cancelled_at is null or new.cancelled_by is null
     or char_length(btrim(coalesce(new.cancellation_reason,''))) not between 3 and 500) then
    raise exception 'pickup_cancellation_evidence_required' using errcode='P0001';
  end if;
  if new.state<>'CANCELLED' and (new.cancelled_at is not null or new.cancelled_by is not null or new.cancellation_reason is not null) then
    raise exception 'pickup_cancellation_evidence_invalid' using errcode='P0001';
  end if;
  return new;
end $$;

-- Early-departure requests normally keep their original cycle identity. The sole
-- exception is the authorized completion path that records a physical handoff
-- in a new RELEASED cycle after reconciliation cancelled the regular WAITING
-- cycle. Keep that link change constrained to the exact matching cycle pair.
create or replace function public.pickup_touch_early_departure_request()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if old.status in ('REJECTED','CANCELLED','COMPLETED') then
    raise exception 'early_departure_terminal' using errcode='P0001';
  end if;
  if new.id is distinct from old.id or new.student_id is distinct from old.student_id
     or new.membership_id is distinct from old.membership_id
     or new.school_date is distinct from old.school_date
     or new.requested_by is distinct from old.requested_by
     or new.collector_id is distinct from old.collector_id
     or new.reason is distinct from old.reason
     or new.requested_pickup_at is distinct from old.requested_pickup_at
     or new.created_at is distinct from old.created_at then
    raise exception 'early_departure_identity_immutable' using errcode='P0001';
  end if;
  if new.cycle_id is distinct from old.cycle_id and not (
    old.status='APPROVED' and new.status='COMPLETED'
    and public.pickup_actor_can_confirm_release()
    and exists (
      select 1 from public.pickup_cycles released
      where released.cycle_id=new.cycle_id and released.state='RELEASED'
        and released.student_id=old.student_id and released.school_date=old.school_date
        and released.membership_id=old.membership_id and released.collector_id=old.collector_id
    )
    and exists (
      select 1 from public.pickup_cycles cancelled
      where cancelled.cycle_id=old.cycle_id and cancelled.state='CANCELLED'
        and cancelled.student_id=old.student_id and cancelled.school_date=old.school_date
        and cancelled.membership_id=old.membership_id
    )
  ) then
    raise exception 'early_departure_identity_immutable' using errcode='P0001';
  end if;
  if new.version<>old.version+1 then
    raise exception 'early_departure_version_must_increment' using errcode='P0001';
  end if;
  if not (
    (old.status='PENDING' and new.status in ('APPROVED','REJECTED','CANCELLED'))
    or (old.status='APPROVED' and new.status in ('COMPLETED','CANCELLED'))
  ) then
    raise exception 'early_departure_transition_invalid' using errcode='P0001';
  end if;
  new.updated_at:=clock_timestamp();
  return new;
end $$;

-- Ordinary new cycles still begin WAITING. A security-definer early-departure
-- handoff may create a separate RELEASED row only when its approved request
-- points to a matching CANCELLED regular cycle and the actor has live release authority.
create or replace function public.pickup_validate_new_cycle()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.state='WAITING' then
    if new.version<>1 or new.arrival_at is not null or new.arrival_actor_user_id is not null
       or new.collector_id is not null or new.release_at is not null or new.release_actor_user_id is not null
       or new.cancelled_at is not null or new.cancelled_by is not null or new.cancellation_reason is not null then
      raise exception 'pickup_cycle_must_start_waiting' using errcode='P0001';
    end if;
  elsif new.state='RELEASED' then
    if new.version<>1 or new.arrival_at is not null or new.arrival_actor_user_id is not null
       or new.release_at is null or new.release_actor_user_id is distinct from auth.uid()
       or new.collector_id is null or new.cancelled_at is not null or new.cancelled_by is not null
       or new.cancellation_reason is not null or not public.pickup_actor_can_confirm_release()
       or not exists (
         select 1 from public.pickup_cycles c
         join public.early_departure_requests ed on ed.cycle_id=c.cycle_id
         where c.state='CANCELLED' and c.student_id=new.student_id and c.school_date=new.school_date
           and c.class_id=new.class_id and c.academic_year_id=new.academic_year_id
           and c.membership_id=new.membership_id and c.dismissal_policy_id=new.dismissal_policy_id
           and c.policy_revision=new.policy_revision and ed.status='APPROVED'
           and ed.student_id=new.student_id and ed.school_date=new.school_date
           and ed.membership_id=new.membership_id and ed.collector_id=new.collector_id
       ) then
      raise exception 'pickup_cycle_terminal_handoff_requires_approved_early_departure' using errcode='P0001';
    end if;
  else
    raise exception 'pickup_cycle_must_start_waiting' using errcode='P0001';
  end if;

  if not exists (
    select 1 from public.student_class_memberships m
    where m.id=new.membership_id and m.student_id=new.student_id
      and m.class_id=new.class_id and m.academic_year_id=new.academic_year_id
      and m.started_at<=new.school_date
      and (m.ended_at is null or m.ended_at>=new.school_date)
      and (m.status='ACTIVE' or m.ended_at is not null)
  ) then
    raise exception 'pickup_cycle_membership_mismatch' using errcode='P0001';
  end if;
  if new.state='WAITING' and not exists (
    select 1 from public.dismissal_policies d
    where d.id=new.dismissal_policy_id and d.revision=new.policy_revision
      and d.active and d.weekday=extract(dow from new.school_date)::smallint
      and d.effective_from<=new.school_date
      and (d.effective_until is null or d.effective_until>=new.school_date)
      and (d.class_id is null or d.class_id=new.class_id)
  ) then
    raise exception 'pickup_cycle_policy_mismatch' using errcode='P0001';
  end if;
  return new;
end $$;

create or replace function public.reconcile_pickup_class_day(p_class_id uuid,p_school_date date)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
  v_actor uuid:=auth.uid(); v_role public.app_role; v_cycle public.pickup_cycles%rowtype;
  v_sched jsonb; v_elig record; v_cancelled integer:=0; v_created integer:=0;
  v_request uuid; v_reason text; v_school_date date:=(clock_timestamp() at time zone 'Africa/Tunis')::date;
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  if p_class_id is null or p_school_date is null then raise exception 'invalid_pickup_request' using errcode='P0001'; end if;
  if p_school_date<>v_school_date then
    return jsonb_build_object('ok',true,'classId',p_class_id,'schoolDate',p_school_date,'createdCount',0,'cancelledCount',0,'historicalDateSkipped',true);
  end if;
  perform pg_advisory_xact_lock(hashtextextended('pickup-reconcile:'||p_class_id::text||':'||p_school_date::text,0));
  select r.role into v_role from public.role_assignments r join public.profiles p on p.id=r.user_id
   where r.user_id=v_actor and r.active and p.account_status='APPROVED'
   order by case r.role when 'APP_ADMIN' then 0 when 'MANAGER' then 1 when 'ADMINISTRATIVE_PERSONNEL' then 2 when 'TEACHER' then 3 else 4 end,r.id limit 1;
  if v_role is null then raise exception 'actor_not_approved' using errcode='P0001'; end if;

  for v_cycle in select c.* from public.pickup_cycles c
    where c.class_id=p_class_id and c.school_date=p_school_date and c.state='WAITING'
    order by c.student_id for update
  loop
    select * into v_elig from public.get_pickup_student_eligibility(v_cycle.student_id,p_school_date);
    v_sched:=public.pickup_resolve_schedule(v_cycle.student_id,p_school_date);
    if coalesce(v_elig.eligible,false) and v_elig.class_id=p_class_id and v_elig.academic_year_id=v_cycle.academic_year_id
       and v_elig.membership_id=v_cycle.membership_id and v_elig.attendance_mark in ('PRESENT','LATE')
       and v_sched->>'status'='AVAILABLE' and (v_sched->>'classId')::uuid=p_class_id
       and (v_sched->>'membershipId')::uuid=v_cycle.membership_id
       and not exists(select 1 from public.early_departure_requests d where d.student_id=v_cycle.student_id
         and d.school_date=p_school_date and d.status in ('APPROVED','COMPLETED'))
       and v_cycle.dismissal_policy_id=(v_sched->>'dismissalPolicyId')::uuid
       and v_cycle.policy_revision=(v_sched->>'policyRevision')::integer then
      continue;
    end if;
    v_reason:=case
      when exists(select 1 from public.early_departure_requests d where d.student_id=v_cycle.student_id and d.school_date=p_school_date and d.status in ('APPROVED','COMPLETED')) then 'early_departure_approved_or_completed'
      when not coalesce(v_elig.eligible,false) or v_elig.attendance_mark not in ('PRESENT','LATE') then 'attendance_not_pickup_eligible'
      when v_sched->>'status' is distinct from 'AVAILABLE' then 'dismissal_schedule_unavailable'
      else 'class_membership_or_schedule_changed' end;
    v_request:=gen_random_uuid();
    update public.pickup_cycles set state='CANCELLED',version=version+1,cancelled_at=clock_timestamp(),cancelled_by=v_actor,cancellation_reason=v_reason
     where cycle_id=v_cycle.cycle_id returning * into v_cycle;
    insert into public.pickup_events(actor_user_id,actor_role,student_id,cycle_id,class_id,action,prior_state,new_state,prior_version,new_version,request_id,reason)
     values(v_actor,v_role,v_cycle.student_id,v_cycle.cycle_id,p_class_id,'CYCLE_CANCELLED','WAITING','CANCELLED',v_cycle.version-1,v_cycle.version,v_request,v_reason);
    v_cancelled:=v_cancelled+1;
  end loop;

  for v_elig in
    select e.student_id,e.membership_id,m.academic_year_id from public.attendance_entries e
      join public.student_class_memberships m on m.id=e.membership_id and m.student_id=e.student_id and m.class_id=p_class_id
      join public.attendance_registers r on r.id=e.register_id and r.status='SUBMITTED' and r.school_date=p_school_date and r.class_id=p_class_id
      join public.students s on s.id=e.student_id and s.status='ACTIVE'
     where e.mark in ('PRESENT','LATE') order by e.student_id
  loop
    v_sched:=public.pickup_resolve_schedule(v_elig.student_id,p_school_date);
    select * into v_elig from public.get_pickup_student_eligibility(v_elig.student_id,p_school_date);
    if not coalesce(v_elig.eligible,false) or v_elig.class_id<>p_class_id or v_elig.attendance_mark not in ('PRESENT','LATE')
       or v_sched->>'status'<>'AVAILABLE' or (v_sched->>'classId')::uuid<>p_class_id
       or (v_sched->>'membershipId')::uuid<>v_elig.membership_id
       or exists(select 1 from public.early_departure_requests d where d.student_id=v_elig.student_id
         and d.school_date=p_school_date and d.status in ('APPROVED','COMPLETED')) then continue; end if;
    if exists(select 1 from public.pickup_cycles c where c.student_id=v_elig.student_id and c.school_date=p_school_date and c.state in ('WAITING','PARENT_ARRIVED','RELEASED')) then continue; end if;
    insert into public.pickup_cycles(student_id,school_date,class_id,academic_year_id,membership_id,dismissal_policy_id,policy_revision,state,version)
     values(v_elig.student_id,p_school_date,p_class_id,v_elig.academic_year_id,v_elig.membership_id,
       (v_sched->>'dismissalPolicyId')::uuid,(v_sched->>'policyRevision')::integer,'WAITING',1)
     on conflict do nothing returning * into v_cycle;
    if v_cycle.cycle_id is not null then
      insert into public.pickup_events(actor_user_id,actor_role,student_id,cycle_id,class_id,action,prior_state,new_state,prior_version,new_version,request_id)
       values(v_actor,v_role,v_cycle.student_id,v_cycle.cycle_id,p_class_id,'CYCLE_PROVISIONED',null,'WAITING',null,1,v_cycle.cycle_id);
      v_created:=v_created+1;
    end if;
  end loop;
  return jsonb_build_object('ok',true,'classId',p_class_id,'schoolDate',p_school_date,'createdCount',v_created,'cancelledCount',v_cancelled);
end $$;
revoke all on function public.reconcile_pickup_class_day(uuid,date) from public,anon,authenticated;

create or replace function public.pickup_reconcile_policy_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_date date:=(clock_timestamp() at time zone 'Africa/Tunis')::date; v_class uuid;
begin
  if auth.uid() is null then return new; end if;
  if not public.pickup_actor_is_app_admin() then return new; end if;
  if (tg_op='UPDATE' and old.active is not distinct from new.active and old.opens_at is not distinct from new.opens_at and old.closes_at is not distinct from new.closes_at) then return new; end if;
  if extract(dow from v_date)::smallint<>new.weekday or v_date<new.effective_from or (new.effective_until is not null and v_date>new.effective_until) then return new; end if;
  if new.class_id is not null then
    perform public.reconcile_pickup_class_day(new.class_id,v_date);
  else
    for v_class in select c.id from public.school_classes c join public.academic_years y on y.id=c.academic_year_id
      where not c.is_archived and v_date between y.starts_on and y.ends_on order by c.id
    loop perform public.reconcile_pickup_class_day(v_class,v_date); end loop;
  end if;
  return new;
end $$;
create trigger pickup_policy_reconcile_after_change after insert or update on public.dismissal_policies
for each row execute function public.pickup_reconcile_policy_change();

create or replace function public.pickup_reconcile_timing_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and public.pickup_actor_can_manage_class_timing(new.class_id)
    and new.school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date then
   perform public.reconcile_pickup_class_day(new.class_id,new.school_date);
 end if;
 return new;
end $$;
create trigger pickup_timing_reconcile_after_change after insert or update on public.class_session_timing_overrides
for each row execute function public.pickup_reconcile_timing_change();

create or replace function public.pickup_reconcile_early_departure_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_class uuid;
begin
 if auth.uid() is null or new.status is not distinct from old.status then return new; end if;
 select m.class_id into v_class from public.student_class_memberships m where m.id=new.membership_id;
 if v_class is not null then perform public.reconcile_pickup_class_day(v_class,new.school_date); end if;
 return new;
end $$;
create trigger pickup_early_departure_reconcile_after_status after update of status on public.early_departure_requests
for each row execute function public.pickup_reconcile_early_departure_change();
revoke all on function public.pickup_reconcile_policy_change() from public,anon,authenticated;
revoke all on function public.pickup_reconcile_timing_change() from public,anon,authenticated;
revoke all on function public.pickup_reconcile_early_departure_change() from public,anon,authenticated;

-- Complete an approved early departure without converting its CANCELLED regular cycle into a handoff.
create or replace function public.complete_early_departure_release(
  p_early_departure_id uuid,
  p_collector_id uuid,
  p_request_id uuid,
  p_expected_version integer,
  p_in_person_verified boolean,
  p_handoff_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_role public.app_role;
  v_now timestamptz := clock_timestamp();
  v_school_date date := (v_now at time zone 'Africa/Tunis')::date;
  v_ed public.early_departure_requests%rowtype;
  v_cycle public.pickup_cycles%rowtype;
  v_prior_cycle_state text := null;
  v_prior_cycle_version integer := null;
  v_saved public.pickup_requests%rowtype;
  v_handoff_notes text := nullif(btrim(coalesce(p_handoff_notes, '')), '');
  v_payload jsonb;
  v_digest_schema text;
  v_hash text;
  v_elig record;
  v_register_id uuid;
  v_membership_id uuid;
  v_revoked boolean := false;
  v_result jsonb;
begin
  if p_in_person_verified is distinct from true then
    raise exception 'attestation_required' using errcode = 'P0001';
  end if;
  if p_early_departure_id is null then raise exception 'invalid_pickup_request' using errcode = 'P0001'; end if;

  select * into v_ed from public.early_departure_requests where id = p_early_departure_id for update;
  if not found then raise exception 'early_departure_not_found' using errcode = 'P0001'; end if;

  -- Lock matching same-day cycle before profiles/attendance locks to match release_pupil lock ordering.
  select * into v_cycle from public.pickup_cycles c
   where c.student_id = v_ed.student_id and c.school_date = v_ed.school_date
   for update;
  if found then
    v_prior_cycle_state := v_cycle.state;
    v_prior_cycle_version := v_cycle.version;
  end if;

  if v_actor is null then raise exception 'actor_unauthenticated' using errcode = 'P0001'; end if;
  if p_collector_id is null or p_request_id is null or p_expected_version is null or p_expected_version <= 0 then
    raise exception 'invalid_pickup_request' using errcode = 'P0001';
  end if;
  if v_handoff_notes is not null and char_length(v_handoff_notes) > 500 then
    raise exception 'invalid_pickup_request' using errcode = 'P0001';
  end if;

  v_payload := jsonb_build_object(
    'action', 'COMPLETE',
    'earlyDepartureId', p_early_departure_id,
    'collectorId', p_collector_id,
    'expectedVersion', p_expected_version,
    'inPersonVerified', p_in_person_verified,
    'handoffNotes', v_handoff_notes
  );
  select n.nspname into v_digest_schema from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pgcrypto';
  if v_digest_schema is null then raise exception 'pickup_crypto_unavailable' using errcode = 'P0001'; end if;
  execute format('select encode(%I.digest($1, $2), ''hex'')', v_digest_schema)
    into v_hash using convert_to(v_payload::text, 'UTF8'), 'sha256';

  perform pg_advisory_xact_lock(hashtextextended('pickup-request:' || v_actor::text || ':' || p_request_id::text, 0));

  -- Enforce live approval, role, and revocation status BEFORE idempotent replay lookup.
  perform 1 from public.profiles p where p.id = v_actor and p.account_status = 'APPROVED' for share;
  if not found then raise exception 'pickup_release_authority_required' using errcode = 'P0001'; end if;

  select r.role into v_actor_role from public.role_assignments r
   where r.user_id = v_actor and r.active
     and r.role in ('APP_ADMIN'::public.app_role, 'MANAGER'::public.app_role,
                    'ADMINISTRATIVE_PERSONNEL'::public.app_role)
   order by case r.role when 'APP_ADMIN' then 1 when 'MANAGER' then 2 else 3 end
   limit 1 for share;
  if not found then raise exception 'pickup_release_authority_required' using errcode = 'P0001'; end if;

  select rev.is_revoked into v_revoked from public.pickup_release_revocations rev
   where rev.target_user_id = v_actor for share;
  if coalesce(v_revoked, false) then raise exception 'pickup_release_authority_revoked' using errcode = 'P0001'; end if;

  select * into v_saved from public.pickup_requests r
   where r.actor_user_id = v_actor and r.request_id = p_request_id;
  if found then
    if v_saved.operation_type <> 'EARLY_DEPARTURE' or v_saved.payload_hash <> v_hash then
      raise exception 'idempotency_conflict' using errcode = 'P0001';
    end if;
    return v_saved.result || jsonb_build_object('replayed', true);
  end if;

  if v_ed.status = 'COMPLETED' or (v_cycle.cycle_id is not null and v_cycle.state = 'RELEASED') then
    v_result := jsonb_build_object(
      'ok', false, 'code', 'already_released', 'earlyDepartureId', v_ed.id,
      'cycleId', v_cycle.cycle_id, 'status', v_ed.status, 'version', v_ed.version,
      'requestId', p_request_id, 'replayed', false
    );
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'EARLY_DEPARTURE', v_hash, v_result);
    return v_result;
  elsif v_ed.status in ('REJECTED', 'CANCELLED') then
    v_result := jsonb_build_object(
      'ok', false, 'code', 'early_departure_terminal', 'earlyDepartureId', v_ed.id,
      'status', v_ed.status, 'version', v_ed.version, 'requestId', p_request_id, 'replayed', false
    );
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'EARLY_DEPARTURE', v_hash, v_result);
    return v_result;
  elsif v_ed.status = 'PENDING' then
    v_result := jsonb_build_object(
      'ok', false, 'code', 'early_departure_not_approved', 'earlyDepartureId', v_ed.id,
      'status', v_ed.status, 'version', v_ed.version, 'requestId', p_request_id, 'replayed', false
    );
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'EARLY_DEPARTURE', v_hash, v_result);
    return v_result;
  elsif v_ed.version <> p_expected_version then
    v_result := jsonb_build_object(
      'ok', false, 'code', 'version_conflict', 'earlyDepartureId', v_ed.id,
      'status', v_ed.status, 'version', v_ed.version, 'requestId', p_request_id, 'replayed', false
    );
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'EARLY_DEPARTURE', v_hash, v_result);
    return v_result;
  end if;

  if v_ed.school_date is distinct from v_school_date then
    raise exception 'cycle_date_mismatch' using errcode = 'P0001';
  end if;

  if p_collector_id is distinct from v_ed.collector_id then
    raise exception 'collector_invalid' using errcode = 'P0001';
  end if;
  perform 1 from public.authorized_pickup_persons person
   where person.id = p_collector_id and person.student_id = v_ed.student_id
     and person.verified_by is not null and person.verified_at is not null
     and person.valid_from <= v_school_date and person.valid_until >= v_school_date
     and person.revoked_at is null
   for share;
  if not found then
    raise exception 'collector_invalid' using errcode = 'P0001';
  end if;

  select * into v_elig from public.get_pickup_student_eligibility(v_ed.student_id, v_ed.school_date);
  if not coalesce(v_elig.eligible, false)
     or v_elig.membership_id is distinct from v_ed.membership_id then
    raise exception 'attendance_ineligible' using errcode = 'P0001';
  end if;
  v_register_id := v_elig.register_id;
  v_membership_id := v_elig.membership_id;

  if exists (
    select 1 from public.school_calendar_events e
     where e.category in ('CLOSURE', 'HOLIDAY') and e.status = 'SCHEDULED'
       and v_school_date between e.start_date and e.end_date
       and (
         e.audience_mode = 'WHOLE_SCHOOL'
         or exists (
           select 1 from public.school_calendar_event_targets t
            where t.event_id = e.id and t.class_id = v_elig.class_id
         )
       )
  ) then
    raise exception 'schedule_unavailable' using errcode = 'P0001';
  end if;

  perform 1 from public.attendance_registers ar
   where ar.id = v_register_id and ar.status = 'SUBMITTED'
   for share;
  if not found then raise exception 'attendance_ineligible' using errcode = 'P0001'; end if;

  perform 1 from public.attendance_entries ae
   where ae.register_id = v_register_id and ae.student_id = v_ed.student_id
     and ae.membership_id = v_membership_id and ae.mark in ('PRESENT', 'LATE')
   for share;
  if not found then raise exception 'attendance_ineligible' using errcode = 'P0001'; end if;

  select * into v_elig from public.get_pickup_student_eligibility(v_ed.student_id, v_ed.school_date);
  if not coalesce(v_elig.eligible, false)
     or v_elig.membership_id is distinct from v_ed.membership_id
     or v_elig.register_id is distinct from v_register_id
     or v_elig.attendance_mark not in ('PRESENT', 'LATE') then
    raise exception 'attendance_ineligible' using errcode = 'P0001';
  end if;

  -- An approved departure cancels a still-WAITING regular cycle. Preserve that history and
  -- create a separate RELEASED cycle only after the physical handoff is confirmed here.
  if v_cycle.cycle_id is not null and v_cycle.state = 'CANCELLED' then
    v_prior_cycle_state := null;
    v_prior_cycle_version := null;
    insert into public.pickup_cycles(
      cycle_id,student_id,school_date,class_id,academic_year_id,membership_id,
      dismissal_policy_id,policy_revision,state,version,collector_id,release_at,release_actor_user_id
    ) values (
      gen_random_uuid(),v_cycle.student_id,v_cycle.school_date,v_cycle.class_id,v_cycle.academic_year_id,
      v_cycle.membership_id,v_cycle.dismissal_policy_id,v_cycle.policy_revision,'RELEASED',1,
      p_collector_id,v_now,v_actor
    ) returning * into v_cycle;
  elsif v_cycle.cycle_id is not null then
    update public.pickup_cycles
       set state = 'RELEASED',
           version = version + 1,
           collector_id = coalesce(v_cycle.collector_id, p_collector_id),
           release_at = v_now,
           release_actor_user_id = v_actor
     where cycle_id = v_cycle.cycle_id
     returning * into v_cycle;
  end if;

  update public.early_departure_requests
     set status = 'COMPLETED',
         cycle_id = case when v_cycle.cycle_id is not null then v_cycle.cycle_id else v_ed.cycle_id end,
         completed_at = v_now,
         released_by_user_id = v_actor,
         handoff_notes = v_handoff_notes,
         version = version + 1
   where id = p_early_departure_id
   returning * into v_ed;

  v_result := jsonb_build_object(
    'ok', true,
    'code', 'early_departure_completed',
    'earlyDepartureId', v_ed.id,
    'studentId', v_ed.student_id,
    'cycleId', v_cycle.cycle_id,
    'schoolDate', v_ed.school_date,
    'status', v_ed.status,
    'version', v_ed.version,
    'cycleState', v_cycle.state,
    'cycleVersion', v_cycle.version,
    'requestId', p_request_id,
    'occurredAt', v_now,
    'replayed', false
  );
  insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
    values(v_actor, p_request_id, 'EARLY_DEPARTURE', v_hash, v_result);
  insert into public.pickup_events(
    actor_user_id, actor_role, student_id, cycle_id, class_id, action,
    prior_state, new_state, prior_version, new_version, collector_id, request_id, reason, occurred_at
  ) values (
    v_actor, v_actor_role, v_ed.student_id, v_cycle.cycle_id, v_elig.class_id,
    'EARLY_DEPARTURE_COMPLETED', v_prior_cycle_state, v_cycle.state, v_prior_cycle_version, v_cycle.version,
    p_collector_id, p_request_id, v_handoff_notes, v_now
  );
  insert into public.notification_outbox(event_type, source_id, payload, created_at)
    values('pickup.early_departure_completed', v_ed.id, jsonb_build_object(
      'earlyDepartureId', v_ed.id, 'studentId', v_ed.student_id, 'classId', v_elig.class_id,
      'cycleId', v_cycle.cycle_id, 'requestId', p_request_id
    ), v_now);
  return v_result;
end;
$$;

-- Only show active custody and completed handoffs on live boards; cancelled history remains auditable.
create or replace function public.release_pupil(
  p_cycle_id uuid,
  p_collector_id uuid,
  p_request_id uuid,
  p_expected_version integer,
  p_in_person_verified boolean,
  p_handoff_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_role public.app_role;
  v_cycle public.pickup_cycles%rowtype;
  v_saved public.pickup_requests%rowtype;
  v_hash text;
  v_payload jsonb;
  v_digest_schema text;
  v_now timestamptz := clock_timestamp();
  v_school_date date := (clock_timestamp() at time zone 'Africa/Tunis')::date;
  v_schedule jsonb;
  v_elig record;
  v_register_id uuid;
  v_membership_id uuid;
  v_result jsonb;
  v_revoked boolean := false;
begin
  if p_in_person_verified is distinct from true then
    raise exception 'attestation_required' using errcode = 'P0001';
  end if;
  if p_cycle_id is null then raise exception 'invalid_pickup_request' using errcode = 'P0001'; end if;

  select * into v_cycle from public.pickup_cycles where cycle_id = p_cycle_id for update;
  if not found then raise exception 'pickup_cycle_not_found' using errcode = 'P0001'; end if;
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode = 'P0001'; end if;
  if p_collector_id is null or p_request_id is null or p_expected_version is null or p_expected_version <= 0 then
    raise exception 'invalid_pickup_request' using errcode = 'P0001';
  end if;

  v_payload := jsonb_build_object(
    'cycleId', p_cycle_id, 'collectorId', p_collector_id,
    'expectedVersion', p_expected_version, 'inPersonVerified', p_in_person_verified,
    'handoffNotes', p_handoff_notes
  );
  select n.nspname into v_digest_schema from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pgcrypto';
  if v_digest_schema is null then raise exception 'pickup_crypto_unavailable' using errcode = 'P0001'; end if;
  execute format('select encode(%I.digest($1, $2), ''hex'')', v_digest_schema)
    into v_hash using convert_to(v_payload::text, 'UTF8'), 'sha256';

  perform pg_advisory_xact_lock(hashtextextended('pickup-request:' || v_actor::text || ':' || p_request_id::text, 0));

  -- G5-B: Live actor approval, role, and revocation checks MUST run before idempotent replay lookup.
  perform 1 from public.profiles p where p.id = v_actor and p.account_status = 'APPROVED' for share;
  if not found then raise exception 'pickup_release_authority_required' using errcode = 'P0001'; end if;

  select r.role into v_actor_role from public.role_assignments r
   where r.user_id = v_actor and r.active
     and r.role in ('APP_ADMIN'::public.app_role, 'MANAGER'::public.app_role,
                    'ADMINISTRATIVE_PERSONNEL'::public.app_role)
   order by case r.role when 'APP_ADMIN' then 1 when 'MANAGER' then 2 else 3 end
   limit 1 for share;
  if not found then raise exception 'pickup_release_authority_required' using errcode = 'P0001'; end if;

  select rev.is_revoked into v_revoked from public.pickup_release_revocations rev
   where rev.target_user_id = v_actor for share;
  if coalesce(v_revoked, false) then raise exception 'pickup_release_authority_revoked' using errcode = 'P0001'; end if;

  select * into v_saved from public.pickup_requests r
   where r.actor_user_id = v_actor and r.request_id = p_request_id;
  if found then
    if v_saved.operation_type <> 'RELEASE' or v_saved.payload_hash <> v_hash then
      raise exception 'idempotency_conflict' using errcode = 'P0001';
    end if;
    return v_saved.result || jsonb_build_object('replayed', true);
  end if;

  if v_cycle.state = 'WAITING' then
    v_result := jsonb_build_object('ok', false, 'code', 'arrival_required', 'cycleId', v_cycle.cycle_id,
      'state', v_cycle.state, 'version', v_cycle.version, 'requestId', p_request_id, 'replayed', false);
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'RELEASE', v_hash, v_result);
    return v_result;
  elsif v_cycle.state = 'RELEASED' then
    v_result := jsonb_build_object('ok', false, 'code', 'already_released', 'cycleId', v_cycle.cycle_id,
      'state', v_cycle.state, 'version', v_cycle.version, 'requestId', p_request_id, 'replayed', false);
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'RELEASE', v_hash, v_result);
    return v_result;
  elsif v_cycle.version <> p_expected_version then
    v_result := jsonb_build_object('ok', false, 'code', 'version_conflict', 'cycleId', v_cycle.cycle_id,
      'state', v_cycle.state, 'version', v_cycle.version, 'requestId', p_request_id, 'replayed', false);
    insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
      values(v_actor, p_request_id, 'RELEASE', v_hash, v_result);
    return v_result;
  end if;

  if v_cycle.state <> 'PARENT_ARRIVED' then raise exception 'arrival_required' using errcode = 'P0001'; end if;

  -- R2: retain a valid announced arrival across policy revision replacement; current-day schedule must remain available for the same class and membership.
  if v_cycle.school_date is distinct from v_school_date then
    raise exception 'cycle_date_mismatch' using errcode = 'P0001';
  end if;
  v_schedule := public.pickup_resolve_schedule(v_cycle.student_id, v_cycle.school_date);
  if v_schedule->>'status' <> 'AVAILABLE'
     or (v_schedule->>'membershipId')::uuid is distinct from v_cycle.membership_id
     or (v_schedule->>'classId')::uuid is distinct from v_cycle.class_id then
    raise exception 'schedule_unavailable' using errcode = 'P0001';
  end if;

  perform 1 from public.authorized_pickup_persons person
   where person.id = p_collector_id and person.student_id = v_cycle.student_id
     and person.verified_by is not null and person.verified_at is not null
     and person.valid_from <= v_school_date and person.valid_until >= v_school_date
     and person.revoked_at is null
   for share;
  if not found or v_cycle.collector_id is distinct from p_collector_id then
    raise exception 'collector_invalid' using errcode = 'P0001';
  end if;

  select * into v_elig from public.get_pickup_student_eligibility(v_cycle.student_id, v_cycle.school_date);
  if not coalesce(v_elig.eligible, false)
     or v_elig.membership_id is distinct from v_cycle.membership_id
     or v_elig.class_id is distinct from v_cycle.class_id then
    raise exception 'attendance_ineligible' using errcode = 'P0001';
  end if;
  v_register_id := v_elig.register_id;
  v_membership_id := v_elig.membership_id;

  perform 1 from public.attendance_registers ar
   where ar.id = v_register_id and ar.status = 'SUBMITTED'
   for share;
  if not found then raise exception 'attendance_ineligible' using errcode = 'P0001'; end if;
  perform 1 from public.attendance_entries ae
   where ae.register_id = v_register_id and ae.student_id = v_cycle.student_id
     and ae.membership_id = v_membership_id and ae.mark in ('PRESENT', 'LATE')
   for share;
  if not found then raise exception 'attendance_ineligible' using errcode = 'P0001'; end if;

  select * into v_elig from public.get_pickup_student_eligibility(v_cycle.student_id, v_cycle.school_date);
  if not coalesce(v_elig.eligible, false)
     or v_elig.membership_id is distinct from v_cycle.membership_id
     or v_elig.class_id is distinct from v_cycle.class_id
     or v_elig.register_id is distinct from v_register_id
     or v_elig.attendance_mark not in ('PRESENT', 'LATE') then
    raise exception 'attendance_ineligible' using errcode = 'P0001';
  end if;

  update public.pickup_cycles
     set state = 'RELEASED', version = version + 1,
         release_at = v_now, release_actor_user_id = v_actor
   where cycle_id = p_cycle_id
   returning * into v_cycle;
  v_result := jsonb_build_object('ok', true, 'code', 'pupil_released', 'cycleId', v_cycle.cycle_id,
    'studentId', v_cycle.student_id, 'state', v_cycle.state, 'version', v_cycle.version,
    'requestId', p_request_id, 'occurredAt', v_now, 'replayed', false);
  insert into public.pickup_requests(actor_user_id, request_id, operation_type, payload_hash, result)
    values(v_actor, p_request_id, 'RELEASE', v_hash, v_result);
  insert into public.pickup_events(actor_user_id, actor_role, student_id, cycle_id, class_id, action,
    prior_state, new_state, prior_version, new_version, collector_id, request_id, reason, occurred_at)
    values(v_actor, v_actor_role, v_cycle.student_id, v_cycle.cycle_id, v_cycle.class_id, 'CHILD_RELEASED',
      'PARENT_ARRIVED', 'RELEASED', p_expected_version, v_cycle.version, p_collector_id, p_request_id,
      p_handoff_notes, v_now);
  insert into public.notification_outbox(event_type, source_id, payload, created_at)
    values('pickup.child_released', v_cycle.cycle_id, jsonb_build_object(
      'cycleId', v_cycle.cycle_id, 'studentId', v_cycle.student_id, 'classId', v_cycle.class_id,
      'requestId', p_request_id
    ), v_now);
  return v_result;
end;
$$;
create or replace function public.get_pickup_parent_board()
returns table (
  cycle_id uuid, student_id uuid, student_label text, class_id uuid, class_label text,
  state text, version integer, school_date date, window_start timestamptz, window_end timestamptz,
  eligible boolean, eligibility_reason text, collectors jsonb,
  arrival_at timestamptz, arrival_actor_label text, collector_label text,
  release_at timestamptz, release_actor_label text,
  can_announce_arrival boolean, can_confirm_release boolean, schedule_available boolean,
  early_departure jsonb
)
language plpgsql stable security definer set search_path = public, pg_temp
as $$
declare v_actor uuid := auth.uid(); v_date date := (clock_timestamp() at time zone 'Africa/Tunis')::date;
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.profiles p join public.role_assignments r on r.user_id = p.id
    where p.id = v_actor and p.account_status = 'APPROVED' and r.active and r.role = 'PARENT'::public.app_role) then
    raise exception 'pickup_parent_required' using errcode = 'P0001';
  end if;
  return query
  with scoped_cycles as materialized (
    select c.cycle_id, c.student_id, s.full_name as student_name, c.class_id, cl.name as class_name,
      c.state, c.version, c.school_date, c.dismissal_policy_id, c.policy_revision, c.membership_id,
      c.arrival_at, c.arrival_actor_user_id, c.collector_id, c.release_at, c.release_actor_user_id
    from public.pickup_cycles c
    join public.students s on s.id = c.student_id and s.status = 'ACTIVE'
    join public.school_classes cl on cl.id = c.class_id
    where c.school_date = v_date and c.state <> 'CANCELLED'
      and exists(select 1 from public.parent_child_links l
        where l.parent_user_id = v_actor and l.student_id = c.student_id and l.active and l.verified_by is not null)
  )
  select sc.cycle_id, sc.student_id, sc.student_name, sc.class_id, sc.class_name, sc.state, sc.version, sc.school_date,
    case when sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id then ((sc.school_date + (sched.sch->>'opensAt')::time) at time zone 'Africa/Tunis') end,
    case when sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id then ((sc.school_date + (sched.sch->>'closesAt')::time) at time zone 'Africa/Tunis') end,
    coalesce(el.eligible, false), coalesce(el.reason_code, 'eligibility_unavailable'),
    coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'displayName', p.display_name, 'relationshipLabel', p.relationship_label, 'validUntil', p.valid_until) order by p.display_name, p.id)
      from public.authorized_pickup_persons p where p.student_id = sc.student_id and p.verified_by is not null
       and p.verified_at is not null and p.valid_from <= v_date and p.valid_until >= v_date and p.revoked_at is null), '[]'::jsonb),
    sc.arrival_at, coalesce(arr.full_name, arr.username), coalesce(person.display_name, ''),
    sc.release_at, coalesce(rel.full_name, rel.username),
    (sc.state = 'WAITING' and coalesce(el.eligible, false) and sched.sch->>'status' = 'AVAILABLE'
      and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id
      and clock_timestamp() >= ((sc.school_date + (sched.sch->>'opensAt')::time) at time zone 'Africa/Tunis')
      and clock_timestamp() < ((sc.school_date + (sched.sch->>'closesAt')::time) at time zone 'Africa/Tunis')
      and exists(select 1 from public.authorized_pickup_persons p where p.student_id = sc.student_id
        and p.verified_by is not null and p.verified_at is not null and p.valid_from <= v_date
        and p.valid_until >= v_date and p.revoked_at is null)
      and public.pickup_parent_can_announce_arrival(sc.student_id,
        (select p.id from public.authorized_pickup_persons p where p.student_id = sc.student_id
          and p.verified_by is not null and p.verified_at is not null and p.valid_from <= v_date
          and p.valid_until >= v_date and p.revoked_at is null order by p.display_name, p.id limit 1), v_date)),
    false,
    (sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id),
    ed_proj.early_departure
  from scoped_cycles sc
  left join public.profiles arr on arr.id = sc.arrival_actor_user_id
  left join public.profiles rel on rel.id = sc.release_actor_user_id
  left join public.authorized_pickup_persons person on person.id = sc.collector_id
  cross join lateral (select public.pickup_resolve_schedule(sc.student_id, v_date) as sch) sched
  left join lateral (select e.eligible, e.reason_code from public.get_pickup_student_eligibility(sc.student_id, v_date) e) el on true
  left join lateral (
    select jsonb_build_object(
      'id', ed.id,
      'studentId', ed.student_id,
      'schoolDate', ed.school_date,
      'collectorId', ed.collector_id,
      'collectorLabel', coalesce(ed_col.display_name, ''),
      'reason', ed.reason,
      'requestedPickupAt', ed.requested_pickup_at,
      'status', ed.status,
      'version', ed.version,
      'reviewedAt', ed.reviewed_at,
      'reviewReason', ed.review_reason,
      'completedAt', ed.completed_at,
      'createdAt', ed.created_at
    ) as early_departure
    from public.early_departure_requests ed
    left join public.authorized_pickup_persons ed_col on ed_col.id = ed.collector_id
    where ed.student_id = sc.student_id and ed.school_date = sc.school_date
    order by ed.created_at desc, ed.id desc
    limit 1
  ) ed_proj on true
  order by sc.student_name, sc.cycle_id;
end;
$$;
create or replace function public.get_pickup_staff_board(p_class_id uuid default null)
returns table (
  cycle_id uuid, student_id uuid, student_label text, class_id uuid, class_label text,
  state text, version integer, school_date date, window_start timestamptz, window_end timestamptz,
  eligible boolean, eligibility_reason text, collectors jsonb,
  arrival_at timestamptz, arrival_actor_label text, collector_label text,
  release_at timestamptz, release_actor_label text,
  can_announce_arrival boolean, can_confirm_release boolean, schedule_available boolean,
  early_departure jsonb
)
language plpgsql stable security definer set search_path = public, pg_temp
as $$
declare v_actor uuid := auth.uid(); v_date date := (clock_timestamp() at time zone 'Africa/Tunis')::date;
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode = 'P0001'; end if;
  if not exists(select 1 from public.profiles p join public.role_assignments r on r.user_id = p.id
    where p.id = v_actor and p.account_status = 'APPROVED' and r.active
      and r.role in ('APP_ADMIN'::public.app_role, 'MANAGER'::public.app_role,
                     'ADMINISTRATIVE_PERSONNEL'::public.app_role, 'TEACHER'::public.app_role)) then
    raise exception 'insufficient_pickup_scope' using errcode = 'P0001';
  end if;
  if p_class_id is not null and not exists(select 1 from public.teacher_class_assignments a
    where a.teacher_user_id = v_actor and a.class_id = p_class_id and a.active)
    and not (public.pickup_actor_is_app_admin() or public.current_user_has_role('MANAGER'::public.app_role)
      or public.current_user_has_role('ADMINISTRATIVE_PERSONNEL'::public.app_role)) then
    raise exception 'insufficient_pickup_scope' using errcode = 'P0001';
  end if;
  return query
  with scoped_cycles as materialized (
    select c.cycle_id, c.student_id, s.full_name as student_name, c.class_id, cl.name as class_name,
      c.state, c.version, c.school_date, c.dismissal_policy_id, c.policy_revision, c.membership_id,
      c.arrival_at, c.arrival_actor_user_id, c.collector_id, c.release_at, c.release_actor_user_id
    from public.pickup_cycles c
    join public.students s on s.id = c.student_id and s.status = 'ACTIVE'
    join public.school_classes cl on cl.id = c.class_id
    where c.school_date = v_date and c.state <> 'CANCELLED' and (p_class_id is null or c.class_id = p_class_id)
      and (public.pickup_actor_is_app_admin() or public.current_user_has_role('MANAGER'::public.app_role)
        or public.current_user_has_role('ADMINISTRATIVE_PERSONNEL'::public.app_role)
        or exists(select 1 from public.teacher_class_assignments a where a.teacher_user_id = v_actor
          and a.class_id = c.class_id and a.active))
  )
  select sc.cycle_id, sc.student_id, sc.student_name, sc.class_id, sc.class_name, sc.state, sc.version, sc.school_date,
    case when sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id then ((sc.school_date + (sched.sch->>'opensAt')::time) at time zone 'Africa/Tunis') end,
    case when sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id then ((sc.school_date + (sched.sch->>'closesAt')::time) at time zone 'Africa/Tunis') end,
    coalesce(el.eligible, false), coalesce(el.reason_code, 'eligibility_unavailable'),
    '[]'::jsonb, sc.arrival_at, coalesce(arr.full_name, arr.username), coalesce(person.display_name, ''),
    sc.release_at, coalesce(rel.full_name, rel.username), false,
    coalesce((sc.state = 'PARENT_ARRIVED' and coalesce(el.eligible, false)
      and el.membership_id = sc.membership_id and el.class_id = sc.class_id
      and public.pickup_actor_can_confirm_release()
      and person.id = sc.collector_id and person.verified_by is not null and person.verified_at is not null
      and person.valid_from <= v_date and person.valid_until >= v_date and person.revoked_at is null), false),
    (sched.sch->>'status' = 'AVAILABLE' and (sched.sch->>'dismissalPolicyId')::uuid = sc.dismissal_policy_id
      and (sched.sch->>'policyRevision')::integer = sc.policy_revision and (sched.sch->>'membershipId')::uuid = sc.membership_id
      and (sched.sch->>'classId')::uuid = sc.class_id),
    ed_proj.early_departure
  from scoped_cycles sc
  left join public.profiles arr on arr.id = sc.arrival_actor_user_id
  left join public.profiles rel on rel.id = sc.release_actor_user_id
  left join public.authorized_pickup_persons person on person.id = sc.collector_id
  cross join lateral (select public.pickup_resolve_schedule(sc.student_id, v_date) as sch) sched
  left join lateral (select e.eligible, e.reason_code, e.membership_id, e.class_id
    from public.get_pickup_student_eligibility(sc.student_id, v_date) e) el on true
  left join lateral (
    select jsonb_build_object(
      'id', ed.id,
      'studentId', ed.student_id,
      'schoolDate', ed.school_date,
      'collectorId', ed.collector_id,
      'collectorLabel', coalesce(ed_col.display_name, ''),
      'reason', ed.reason,
      'requestedPickupAt', ed.requested_pickup_at,
      'status', ed.status,
      'version', ed.version,
      'requestedByLabel', coalesce(ed_req.full_name, ed_req.username),
      'reviewedByLabel', coalesce(ed_rev.full_name, ed_rev.username),
      'reviewedAt', ed.reviewed_at,
      'reviewReason', ed.review_reason,
      'releasedByLabel', coalesce(ed_rel.full_name, ed_rel.username),
      'completedAt', ed.completed_at,
      'handoffNotes', ed.handoff_notes,
      'createdAt', ed.created_at
    ) as early_departure
    from public.early_departure_requests ed
    left join public.authorized_pickup_persons ed_col on ed_col.id = ed.collector_id
    left join public.profiles ed_req on ed_req.id = ed.requested_by
    left join public.profiles ed_rev on ed_rev.id = ed.reviewed_by
    left join public.profiles ed_rel on ed_rel.id = ed.released_by_user_id
    where ed.student_id = sc.student_id and ed.school_date = sc.school_date
    order by ed.created_at desc, ed.id desc
    limit 1
  ) ed_proj on true
  order by sc.class_name, sc.student_name, sc.cycle_id;
end;
$$;

create or replace function public.pickup_feed_attendance_register(p_register_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_r public.attendance_registers%rowtype;
begin
 select * into v_r from public.attendance_registers where id=p_register_id;
 if v_r.id is not null and v_r.status='SUBMITTED' then
   perform public.reconcile_pickup_class_day(v_r.class_id,v_r.school_date);
 end if;
end $$;
revoke all on function public.pickup_feed_attendance_register(uuid) from public,anon,authenticated;

create or replace function public.pickup_reconcile_attendance_register()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and public.attendance_can_staff_class(new.class_id,new.teacher_user_id)
    and new.status='SUBMITTED' and (old.status is distinct from new.status or old.version is distinct from new.version) then
   perform public.reconcile_pickup_class_day(new.class_id,new.school_date);
 end if;
 return new;
end $$;
create trigger pickup_attendance_register_reconcile_after_write
after update of status,version on public.attendance_registers
for each row execute function public.pickup_reconcile_attendance_register();
revoke all on function public.pickup_reconcile_attendance_register() from public,anon,authenticated;

create or replace function public.provision_pickup_cycles(p_school_date date default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
 v_actor uuid:=auth.uid(); v_date date:=coalesce(p_school_date,(clock_timestamp() at time zone 'Africa/Tunis')::date);
 v_class uuid; v_result jsonb; v_created integer:=0; v_cancelled integer:=0; v_classes integer:=0;
begin
 if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
 if not public.pickup_actor_can_confirm_release() then raise exception 'pickup_provision_authority_required' using errcode='P0001'; end if;
 if v_date>(clock_timestamp() at time zone 'Africa/Tunis')::date then raise exception 'schedule_unavailable' using errcode='P0001'; end if;
 for v_class in select distinct c.id from public.school_classes c join public.academic_years y on y.id=c.academic_year_id
   join public.attendance_registers r on r.class_id=c.id and r.academic_year_id=c.academic_year_id and r.school_date=v_date and r.status='SUBMITTED'
   where not c.is_archived and v_date between y.starts_on and y.ends_on order by c.id
 loop
   v_result:=public.reconcile_pickup_class_day(v_class,v_date);
   v_created:=v_created+coalesce((v_result->>'createdCount')::integer,0);
   v_cancelled:=v_cancelled+coalesce((v_result->>'cancelledCount')::integer,0);
   v_classes:=v_classes+1;
 end loop;
 if v_classes=0 then raise exception 'schedule_unavailable' using errcode='P0001'; end if;
 return jsonb_build_object('ok',true,'schoolDate',v_date,'timezone','Africa/Tunis','classesReconciled',v_classes,'provisionedCount',v_created,'cancelledCount',v_cancelled);
end $$;
revoke all on function public.provision_pickup_cycles(date) from public,anon;
grant execute on function public.provision_pickup_cycles(date) to authenticated;

create or replace function public.cancel_early_departure_request(
 p_early_departure_id uuid,p_request_id uuid,p_expected_version integer,p_reason text
) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare
 v_actor uuid:=auth.uid(); v_actor_role public.app_role; v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
 v_ed public.early_departure_requests%rowtype; v_saved public.pickup_requests%rowtype; v_hash text; v_payload jsonb; v_digest_schema text; v_now timestamptz:=clock_timestamp(); v_result jsonb;
begin
 if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
 if p_early_departure_id is null or p_request_id is null or p_expected_version is null or p_expected_version<=0 or char_length(coalesce(v_reason,'')) not between 3 and 500 then
   raise exception 'invalid_pickup_request' using errcode='P0001'; end if;
 select * into v_ed from public.early_departure_requests where id=p_early_departure_id for update;
 if not found then raise exception 'early_departure_not_found' using errcode='P0001'; end if;
 perform pg_advisory_xact_lock(hashtextextended('pickup-request:'||v_actor::text||':'||p_request_id::text,0));
 perform 1 from public.profiles p where p.id=v_actor and p.account_status='APPROVED' for share;
 if not found then raise exception 'actor_not_approved' using errcode='P0001'; end if;
 select r.role into v_actor_role from public.role_assignments r where r.user_id=v_actor and r.active
  order by case r.role when 'APP_ADMIN' then 0 when 'MANAGER' then 1 when 'ADMINISTRATIVE_PERSONNEL' then 2 when 'PARENT' then 3 else 4 end,r.id limit 1 for share;
 if v_actor_role is null or not ((v_ed.requested_by=v_actor and v_actor_role='PARENT'::public.app_role) or public.pickup_actor_can_confirm_release()) then
   raise exception 'early_departure_cancel_authority_required' using errcode='P0001'; end if;
 v_payload:=jsonb_build_object('action','CANCEL','earlyDepartureId',p_early_departure_id,'expectedVersion',p_expected_version,'reason',v_reason);
 select n.nspname into v_digest_schema from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='pgcrypto';
 if v_digest_schema is null then raise exception 'pickup_crypto_unavailable' using errcode='P0001'; end if;
 execute format('select encode(%I.digest($1,$2),''hex'')',v_digest_schema) into v_hash using convert_to(v_payload::text,'UTF8'),'sha256';
 select * into v_saved from public.pickup_requests where actor_user_id=v_actor and request_id=p_request_id;
 if found then
   if v_saved.operation_type<>'EARLY_DEPARTURE' or v_saved.payload_hash<>v_hash then raise exception 'idempotency_conflict' using errcode='P0001'; end if;
   return v_saved.result||jsonb_build_object('replayed',true);
 end if;
 if v_ed.status not in ('PENDING','APPROVED') or v_ed.version<>p_expected_version then
   v_result:=jsonb_build_object('ok',false,'code',case when v_ed.status in ('REJECTED','CANCELLED','COMPLETED') then 'early_departure_terminal' else 'version_conflict' end,
    'earlyDepartureId',v_ed.id,'status',v_ed.status,'version',v_ed.version,'requestId',p_request_id,'replayed',false);
   insert into public.pickup_requests(actor_user_id,request_id,operation_type,payload_hash,result) values(v_actor,p_request_id,'EARLY_DEPARTURE',v_hash,v_result);
   return v_result;
 end if;
 update public.early_departure_requests set status='CANCELLED',cancelled_by=v_actor,cancelled_at=v_now,cancellation_reason=v_reason,version=version+1
  where id=v_ed.id returning * into v_ed;
 v_result:=jsonb_build_object('ok',true,'code','early_departure_cancelled','earlyDepartureId',v_ed.id,'studentId',v_ed.student_id,
  'cycleId',v_ed.cycle_id,'schoolDate',v_ed.school_date,'status',v_ed.status,'version',v_ed.version,'requestId',p_request_id,'occurredAt',v_now,'replayed',false);
 insert into public.pickup_requests(actor_user_id,request_id,operation_type,payload_hash,result) values(v_actor,p_request_id,'EARLY_DEPARTURE',v_hash,v_result);
 insert into public.pickup_events(actor_user_id,actor_role,student_id,cycle_id,class_id,action,request_id,reason,occurred_at)
  select v_actor,v_actor_role,v_ed.student_id,v_ed.cycle_id,m.class_id,'EARLY_DEPARTURE_CANCELLED',p_request_id,v_reason,v_now
   from public.student_class_memberships m where m.id=v_ed.membership_id;
 insert into public.notification_outbox(event_type,source_id,payload,created_at) values('pickup.early_departure_cancelled',v_ed.id,
  jsonb_build_object('earlyDepartureId',v_ed.id,'studentId',v_ed.student_id,'requestId',p_request_id),v_now);
 return v_result;
end $$;
revoke all on function public.cancel_early_departure_request(uuid,uuid,integer,text) from public,anon;
grant execute on function public.cancel_early_departure_request(uuid,uuid,integer,text) to authenticated;

commit;
