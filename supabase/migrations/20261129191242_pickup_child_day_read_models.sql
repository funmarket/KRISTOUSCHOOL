-- R3: child-first parent and class-first staff Pickup day read models.
-- The timestamp follows R2 (20261129173239) so clean migration replay respects dependencies.
begin;

create or replace function public.pickup_resolve_class_schedule(p_class_id uuid,p_school_date date)
returns jsonb
language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_base jsonb; v_override public.class_session_timing_overrides%rowtype;
begin
  if p_class_id is null or p_school_date is null then
    return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable','timezone','Africa/Tunis');
  end if;
  v_base := public.pickup_class_timing_base(p_class_id,p_school_date);
  if v_base->>'status' <> 'AVAILABLE' then
    return jsonb_build_object('status','UNAVAILABLE','reasonCode',coalesce(v_base->>'reasonCode','schedule_unavailable'),'timezone','Africa/Tunis');
  end if;
  select * into v_override from public.class_session_timing_overrides
   where class_id=p_class_id and school_date=p_school_date and active;
  return v_base || jsonb_build_object(
    'status','AVAILABLE','classId',p_class_id,'timezone','Africa/Tunis',
    'opensAt',coalesce(v_override.effective_opens_at,(v_base->>'opensAt')::time),
    'closesAt',coalesce(v_override.effective_closes_at,(v_base->>'closesAt')::time)
  );
end;
$$;
revoke all on function public.pickup_resolve_class_schedule(uuid,date) from public,anon,authenticated;

-- Preserve the existing pupil resolver contract while sharing the class-level schedule selector.
create or replace function public.pickup_resolve_schedule(p_student_id uuid,p_school_date date)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_membership public.student_class_memberships%rowtype; v_schedule jsonb;
begin
  if p_student_id is null or p_school_date is null then
    return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable');
  end if;
  select m.* into v_membership from public.student_class_memberships m
   join public.school_classes c on c.id=m.class_id and c.academic_year_id=m.academic_year_id
   where m.student_id=p_student_id and m.started_at<=p_school_date
     and (m.ended_at is null or m.ended_at>=p_school_date)
     and (m.status='ACTIVE' or m.ended_at is not null)
   order by m.started_at desc,m.id limit 1;
  if not found then return jsonb_build_object('status','UNAVAILABLE','reasonCode','schedule_unavailable'); end if;
  v_schedule:=public.pickup_resolve_class_schedule(v_membership.class_id,p_school_date);
  if v_schedule->>'status'<>'AVAILABLE' then return v_schedule; end if;
  return v_schedule || jsonb_build_object('membershipId',v_membership.id);
end;
$$;
revoke all on function public.pickup_resolve_schedule(uuid,date) from public,anon,authenticated;

