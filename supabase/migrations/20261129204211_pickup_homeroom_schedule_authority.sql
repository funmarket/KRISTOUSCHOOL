-- R4: weekly class policies are writable by the assigned active homeroom teacher;
-- schoolwide defaults remain an APP_ADMIN-only policy. No office/manager capability
-- for weekly schedule writes is inferred from broader Pickup or class-board visibility.

create or replace function public.list_pickup_dismissal_policies(p_include_expired boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_admin boolean;
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  v_admin := public.pickup_actor_is_app_admin();
  if not v_admin and not exists (
    select 1 from public.profiles p
    join public.role_assignments r on r.user_id=p.id and r.role='TEACHER'::public.app_role and r.active
    join public.teacher_class_assignments a on a.teacher_user_id=p.id and a.active and a.is_homeroom
    join public.school_classes c on c.id=a.class_id and not c.is_archived
    join public.academic_years y on y.id=c.academic_year_id and y.is_active
    where p.id=v_actor and p.account_status='APPROVED'
  ) then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', d.id, 'classId', d.class_id, 'className', c.name,
      'weekday', d.weekday, 'opensAt', d.opens_at, 'closesAt', d.closes_at,
      'effectiveFrom', d.effective_from, 'effectiveUntil', d.effective_until,
      'revision', d.revision, 'reason', a.reason, 'createdAt', d.created_at
    ) order by (d.class_id is not null), c.name asc nulls first,
      d.weekday asc, d.effective_from desc, d.revision desc), '[]'::jsonb)
    from public.dismissal_policies d
    left join public.school_classes c on c.id=d.class_id
    left join lateral (
      select l.reason from public.pickup_dismissal_policy_audit_logs l
      where l.policy_id=d.id and l.action in ('CREATED','REPLACED')
      order by l.id desc limit 1
    ) a on true
    where d.active and (coalesce(p_include_expired,false)
      or d.effective_until is null
      or d.effective_until >= (clock_timestamp() at time zone 'Africa/Tunis')::date)
      and (v_admin or d.class_id is null or exists (
        select 1 from public.teacher_class_assignments assignment
        join public.school_classes active_class on active_class.id=assignment.class_id and not active_class.is_archived
        join public.academic_years active_year on active_year.id=active_class.academic_year_id and active_year.is_active
        where assignment.teacher_user_id=v_actor and assignment.class_id=d.class_id
          and assignment.active and assignment.is_homeroom
      ))
  );
end;
$$;
revoke all on function public.list_pickup_dismissal_policies(boolean) from public, anon;
grant execute on function public.list_pickup_dismissal_policies(boolean) to authenticated;

