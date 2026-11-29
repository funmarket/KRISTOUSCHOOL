begin;
select extensions.no_plan();

-- R4 fixtures are synthetic and this file rolls back all rows at the end.
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select ('10000000-0000-4000-9400-'||lpad(n::text,12,'0'))::uuid,'authenticated','authenticated',
  'r4-'||n||'@example.invalid','','2026-01-01T00:00:00Z','{}',
  jsonb_build_object('username','r4_user_'||n,'full_name','R4 synthetic user '||n,'requested_role','TEACHER'),now(),now()
from (values (1),(3),(4),(5),(6),(7),(8)) u(n);
update public.profiles set account_status='APPROVED' where id::text like '10000000-0000-4000-9400-%';
delete from public.role_assignments where user_id::text like '10000000-0000-4000-9400-%';
insert into public.role_assignments(user_id,role,active)
values ('10000000-0000-4000-9400-000000000001','APP_ADMIN',true),
 ('10000000-0000-4000-9400-000000000003','TEACHER',true),
 ('10000000-0000-4000-9400-000000000004','TEACHER',true),
 ('10000000-0000-4000-9400-000000000005','TEACHER',true),
 ('10000000-0000-4000-9400-000000000006','TEACHER',true),
 ('10000000-0000-4000-9400-000000000007','MANAGER',true),
 ('10000000-0000-4000-9400-000000000008','ADMINISTRATIVE_PERSONNEL',true);

insert into public.school_classes(id,academic_year_id,level_code,name,capacity,created_by)
select ('10000000-0000-4000-9400-'||lpad(n::text,12,'0'))::uuid,y.id,'CP','R4 schedule class '||n,24,
  '10000000-0000-4000-9400-000000000001'
from generate_series(20,21) n join public.academic_years y on y.code='2026-2027';
insert into public.teacher_class_assignments(teacher_user_id,class_id,is_homeroom,active,assigned_by)
values
 ('10000000-0000-4000-9400-000000000003','10000000-0000-4000-9400-000000000020',true,true,'10000000-0000-4000-9400-000000000001'),
 ('10000000-0000-4000-9400-000000000004','10000000-0000-4000-9400-000000000020',false,true,'10000000-0000-4000-9400-000000000001'),
 ('10000000-0000-4000-9400-000000000005','10000000-0000-4000-9400-000000000021',true,true,'10000000-0000-4000-9400-000000000001');

create temp table pg_temp.r4_refs(ref_key text primary key,ref_id uuid) on commit drop;
grant select,insert,update on pg_temp.r4_refs to authenticated;
create function pg_temp.save_r4_ref(p_key text,p_id uuid) returns uuid language plpgsql as $$
begin insert into pg_temp.r4_refs values(p_key,p_id) on conflict(ref_key) do update set ref_id=excluded.ref_id; return p_id; end;
$$;
create function pg_temp.set_r4_actor(p_id uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub',p_id::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',p_id::text,'role','authenticated')::text,true);
end;
$$;

-- Create one schoolwide default and a current-day policy for each test class.
select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000001');
set local role authenticated;
select extensions.is(public.create_pickup_dismissal_policy(null::uuid,0::smallint,'08:00','15:00','2030-01-01','2030-06-30','R4 schoolwide default')->>'timezone',
  'Africa/Tunis','APP_ADMIN retains schoolwide policy authority');