-- Return one row for every active, verified parent-child link. A cycle is optional;
-- read_model remains authoritative for today's child status and action eligibility.
drop function public.get_pickup_parent_board();
create function public.get_pickup_parent_board()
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
    where p.id=v_actor and p.account_status='APPROVED' and r.active and r.role='PARENT'::public.app_role) then
    raise exception 'pickup_parent_required' using errcode='P0001';
  end if;
  return query
  with linked as (
    select s.id,s.full_name,s.birth_date
    from public.parent_child_links l join public.students s on s.id=l.student_id and s.status='ACTIVE'
    where l.parent_user_id=v_actor and l.active and l.verified_by is not null
  ), child_day as (
    select l.id student_id,l.full_name student_name,l.birth_date,
      eligibility.membership_id,m.class_id,m.academic_year_id,cl.name class_name,cl.level_code,
      case when eligibility.reason_code='attendance_absent' then 'ABSENT'
        when eligibility.reason_code='attendance_excused' then 'EXCUSED'
        when eligibility.attendance_mark in ('PRESENT','LATE') then eligibility.attendance_mark
        else 'NOT_MARKED' end attendance_state,
      coalesce(eligibility.eligible,false) attendance_eligible,eligibility.reason_code attendance_reason,
      sched.sch schedule,
      cyc.cycle_id,cyc.state cycle_state,cyc.version,cyc.arrival_at,cyc.arrival_actor_user_id,
      cyc.collector_id cycle_collector_id,cyc.release_at,cyc.release_actor_user_id,
      ed.data early_departure
    from linked l
    left join lateral (select e.* from public.get_pickup_student_eligibility(l.id,v_date) e) eligibility on true
    left join public.student_class_memberships m on m.id=eligibility.membership_id
    left join public.school_classes cl on cl.id=m.class_id
    left join lateral (select public.pickup_resolve_class_schedule(m.class_id,v_date) sch) sched on true
    left join lateral (
      select c.* from public.pickup_cycles c where c.student_id=l.id and c.school_date=v_date
      order by c.created_at desc,c.cycle_id desc limit 1
    ) cyc on true
    left join lateral (
      select jsonb_build_object('id',e.id,'status',e.status,'collectorId',e.collector_id,
        'collectorLabel',coalesce(p.display_name,''),'requestedPickupAt',e.requested_pickup_at,
        'createdAt',e.created_at,'completedAt',e.completed_at) data
      from public.early_departure_requests e left join public.authorized_pickup_persons p on p.id=e.collector_id
      where e.student_id=l.id and e.school_date=v_date order by e.created_at desc,e.id desc limit 1
    ) ed on true
  ), projected as (
    select d.*,
      case when d.schedule->>'status'='AVAILABLE' then ((v_date+(d.schedule->>'opensAt')::time) at time zone 'Africa/Tunis') end opens_at,
      case when d.schedule->>'status'='AVAILABLE' then ((v_date+(d.schedule->>'closesAt')::time) at time zone 'Africa/Tunis') end closes_at,
      coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'displayName',p.display_name,
        'relationshipLabel',p.relationship_label,'validUntil',p.valid_until) order by p.display_name,p.id)
        from public.authorized_pickup_persons p where p.student_id=d.student_id and p.verified_by is not null
          and p.verified_at is not null and p.valid_from<=v_date and p.valid_until>=v_date and p.revoked_at is null),'[]'::jsonb) active_collectors
    from child_day d
  )
  select d.cycle_id,d.student_id,d.student_name,d.class_id,d.class_name,d.cycle_state,d.version,v_date,d.opens_at,d.closes_at,
    (d.attendance_eligible and coalesce(d.early_departure->>'status','') not in ('APPROVED','COMPLETED')),
    case when d.attendance_state='NOT_MARKED' then 'attendance_not_marked'
      when d.attendance_state='ABSENT' then 'attendance_absent' when d.attendance_state='EXCUSED' then 'attendance_excused'
      when d.class_id is null then coalesce(d.attendance_reason,'class_unassigned') when d.schedule->>'status'<>'AVAILABLE' then 'schedule_unavailable'
      when d.cycle_state='CANCELLED' then 'cycle_cancelled' when d.cycle_id is null then 'cycle_not_provisioned'
      when d.early_departure->>'status' in ('APPROVED','COMPLETED') then 'early_departure_active'
      else null end,
    d.active_collectors,
    d.arrival_at,coalesce(arr.full_name,arr.username),coalesce(cp.display_name,''),
    d.release_at,coalesce(rel.full_name,rel.username),
    (d.cycle_state='WAITING' and d.attendance_state in ('PRESENT','LATE')
      and coalesce(d.early_departure->>'status','') not in ('APPROVED','COMPLETED')
      and d.schedule->>'status'='AVAILABLE' and public.pickup_class_timing_now()>=d.opens_at and public.pickup_class_timing_now()<d.closes_at
      and jsonb_array_length(d.active_collectors)>0
      and public.pickup_parent_can_announce_arrival(d.student_id,
        (select (x->>'id')::uuid from jsonb_array_elements(d.active_collectors) x limit 1),v_date)),
    false,(d.schedule->>'status'='AVAILABLE'),d.early_departure,
    jsonb_build_object(
      'studentId',d.student_id,'studentName',d.student_name,'classId',d.class_id,'className',coalesce(d.class_name,''),
      'level',coalesce(d.level_code,''),'membershipId',d.membership_id,'academicYearId',d.academic_year_id,
      'attendanceState',d.attendance_state,'schoolDate',v_date,
      'scheduleState',case when d.schedule->>'status'='AVAILABLE' then 'AVAILABLE' else 'NO_SCHEDULE' end,
      'opensAt',d.schedule->>'opensAt','closesAt',d.schedule->>'closesAt','timezone','Africa/Tunis',
      'cycleState',d.cycle_state,'earlyDeparture',d.early_departure,'collectors',d.active_collectors,
      'disabledActionReason',case
        when d.class_id is null and d.attendance_reason='effective_membership_missing' then 'CLASS_UNASSIGNED'
        when d.class_id is null then 'ATTENDANCE_UNAVAILABLE'
        when d.schedule->>'status'<>'AVAILABLE' then 'NO_SCHEDULE'
        when d.attendance_state='NOT_MARKED' then 'ATTENDANCE_NOT_MARKED'
        when d.attendance_state='ABSENT' then 'ABSENT'
        when d.attendance_state='EXCUSED' then 'EXCUSED'
        when d.early_departure->>'status' in ('APPROVED','COMPLETED') then 'EARLY_DEPARTURE_ACTIVE'
        when d.cycle_state='CANCELLED' then 'CYCLE_CANCELLED'
        when d.cycle_id is null then 'CYCLE_NOT_PROVISIONED'
        when d.cycle_state='PARENT_ARRIVED' then 'ARRIVAL_ALREADY_ANNOUNCED'
        when d.cycle_state='RELEASED' then 'ALREADY_RELEASED'
        when public.pickup_class_timing_now()<d.opens_at then 'WINDOW_NOT_OPEN'
        when public.pickup_class_timing_now()>=d.closes_at then 'WINDOW_CLOSED'
        when jsonb_array_length(d.active_collectors)=0 then 'NO_VERIFIED_COLLECTOR'
        else null end
    )
  from projected d
  left join public.profiles arr on arr.id=d.arrival_actor_user_id
  left join public.profiles rel on rel.id=d.release_actor_user_id
  left join public.authorized_pickup_persons cp on cp.id=d.cycle_collector_id
  order by d.student_name,d.student_id;