create or replace function public.create_pickup_dismissal_policy(
  p_class_id uuid, p_weekday smallint, p_opens_at time, p_closes_at time,
  p_effective_from date, p_effective_until date, p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_revision integer;
  v_id uuid;
  v_now timestamptz := clock_timestamp();
  v_scope text := coalesce(p_class_id::text,'school');
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  if p_weekday is null or p_weekday not between 0 and 6 or p_opens_at is null or p_closes_at is null
     or p_closes_at<=p_opens_at or p_effective_from is null
     or (p_effective_until is not null and p_effective_until<p_effective_from)
     or char_length(btrim(coalesce(p_reason,''))) not between 3 and 500 then
    raise exception 'invalid_dismissal_policy' using errcode='P0001';
  end if;
  v_is_admin := public.pickup_actor_is_app_admin();
  if p_class_id is null and not v_is_admin then
    raise exception 'pickup_app_admin_required' using errcode='P0001';
  end if;
  if p_class_id is not null and not exists (
    select 1 from public.school_classes c join public.academic_years y on y.id=c.academic_year_id
    where c.id=p_class_id and not c.is_archived and (v_is_admin or y.is_active)
  ) then raise exception 'dismissal_policy_class_unavailable' using errcode='P0001'; end if;
  if p_class_id is not null and not v_is_admin and not exists (
    select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id
    join public.teacher_class_assignments a on a.teacher_user_id=p.id
    where p.id=v_actor and p.account_status='APPROVED' and r.role='TEACHER'::public.app_role
      and r.active and a.class_id=p_class_id and a.active and a.is_homeroom
  ) then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;

  perform pg_advisory_xact_lock(hashtextextended('pickup-dismissal-policy:'||v_scope||':'||p_weekday::text,0));

  -- Hold current identity, role, class, and homeroom assignment stable through commit;
  -- recheck after the policy lock so a revoked assignment cannot win a wait race.
  perform 1 from public.profiles p where p.id=v_actor and p.account_status='APPROVED' for share;
  if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  perform 1 from public.role_assignments r where r.user_id=v_actor and r.active order by r.id for share;
  if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  v_is_admin := public.pickup_actor_is_app_admin();
  if p_class_id is null and not v_is_admin then
    raise exception 'pickup_app_admin_required' using errcode='P0001';
  end if;
  if p_class_id is not null and not v_is_admin then
    perform 1 from public.role_assignments r where r.user_id=v_actor and r.role='TEACHER'::public.app_role and r.active for share;
    if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
    perform 1 from public.teacher_class_assignments a
      join public.school_classes c on c.id=a.class_id and not c.is_archived
      join public.academic_years y on y.id=c.academic_year_id and y.is_active
      where a.teacher_user_id=v_actor and a.class_id=p_class_id and a.active and a.is_homeroom
      for share of a,c,y;
    if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  end if;

  if exists (
    select 1 from public.dismissal_policies d
    where d.active and d.weekday=p_weekday and d.class_id is not distinct from p_class_id
      and d.effective_from<=coalesce(p_effective_until,'infinity'::date)
      and p_effective_from<=coalesce(d.effective_until,'infinity'::date)
  ) then raise exception 'dismissal_policy_overlaps_existing' using errcode='P0001'; end if;
  select coalesce(max(d.revision),0)+1 into v_revision from public.dismissal_policies d
    where d.weekday=p_weekday and d.class_id is not distinct from p_class_id;
  insert into public.dismissal_policies(class_id,weekday,opens_at,closes_at,effective_from,effective_until,revision,created_by)
  values(p_class_id,p_weekday,p_opens_at,p_closes_at,p_effective_from,p_effective_until,v_revision,v_actor)
  returning id into v_id;
  insert into public.pickup_dismissal_policy_audit_logs(actor_user_id,policy_id,action,prior_revision,new_revision,reason,occurred_at)
  values(v_actor,v_id,'CREATED',null,v_revision,btrim(p_reason),v_now);
  return jsonb_build_object('policyId',v_id,'revision',v_revision,'timezone','Africa/Tunis',
    'effectiveFrom',p_effective_from,'effectiveUntil',p_effective_until);
end;
$$;

create or replace function public.replace_pickup_dismissal_policy(
  p_policy_id uuid, p_opens_at time, p_closes_at time,
  p_effective_from date, p_effective_until date, p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_old public.dismissal_policies%rowtype;
  v_is_admin boolean;
  v_revision integer;
  v_new_id uuid;
  v_now timestamptz := clock_timestamp();
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  if p_policy_id is null or p_opens_at is null or p_closes_at is null or p_closes_at<=p_opens_at
     or p_effective_from is null or (p_effective_until is not null and p_effective_until<p_effective_from)
     or char_length(btrim(coalesce(p_reason,''))) not between 3 and 500 then
    raise exception 'invalid_dismissal_policy' using errcode='P0001';
  end if;
  select * into v_old from public.dismissal_policies where id=p_policy_id;
  if not found or not v_old.active then raise exception 'dismissal_policy_unavailable' using errcode='P0001'; end if;
  v_is_admin := public.pickup_actor_is_app_admin();
  if v_old.class_id is null and not v_is_admin then
    raise exception 'pickup_app_admin_required' using errcode='P0001';
  end if;
  if v_old.class_id is not null and not v_is_admin and not exists (
    select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id
    join public.teacher_class_assignments a on a.teacher_user_id=p.id
    where p.id=v_actor and p.account_status='APPROVED' and r.role='TEACHER'::public.app_role
      and r.active and a.class_id=v_old.class_id and a.active and a.is_homeroom
  ) then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'pickup-dismissal-policy:'||coalesce(v_old.class_id::text,'school')||':'||v_old.weekday::text,0));
  select * into v_old from public.dismissal_policies where id=p_policy_id for update;
  if not found or not v_old.active then raise exception 'dismissal_policy_unavailable' using errcode='P0001'; end if;

  perform 1 from public.profiles p where p.id=v_actor and p.account_status='APPROVED' for share;
  if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  perform 1 from public.role_assignments r where r.user_id=v_actor and r.active order by r.id for share;
  if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  v_is_admin := public.pickup_actor_is_app_admin();
  if v_old.class_id is null and not v_is_admin then
    raise exception 'pickup_app_admin_required' using errcode='P0001';
  end if;
  if v_old.class_id is not null and not v_is_admin then
    perform 1 from public.role_assignments r where r.user_id=v_actor and r.role='TEACHER'::public.app_role and r.active for share;
    if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
    perform 1 from public.teacher_class_assignments a
      join public.school_classes c on c.id=a.class_id and not c.is_archived
      join public.academic_years y on y.id=c.academic_year_id and y.is_active
      where a.teacher_user_id=v_actor and a.class_id=v_old.class_id and a.active and a.is_homeroom
      for share of a,c,y;
    if not found then raise exception 'dismissal_policy_authority_required' using errcode='P0001'; end if;
  end if;

  if exists (
    select 1 from public.dismissal_policies d
    where d.active and d.id<>v_old.id and d.weekday=v_old.weekday
      and d.class_id is not distinct from v_old.class_id
      and d.effective_from<=coalesce(p_effective_until,'infinity'::date)
      and p_effective_from<=coalesce(d.effective_until,'infinity'::date)
  ) then raise exception 'dismissal_policy_overlaps_existing' using errcode='P0001'; end if;
  update public.dismissal_policies set active=false where id=v_old.id;
  select coalesce(max(d.revision),0)+1 into v_revision from public.dismissal_policies d
    where d.weekday=v_old.weekday and d.class_id is not distinct from v_old.class_id;
  insert into public.dismissal_policies(class_id,weekday,opens_at,closes_at,effective_from,effective_until,revision,created_by)
  values(v_old.class_id,v_old.weekday,p_opens_at,p_closes_at,p_effective_from,p_effective_until,v_revision,v_actor)
  returning id into v_new_id;
  insert into public.pickup_dismissal_policy_audit_logs(actor_user_id,policy_id,action,prior_revision,new_revision,reason,occurred_at)
  values(v_actor,v_new_id,'REPLACED',v_old.revision,v_revision,btrim(p_reason),v_now);
  return jsonb_build_object('policyId',v_new_id,'revision',v_revision,'timezone','Africa/Tunis',
    'effectiveFrom',p_effective_from,'effectiveUntil',p_effective_until);