select extensions.ok(pg_temp.save_r4_ref('default',(public.create_pickup_dismissal_policy(null::uuid,1::smallint,'08:00','15:00',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R4 current weekday school default')->>'policyId')::uuid) is not null,
  'APP_ADMIN can create a current-day schoolwide policy for read-model visibility');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000003');
set local role authenticated;
select extensions.ok(pg_temp.save_r4_ref('own_class',(public.create_pickup_dismissal_policy(
  '10000000-0000-4000-9400-000000000020',extract(dow from (clock_timestamp() at time zone 'Africa/Tunis')::date)::smallint,
  '08:00','23:59',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R4 homeroom class policy')->>'policyId')::uuid) is not null,
  'active homeroom Teacher can create a weekly policy for their own class');
select extensions.is((select count(*)::integer from jsonb_array_elements(public.list_pickup_dismissal_policies(false)) p
  where p->>'classId'='10000000-0000-4000-9400-000000000020' or p->>'classId' is null),3,
  'homeroom Teacher sees own class policies and read-only schoolwide defaults');
select extensions.throws_ok($$select public.create_pickup_dismissal_policy(null::uuid,2::smallint,'08:00','15:00','2030-01-01',null,'Teacher schoolwide attempt')$$,
  'P0001','pickup_app_admin_required','Teacher cannot create a schoolwide default');
select extensions.throws_ok($$select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000021',2::smallint,'08:00','15:00','2030-01-01',null,'Cross class attempt')$$,
  'P0001','dismissal_policy_authority_required','homeroom Teacher cannot write another class policy');
select public.replace_pickup_dismissal_policy((select ref_id from pg_temp.r4_refs where ref_key='own_class'),
  '08:00','23:59',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R4 homeroom replacement');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000001');
set local role authenticated;
select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000021',
  extract(dow from (clock_timestamp() at time zone 'Africa/Tunis')::date)::smallint,
  '08:00','23:59',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R4 other class policy');
select pg_temp.save_r4_ref('cross_class',(public.create_pickup_dismissal_policy(
  '10000000-0000-4000-9400-000000000020',
  ((extract(dow from (clock_timestamp() at time zone 'Africa/Tunis')::date)::integer+1)%7)::smallint,
  '08:00','23:59',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R4 cross-class active policy')->>'policyId')::uuid);
select extensions.throws_ok($$select public.create_pickup_dismissal_policy(null::uuid,0::smallint,'09:00','16:00','2030-02-01','2030-03-01','R4 overlap rejection')$$,
  'P0001','dismissal_policy_overlaps_existing','overlapping active policies are rejected');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000004');
set local role authenticated;
select extensions.throws_ok($$select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000020',2::smallint,'08:00','15:00','2030-01-01',null,'Non homeroom attempt')$$,
  'P0001','dismissal_policy_authority_required','assigned non-homeroom Teacher cannot create policies');
select extensions.throws_ok($$select public.list_pickup_dismissal_policies(false)$$,
  'P0001','dismissal_policy_authority_required','assigned non-homeroom Teacher cannot list policies');
select extensions.throws_ok($$select public.adjust_class_session_timing('10000000-0000-4000-9400-000000000020',0,0,'10000000-0000-4000-9400-000000000090',null,'R4 non-homeroom reset')$$,
  'P0001','timing_authority_required','same-day timing reset requires homeroom assignment for Teacher');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000005');
set local role authenticated;
select extensions.throws_ok($$select public.replace_pickup_dismissal_policy((select ref_id from pg_temp.r4_refs where ref_key='cross_class'),'08:00','15:00','2030-01-01',null,'Cross-class replace')$$,
  'P0001','dismissal_policy_authority_required','homeroom Teacher cannot replace another class policy');
select extensions.throws_ok($$select public.adjust_class_session_timing('10000000-0000-4000-9400-000000000020',0,0,'10000000-0000-4000-9400-000000000094',null,'R4 cross-class reset')$$,
  'P0001','timing_authority_required','homeroom Teacher cannot reset another class timing');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000007');
set local role authenticated;
select extensions.throws_ok($$select public.create_pickup_dismissal_policy(null::uuid,4::smallint,'08:00','15:00','2030-01-01',null,'R4 undocumented Manager grant')$$,
  'P0001','pickup_app_admin_required','Manager has no inferred weekly schoolwide write grant');
select extensions.throws_ok($$select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000020',4::smallint,'08:00','15:00','2030-01-01',null,'R4 undocumented Manager class grant')$$,
  'P0001','dismissal_policy_authority_required','Manager has no inferred weekly class write grant');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000008');
set local role authenticated;
select extensions.throws_ok($$select public.create_pickup_dismissal_policy(null::uuid,5::smallint,'08:00','15:00','2030-01-01',null,'R4 undocumented Office grant')$$,
  'P0001','pickup_app_admin_required','Administrative Personnel has no inferred weekly schoolwide write grant');
select extensions.throws_ok($$select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000020',5::smallint,'08:00','15:00','2030-01-01',null,'R4 undocumented Office class grant')$$,
  'P0001','dismissal_policy_authority_required','Administrative Personnel has no inferred weekly class write grant');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000006');
set local role authenticated;
select extensions.throws_ok($$select public.create_pickup_dismissal_policy('10000000-0000-4000-9400-000000000020',3::smallint,'08:00','15:00','2030-01-01',null,'Unassigned attempt')$$,
  'P0001','dismissal_policy_authority_required','unassigned Teacher cannot create policies');
select extensions.throws_ok($$select public.list_pickup_dismissal_policies(false)$$,
  'P0001','dismissal_policy_authority_required','unassigned Teacher cannot list policies');
select extensions.throws_ok($$select public.adjust_class_session_timing('10000000-0000-4000-9400-000000000020',0,0,'10000000-0000-4000-9400-000000000091',null,'R4 unassigned reset')$$,
  'P0001','timing_authority_required','unassigned Teacher cannot reset same-day timing');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000003');
set local role authenticated;
select extensions.is((select read_model->>'canManageWeeklySchedule' from public.get_pickup_staff_board(null)
  where read_model->>'rowKind'='CLASS_SUMMARY' and class_id='10000000-0000-4000-9400-000000000020'),
  'true','homeroom Teacher board exposes schedule controls without requiring pickup cycles');
select extensions.is((select read_model->>'opensAt' from public.get_pickup_staff_board(null)
  where read_model->>'rowKind'='CLASS_SUMMARY' and class_id='10000000-0000-4000-9400-000000000020'),
  '08:00:00','zero-cycle class summary includes the effective schedule window');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9400-000000000020',0,0,
  '10000000-0000-4000-9400-000000000092',null,'R4 homeroom reset')->>'version')::integer,1,
  'homeroom Teacher retains same-day reset authority on their own class');
reset role;

select pg_temp.set_r4_actor('10000000-0000-4000-9400-000000000001');
set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9400-000000000020',0,1,
  '10000000-0000-4000-9400-000000000093',null,'R4 admin reset')->>'version')::integer,2,
  'APP_ADMIN retains same-day timing authority');
select extensions.ok(has_function_privilege('authenticated','public.list_pickup_dismissal_policies(boolean)','EXECUTE'),
  'authenticated can call the authorization-checked policy reader');
select extensions.ok(not has_function_privilege('anon','public.list_pickup_dismissal_policies(boolean)','EXECUTE'),
  'anon cannot call the policy reader');
reset role;

select * from extensions.finish();
rollback;