end;
$$;
revoke all on function public.get_pickup_parent_board() from public,anon;
grant execute on function public.get_pickup_parent_board() to authenticated;

-- One summary row per authorized active class plus one row per non-cancelled custody cycle.
drop function public.get_pickup_staff_board(uuid);
create function public.get_pickup_staff_board(p_class_id uuid default null)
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
    select c.*,s.sch schedule,
      exists(select 1 from public.attendance_registers r
        join public.teacher_class_assignments homeroom on homeroom.class_id=r.class_id and homeroom.teacher_user_id=r.teacher_user_id and homeroom.active and homeroom.is_homeroom
        join public.profiles teacher on teacher.id=homeroom.teacher_user_id and teacher.account_status='APPROVED'
        join public.role_assignments teacher_role on teacher_role.user_id=teacher.id and teacher_role.role='TEACHER'::public.app_role and teacher_role.active
        where r.class_id=c.id and r.academic_year_id=c.academic_year_id and r.school_date=v_date and r.status='SUBMITTED') attendance_submitted,
      (select count(*)::int from public.pickup_cycles pc where pc.class_id=c.id and pc.school_date=v_date and pc.state<>'CANCELLED') cycle_count,
      (select count(*)::int from public.pickup_cycles pc where pc.class_id=c.id and pc.school_date=v_date and pc.state='RELEASED') released_count
    from authorized_classes c cross join lateral (select public.pickup_resolve_class_schedule(c.id,v_date) sch) s
  ), summary as (
    select cs.*,
      case when cs.schedule->>'status'<>'AVAILABLE' then 'NO_SCHEDULE'
        when not cs.attendance_submitted then 'ATTENDANCE_NOT_SUBMITTED'
        when cs.cycle_count=0 then 'QUEUE_EMPTY'
        when cs.cycle_count=cs.released_count then 'ALL_RELEASED'
        else 'ACTIVE' end board_state,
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
        'opensAt',s.schedule->>'opensAt','closesAt',s.schedule->>'closesAt','timezone','Africa/Tunis',
        'boardState',s.board_state,'attendanceSubmitted',s.attendance_submitted,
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
    left join lateral (select jsonb_build_object('id',e.id,'status',e.status,'collectorId',e.collector_id,'reason',e.reason,
      'requestedPickupAt',e.requested_pickup_at,'createdAt',e.created_at) data from public.early_departure_requests e
      where e.student_id=c.student_id and e.school_date=v_date order by e.created_at desc,e.id desc limit 1) ed on true
    where c.school_date=v_date and c.state<>'CANCELLED'
  )
  select * from rows_out order by class_label,student_label nulls first,cycle_id nulls first;
end;
$$;
revoke all on function public.get_pickup_staff_board(uuid) from public,anon;
grant execute on function public.get_pickup_staff_board(uuid) to authenticated;

-- My Kids uses the same verified child/day projection and collector records as Pickup.
create or replace function public.get_my_school_context()
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_children jsonb:='[]'::jsonb; v_classes jsonb:='[]'::jsonb;
  v_linked_child_ids uuid[]:='{}'::uuid[]; v_assigned_class_ids uuid[]:='{}'::uuid[]; v_counts jsonb:='{}'::jsonb;