end;
$$;

revoke all on function public.create_pickup_dismissal_policy(uuid,smallint,time,time,date,date,text) from public, anon;
grant execute on function public.create_pickup_dismissal_policy(uuid,smallint,time,time,date,date,text) to authenticated;
revoke all on function public.replace_pickup_dismissal_policy(uuid,time,time,date,date,text) from public, anon;
grant execute on function public.replace_pickup_dismissal_policy(uuid,time,time,date,date,text) to authenticated;

-- Same-day timing remains available to existing APP_ADMIN / office / delegated Manager
-- authority, but a Teacher must be active homeroom teacher for this exact class.
create or replace function public.pickup_actor_can_manage_class_timing(p_class_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select p_class_id is not null and exists(
  select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id and r.active
  where p.id=auth.uid() and p.account_status='APPROVED' and (
   r.role in('APP_ADMIN'::public.app_role,'ADMINISTRATIVE_PERSONNEL'::public.app_role)
   or (r.role='TEACHER'::public.app_role and exists(select 1 from public.teacher_class_assignments a
    where a.class_id=p_class_id and a.teacher_user_id=p.id and a.active and a.is_homeroom))
   or (r.role='MANAGER'::public.app_role and exists(select 1 from public.manager_capability_grants g
    where g.manager_user_id=p.id and g.active and g.capability in('CLASSES_MANAGE','CLASSES_ROSTER_VIEW','FULL_ACCESS')))
  ));
$$;
revoke all on function public.pickup_actor_can_manage_class_timing(uuid) from public,anon,authenticated;

-- Policy writes may originate from a homeroom Teacher; table rows remain non-writable
-- by clients and all supported mutations are authority-checked RPCs above.
create or replace function public.pickup_reconcile_policy_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_date date:=(clock_timestamp() at time zone 'Africa/Tunis')::date; v_class uuid;
begin
  if auth.uid() is null then return new; end if;
  if new.class_id is null then
    if not public.pickup_actor_is_app_admin() then return new; end if;
  elsif not public.pickup_actor_is_app_admin() and not exists (
    select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id
    join public.teacher_class_assignments a on a.teacher_user_id=p.id
    where p.id=auth.uid() and p.account_status='APPROVED' and r.role='TEACHER'::public.app_role
      and r.active and a.class_id=new.class_id and a.active and a.is_homeroom
  ) then return new;
  end if;
  if tg_op='UPDATE' and old.active is not distinct from new.active
     and old.opens_at is not distinct from new.opens_at and old.closes_at is not distinct from new.closes_at then
    return new;
  end if;
  if new.class_id is not null then
    perform public.reconcile_pickup_class_day(new.class_id,v_date);
  else
    for v_class in select c.id from public.school_classes c join public.academic_years y on y.id=c.academic_year_id
      where not c.is_archived and y.is_active and v_date between y.starts_on and y.ends_on order by c.id
    loop perform public.reconcile_pickup_class_day(v_class,v_date); end loop;
  end if;
  return new;
end $$;
revoke all on function public.pickup_reconcile_policy_change() from public,anon,authenticated;

-- Keep the class-first read model as the source of the board's effective schedule,
-- and expose only the fields required to explain a same-day override and gate the UI.
create or replace function public.get_pickup_staff_board(p_class_id uuid default null)
returns table (
  cycle_id uuid, student_id uuid, student_label text, class_id uuid, class_label text,
  state text, version integer, school_date date, window_start timestamptz, window_end timestamptz,
  eligible boolean, eligibility_reason text, collectors jsonb,
  arrival_at timestamptz, arrival_actor_label text, collector_label text,
  release_at timestamptz, release_actor_label text,
  can_announce_arrival boolean, can_confirm_release boolean, schedule_available boolean,
  early_departure jsonb, read_model jsonb
)
language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_actor uuid:=auth.uid(); v_date date:=(clock_timestamp() at time zone 'Africa/Tunis')::date;
begin
  if v_actor is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  if not exists(select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id
    where p.id=v_actor and p.account_status='APPROVED' and r.active
      and r.role in ('APP_ADMIN'::public.app_role,'MANAGER'::public.app_role,'ADMINISTRATIVE_PERSONNEL'::public.app_role,'TEACHER'::public.app_role)) then
    raise exception 'insufficient_pickup_scope' using errcode='P0001';
  end if;
  if p_class_id is not null and not (public.pickup_actor_is_app_admin() or public.current_user_has_role('MANAGER'::public.app_role)
      or public.current_user_has_role('ADMINISTRATIVE_PERSONNEL'::public.app_role))
      and not exists(select 1 from public.teacher_class_assignments a where a.teacher_user_id=v_actor and a.class_id=p_class_id and a.active) then
    raise exception 'insufficient_pickup_scope' using errcode='P0001';
  end if;
  return query
  with authorized_classes as materialized (
    select c.id,c.name,c.academic_year_id
    from public.school_classes c join public.academic_years ay on ay.id=c.academic_year_id and ay.is_active
    where not c.is_archived and (p_class_id is null or c.id=p_class_id)
      and (public.pickup_actor_is_app_admin() or public.current_user_has_role('MANAGER'::public.app_role)
        or public.current_user_has_role('ADMINISTRATIVE_PERSONNEL'::public.app_role)
        or exists(select 1 from public.teacher_class_assignments a where a.teacher_user_id=v_actor and a.class_id=c.id and a.active))
  ), class_state as (
    select c.*,s.sch schedule,b.base->>'opensAt' base_opens_at,b.base->>'closesAt' base_closes_at,
      (timing.effective_opens_at is not null) has_timing_override,
      exists(select 1 from public.attendance_registers r
        join public.teacher_class_assignments homeroom on homeroom.class_id=r.class_id and homeroom.teacher_user_id=r.teacher_user_id and homeroom.active and homeroom.is_homeroom
        join public.profiles teacher on teacher.id=homeroom.teacher_user_id and teacher.account_status='APPROVED'
        join public.role_assignments teacher_role on teacher_role.user_id=teacher.id and teacher_role.role='TEACHER'::public.app_role and teacher_role.active
        where r.class_id=c.id and r.academic_year_id=c.academic_year_id and r.school_date=v_date and r.status='SUBMITTED') attendance_submitted,
      (select count(*)::int from public.pickup_cycles pc where pc.class_id=c.id and pc.school_date=v_date and pc.state<>'CANCELLED') cycle_count,
      (select count(*)::int from public.pickup_cycles pc where pc.class_id=c.id and pc.school_date=v_date and pc.state='RELEASED') released_count
    from authorized_classes c
    cross join lateral (select public.pickup_class_timing_base(c.id,v_date) base) b
    left join lateral (select o.effective_opens_at,o.effective_closes_at from public.class_session_timing_overrides o
      where o.class_id=c.id and o.school_date=v_date and o.active limit 1) timing on true
    cross join lateral (select case when b.base->>'status'='AVAILABLE' then b.base || jsonb_build_object(
      'opensAt',coalesce(timing.effective_opens_at,(b.base->>'opensAt')::time),
      'closesAt',coalesce(timing.effective_closes_at,(b.base->>'closesAt')::time),'timezone','Africa/Tunis')
      else b.base end sch) s
  ), summary as (
    select cs.*,
      case when cs.schedule->>'status'<>'AVAILABLE' then 'NO_SCHEDULE'
        when not cs.attendance_submitted then 'ATTENDANCE_NOT_SUBMITTED'
        when cs.cycle_count=0 then 'QUEUE_EMPTY'
        when cs.cycle_count=cs.released_count then 'ALL_RELEASED' else 'ACTIVE' end board_state,
      case when cs.schedule->>'status'='AVAILABLE' then ((v_date+(cs.schedule->>'opensAt')::time) at time zone 'Africa/Tunis') end opens_at,
      case when cs.schedule->>'status'='AVAILABLE' then ((v_date+(cs.schedule->>'closesAt')::time) at time zone 'Africa/Tunis') end closes_at
    from class_state cs
  ), rows_out as (
    select null::uuid cycle_id,null::uuid student_id,null::text student_label,s.id class_id,s.name class_label,
      null::text state,null::integer version,v_date school_date,s.opens_at window_start,s.closes_at window_end,
      false eligible,case when s.board_state='NO_SCHEDULE' then 'schedule_unavailable' when s.board_state='ATTENDANCE_NOT_SUBMITTED' then 'register_not_submitted' else null end eligibility_reason,
      '[]'::jsonb collectors,null::timestamptz arrival_at,null::text arrival_actor_label,null::text collector_label,
      null::timestamptz release_at,null::text release_actor_label,false can_announce_arrival,false can_confirm_release,
      (s.schedule->>'status'='AVAILABLE') schedule_available,null::jsonb early_departure,
      jsonb_build_object('rowKind','CLASS_SUMMARY','classId',s.id,'className',s.name,'schoolDate',v_date,
        'scheduleState',case when s.schedule->>'status'='AVAILABLE' then 'AVAILABLE' else 'NO_SCHEDULE' end,
        'opensAt',s.schedule->>'opensAt','closesAt',s.schedule->>'closesAt',
        'baseOpensAt',s.base_opens_at,'baseClosesAt',s.base_closes_at,
        'hasTimingOverride',s.has_timing_override,
        'canManageWeeklySchedule',public.pickup_actor_is_app_admin() or exists(
          select 1 from public.profiles p join public.role_assignments r on r.user_id=p.id
          join public.teacher_class_assignments a on a.teacher_user_id=p.id
          where p.id=v_actor and p.account_status='APPROVED' and r.role='TEACHER'::public.app_role
            and r.active and a.class_id=s.id and a.active and a.is_homeroom),
        'timezone','Africa/Tunis','boardState',s.board_state,'attendanceSubmitted',s.attendance_submitted,
        'activeCycleCount',s.cycle_count,'releasedCount',s.released_count) read_model
    from summary s
    union all
    select c.cycle_id,c.student_id,st.full_name,c.class_id,cl.name,c.state,c.version,c.school_date,
      case when sched.sch->>'status'='AVAILABLE' then ((c.school_date+(sched.sch->>'opensAt')::time) at time zone 'Africa/Tunis') end,
      case when sched.sch->>'status'='AVAILABLE' then ((c.school_date+(sched.sch->>'closesAt')::time) at time zone 'Africa/Tunis') end,
      coalesce(el.eligible,false),coalesce(el.reason_code,'eligibility_unavailable'),'[]'::jsonb,
      c.arrival_at,coalesce(arr.full_name,arr.username),coalesce(person.display_name,''),c.release_at,coalesce(rel.full_name,rel.username),false,
      coalesce(c.state='PARENT_ARRIVED' and public.pickup_actor_can_confirm_release()
        and person.id=c.collector_id and person.verified_by is not null and person.verified_at is not null
        and person.valid_from<=v_date and person.valid_until>=v_date and person.revoked_at is null,false),
      sched.sch->>'status'='AVAILABLE',ed.data,
      jsonb_build_object('rowKind','CYCLE','classId',c.class_id,'className',cl.name,'schoolDate',v_date,
        'scheduleState',case when sched.sch->>'status'='AVAILABLE' then 'AVAILABLE' else 'NO_SCHEDULE' end,
        'opensAt',sched.sch->>'opensAt','closesAt',sched.sch->>'closesAt','timezone','Africa/Tunis')
    from public.pickup_cycles c join authorized_classes ac on ac.id=c.class_id
    join public.students st on st.id=c.student_id and st.status='ACTIVE'
    join public.school_classes cl on cl.id=c.class_id
    left join public.profiles arr on arr.id=c.arrival_actor_user_id
    left join public.profiles rel on rel.id=c.release_actor_user_id
    left join public.authorized_pickup_persons person on person.id=c.collector_id
    cross join lateral (select public.pickup_resolve_schedule(c.student_id,v_date) sch) sched
    left join lateral (select e.eligible,e.reason_code from public.get_pickup_student_eligibility(c.student_id,v_date) e) el on true
    left join lateral (
      select jsonb_build_object('id',e.id,'studentId',e.student_id,'schoolDate',e.school_date,'collectorId',e.collector_id,
        'collectorLabel',coalesce(collector.display_name,''),'reason',e.reason,'requestedPickupAt',e.requested_pickup_at,
        'status',e.status,'version',e.version,'requestedByLabel',coalesce(requester.full_name,requester.username),
        'reviewedByLabel',coalesce(reviewer.full_name,reviewer.username),'reviewedAt',e.reviewed_at,
        'reviewReason',e.review_reason,'releasedByLabel',coalesce(releaser.full_name,releaser.username),
        'completedAt',e.completed_at,'handoffNotes',e.handoff_notes,'createdAt',e.created_at) data
      from public.early_departure_requests e
      left join public.authorized_pickup_persons collector on collector.id=e.collector_id
      left join public.profiles requester on requester.id=e.requested_by
      left join public.profiles reviewer on reviewer.id=e.reviewed_by
      left join public.profiles releaser on releaser.id=e.released_by_user_id
      where e.student_id=c.student_id and e.school_date=v_date order by e.created_at desc,e.id desc limit 1
    ) ed on true
    where c.school_date=v_date and c.state<>'CANCELLED'
  ) select * from rows_out order by class_label,student_label nulls first,cycle_id nulls first;
end;
$$;
revoke all on function public.get_pickup_staff_board(uuid) from public,anon;
grant execute on function public.get_pickup_staff_board(uuid) to authenticated;