begin
  if v_uid is null then raise exception 'actor_unauthenticated' using errcode='P0001'; end if;
  if not public.is_approved_school_member() then raise exception 'actor_not_approved' using errcode='P0001'; end if;
  if public.current_user_has_role('PARENT'::public.app_role) then
    select coalesce(array_agg((b.read_model->>'studentId')::uuid order by b.student_label),'{}'::uuid[]),
      coalesce(jsonb_agg(jsonb_build_object('id',b.read_model->>'studentId','fullName',b.read_model->>'studentName',
       'classId',coalesce(b.read_model->>'classId',''),'className',coalesce(b.read_model->>'className',''),
       'level',coalesce(b.read_model->>'level',''),'birthDate',s.birth_date,'photoUrl','',
       'pickupAuthorizedNames',coalesce((select jsonb_agg(c->>'displayName' order by c->>'displayName') from jsonb_array_elements(b.read_model->'collectors') c),'[]'::jsonb),
       'pickupCollectors',coalesce(b.read_model->'collectors','[]'::jsonb),
       'pickupAttendanceState',b.read_model->>'attendanceState','pickupSchoolDate',b.read_model->>'schoolDate',
       'pickupScheduleState',b.read_model->>'scheduleState','pickupOpensAt',b.read_model->>'opensAt','pickupClosesAt',b.read_model->>'closesAt',
       'pickupCycleState',b.read_model->>'cycleState','pickupEarlyDeparture',b.read_model->'earlyDeparture'
      ) order by b.student_label),'[]'::jsonb)
    into v_linked_child_ids,v_children
    from public.get_pickup_parent_board() b join public.students s on s.id=(b.read_model->>'studentId')::uuid;
  end if;
  select coalesce(array_agg(distinct sc.id),'{}'::uuid[]),
    coalesce(jsonb_agg(distinct jsonb_build_object('id',sc.id,'name',sc.name,'level',coalesce(sl.label_fr,sc.level_code),
      'teacherId',coalesce((select a.teacher_user_id::text from public.teacher_class_assignments a where a.class_id=sc.id and a.active order by a.is_homeroom desc limit 1),''),
      'teacherName',coalesce((select coalesce(p.full_name,p.username) from public.teacher_class_assignments a join public.profiles p on p.id=a.teacher_user_id where a.class_id=sc.id and a.active order by a.is_homeroom desc limit 1),''),
      'academicYear',ay.code,'studentCount',(select count(*)::integer from public.student_class_memberships m where m.class_id=sc.id and m.status='ACTIVE'))),'[]'::jsonb)
  into v_assigned_class_ids,v_classes from public.school_classes sc join public.academic_years ay on ay.id=sc.academic_year_id
  join public.school_levels sl on sl.code=sc.level_code where not sc.is_archived and (
    (public.current_user_has_role('TEACHER'::public.app_role) and exists(select 1 from public.teacher_class_assignments a where a.class_id=sc.id and a.teacher_user_id=v_uid and a.active))
    or exists(select 1 from public.student_class_memberships m join public.students s on s.id=m.student_id and s.status='ACTIVE' where m.class_id=sc.id and m.status='ACTIVE' and s.linked_profile_id=v_uid)
    or exists(select 1 from public.student_class_memberships m join public.students s on s.id=m.student_id and s.status='ACTIVE'
      join public.parent_child_links l on l.student_id=m.student_id and l.active and l.verified_by is not null where m.class_id=sc.id and m.status='ACTIVE' and l.parent_user_id=v_uid));
  if public.current_user_has_role('APP_ADMIN'::public.app_role) or public.current_user_has_role('ADMINISTRATIVE_PERSONNEL'::public.app_role) or public.current_user_has_role('MANAGER'::public.app_role) then
    select jsonb_build_object('activeClasses',(select count(*)::int from public.school_classes where not is_archived),
      'activeStudents',(select count(*)::int from public.students where status='ACTIVE'),
      'pendingAdmissions',(select count(*)::int from public.enrollment_applications where status in ('SUBMITTED','UNDER_REVIEW','NEED_DOCUMENTS')),
      'openInquiries',(select count(*)::int from public.public_school_inquiries where status in ('NEW','IN_PROGRESS'))) into v_counts;
  end if;
  return jsonb_build_object('linkedChildrenIds',to_jsonb(v_linked_child_ids),'assignedClassIds',to_jsonb(v_assigned_class_ids),
    'children',v_children,'classes',v_classes,'operationalCounts',v_counts);
end;
$$;
revoke all on function public.get_my_school_context() from public,anon;
grant execute on function public.get_my_school_context() to authenticated;

commit;
