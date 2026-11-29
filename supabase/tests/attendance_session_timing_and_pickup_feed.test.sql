begin;
select extensions.no_plan();
-- P1_FIXTURE_BEGIN: synthetic, isolated/rollback test data only.
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,'authenticated','authenticated','p1-'||n||'@example.invalid','',now(),'{}',
 jsonb_build_object('username','p1_user_'||n,'full_name','P1 synthetic user '||n,'requested_role',role),now(),now()
from (values (1,'APP_ADMIN'),(2,'ADMINISTRATIVE_PERSONNEL'),(3,'TEACHER'),(4,'TEACHER'),(5,'MANAGER'),(6,'PARENT'),(7,'STUDENT'),(8,'SCHOOL_STAFF')) u(n,role);
update public.profiles set account_status='APPROVED' where id::text like '10000000-0000-4000-9500-%';
delete from public.role_assignments where user_id::text like '10000000-0000-4000-9500-%';
insert into public.role_assignments(user_id,role,active)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,role::public.app_role,true
from (values (1,'APP_ADMIN'),(2,'ADMINISTRATIVE_PERSONNEL'),(3,'TEACHER'),(4,'TEACHER'),(5,'MANAGER'),(6,'PARENT'),(7,'STUDENT'),(8,'SCHOOL_STAFF')) u(n,role);
insert into public.school_classes(id,academic_year_id,level_code,name,capacity,created_by)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,y.id,'CP','P1 synthetic class '||n,30,'10000000-0000-4000-9500-000000000001'
from generate_series(20,22) n cross join public.academic_years y where y.code='2026-2027';
insert into public.teacher_class_assignments(teacher_user_id,class_id,is_homeroom,active,assigned_by)
values ('10000000-0000-4000-9500-000000000003','10000000-0000-4000-9500-000000000020',true,true,'10000000-0000-4000-9500-000000000001'),
 ('10000000-0000-4000-9500-000000000004','10000000-0000-4000-9500-000000000021',true,true,'10000000-0000-4000-9500-000000000001');
insert into public.students(id,student_code,full_name,birth_date,status,created_by)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,'P1-'||n,'P1 synthetic pupil '||n,'2018-01-01','ACTIVE','10000000-0000-4000-9500-000000000001' from generate_series(30,35) n;
insert into public.student_class_memberships(id,student_id,class_id,academic_year_id,status,started_at,assigned_by)
select ('10000000-0000-4000-9500-'||lpad((n+10)::text,12,'0'))::uuid,('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,
 '10000000-0000-4000-9500-000000000020',y.id,'ACTIVE',(clock_timestamp() at time zone 'Africa/Tunis')::date-2,'10000000-0000-4000-9500-000000000001'
from generate_series(30,35) n cross join public.academic_years y where y.code='2026-2027';
insert into public.dismissal_policies(id,class_id,weekday,opens_at,closes_at,effective_from,revision,active,created_by)
select ('10000000-0000-4000-9500-'||lpad((n+30)::text,12,'0'))::uuid,('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,
 extract(dow from (clock_timestamp() at time zone 'Africa/Tunis')::date)::smallint,'00:00','14:00',(clock_timestamp() at time zone 'Africa/Tunis')::date-2,1,true,'10000000-0000-4000-9500-000000000001' from generate_series(20,22) n;
insert into public.dismissal_policies(id,class_id,weekday,opens_at,closes_at,effective_from,revision,active,created_by)
values ('10000000-0000-4000-9500-000000000053','10000000-0000-4000-9500-000000000020',
 extract(dow from ((clock_timestamp() at time zone 'Africa/Tunis')::date-1))::smallint,'00:00','23:59:59',(clock_timestamp() at time zone 'Africa/Tunis')::date-2,1,true,'10000000-0000-4000-9500-000000000001');
insert into public.parent_child_links(parent_user_id,student_id,relationship_label,active,verified_by)
select '10000000-0000-4000-9500-000000000006',id,'Parent',true,'10000000-0000-4000-9500-000000000001' from public.students where student_code like 'P1-%';
insert into public.authorized_pickup_persons(id,student_id,display_name,relationship_label,verification_method,verification_reference,verified_by,verified_at,valid_from,valid_until)
select ('10000000-0000-4000-9500-'||lpad((n+40)::text,12,'0'))::uuid,('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,
 'P1 verified synthetic collector','Parent','ID checked','P1-test-reference','10000000-0000-4000-9500-000000000001',now(),(clock_timestamp() at time zone 'Africa/Tunis')::date-2,(clock_timestamp() at time zone 'Africa/Tunis')::date+1 from generate_series(30,35) n;
insert into public.pickup_cycles(cycle_id,student_id,school_date,class_id,academic_year_id,membership_id,dismissal_policy_id,policy_revision)
select '10000000-0000-4000-9500-000000000060','10000000-0000-4000-9500-000000000034',(clock_timestamp() at time zone 'Africa/Tunis')::date-1,
 '10000000-0000-4000-9500-000000000020',academic_year_id,'10000000-0000-4000-9500-000000000044','10000000-0000-4000-9500-000000000053',1 from public.school_classes where id='10000000-0000-4000-9500-000000000020';
insert into public.early_departure_requests(id,student_id,membership_id,requested_by,collector_id,reason,status,reviewed_by,reviewed_at,review_reason,completed_at,released_by_user_id,school_date)
values('10000000-0000-4000-9500-000000000080','10000000-0000-4000-9500-000000000035','10000000-0000-4000-9500-000000000045','10000000-0000-4000-9500-000000000006','10000000-0000-4000-9500-000000000075','P1 synthetic completed departure','COMPLETED','10000000-0000-4000-9500-000000000001',now(),'Verified',now(),'10000000-0000-4000-9500-000000000001',(clock_timestamp() at time zone 'Africa/Tunis')::date);
-- P1_FIXTURE_END

-- Freeze only the private server-clock dependency inside this rolled-back test.
-- Public RPCs accept no caller clock; all validation/mutations are real.
create or replace function public.pickup_class_timing_now() returns timestamptz
language sql volatile set search_path=pg_catalog as $$
 select (((clock_timestamp() at time zone 'Africa/Tunis')::date + time '12:00') at time zone 'Africa/Tunis');
$$;
select extensions.ok((select relrowsecurity from pg_class where oid='public.class_session_timing_overrides'::regclass),'class_session_timing_overrides RLS enabled');
select extensions.ok(not has_table_privilege('authenticated','public.class_session_timing_overrides','SELECT,INSERT,UPDATE,DELETE'),'class_session_timing_overrides denies direct clients');
select extensions.ok((select relrowsecurity from pg_class where oid='public.class_session_timing_events'::regclass),'class_session_timing_events RLS enabled');
select extensions.ok(not has_table_privilege('authenticated','public.class_session_timing_events','SELECT,INSERT,UPDATE,DELETE'),'class_session_timing_events denies direct clients');
select extensions.ok((select relrowsecurity from pg_class where oid='public.class_session_timing_requests'::regclass),'class_session_timing_requests RLS enabled');
select extensions.ok(not has_table_privilege('authenticated','public.class_session_timing_requests','SELECT,INSERT,UPDATE,DELETE'),'class_session_timing_requests denies direct clients');
select extensions.ok(has_function_privilege('authenticated','public.get_class_session_timing(uuid,date)','EXECUTE'),'get_class_session_timing(uuid,date) authenticated execute');
select extensions.ok(not has_function_privilege('anon','public.get_class_session_timing(uuid,date)','EXECUTE'),'get_class_session_timing(uuid,date) anon denied');
select extensions.ok(not exists(select 1 from pg_proc p, lateral aclexplode(p.proacl) acl where p.oid='public.get_class_session_timing(uuid,date)'::regprocedure and acl.grantee=0 and acl.privilege_type='EXECUTE'),'get_class_session_timing(uuid,date) PUBLIC denied');
select extensions.ok(has_function_privilege('authenticated','public.adjust_class_session_timing(uuid,integer,integer,uuid,date,text)','EXECUTE'),'adjust_class_session_timing(uuid,integer,integer,uuid,date,text) authenticated execute');
select extensions.ok(not has_function_privilege('anon','public.adjust_class_session_timing(uuid,integer,integer,uuid,date,text)','EXECUTE'),'adjust_class_session_timing(uuid,integer,integer,uuid,date,text) anon denied');
select extensions.ok(not exists(select 1 from pg_proc p, lateral aclexplode(p.proacl) acl where p.oid='public.adjust_class_session_timing(uuid,integer,integer,uuid,date,text)'::regprocedure and acl.grantee=0 and acl.privilege_type='EXECUTE'),'adjust_class_session_timing(uuid,integer,integer,uuid,date,text) PUBLIC denied');
select extensions.ok(not has_function_privilege('authenticated','public.pickup_class_timing_now()','EXECUTE'),'clock helper private');
select extensions.ok(to_regprocedure('public.save_attendance_register(uuid,date,integer,text,uuid,jsonb,boolean,text,uuid)') is not null,'exact nine-argument attendance signature remains');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'version')::text,'0','no override starts at version zero');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,0,'10000000-0000-4000-9500-000000000100',null,'Extension')->>'version')::text,'1','adjust/reset returns version 1');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'deltaMinutesTotal')::text,'15','applied total at version 1');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'closesAt')::text,'14:15:00','closing time at version 1');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',60,1,'10000000-0000-4000-9500-000000000101',null,'Extension')->>'version')::text,'2','adjust/reset returns version 2');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'deltaMinutesTotal')::text,'75','applied total at version 2');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'closesAt')::text,'15:15:00','closing time at version 2');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',0,2,'10000000-0000-4000-9500-000000000102',null,'Extension')->>'version')::text,'3','adjust/reset returns version 3');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'deltaMinutesTotal')::text,'0','applied total at version 3');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'closesAt')::text,'14:00:00','closing time at version 3');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,3,'10000000-0000-4000-9500-000000000103',null,'Extension')->>'version')::text,'4','adjust/reset returns version 4');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'deltaMinutesTotal')::text,'15','applied total at version 4');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'closesAt')::text,'14:15:00','closing time at version 4');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,2,'10000000-0000-4000-9500-000000000104',null,'Extension')$p1$,'P0001','version_conflict','stale pre-reset version rejected');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,3,'10000000-0000-4000-9500-000000000103',null,'  Extension  ')->>'version')::text,'4','identical normalized retry returns original receipt');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,3,'10000000-0000-4000-9500-000000000103',null,'Changed')$p1$,'P0001','idempotency_payload_mismatch','changed reason rejected');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',60,3,'10000000-0000-4000-9500-000000000103',null,'Extension')$p1$,'P0001','idempotency_payload_mismatch','changed delta rejected');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',null,4,'10000000-0000-4000-9500-000000000105',null,'Extension')$p1$,'P0001','invalid_timing_delta','NULL delta denied');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,null,'10000000-0000-4000-9500-000000000105',null,'Extension')$p1$,'P0001','version_conflict','NULL version denied');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,4,null,null,'Extension')$p1$,'P0001','invalid_request_id','NULL request denied');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,4,'10000000-0000-4000-9500-000000000105',(clock_timestamp() at time zone 'Africa/Tunis')::date+(-1),'Extension')$p1$,'P0001','same_day_timing_required','non-today date denied -1');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,4,'10000000-0000-4000-9500-000000000105',(clock_timestamp() at time zone 'Africa/Tunis')::date+(1),'Extension')$p1$,'P0001','same_day_timing_required','non-today date denied 1');
reset role;
select extensions.is((select count(*) from public.class_session_timing_events)::text,'4','replays/denials create no extra audit events');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000021',0,0,'10000000-0000-4000-9500-000000000110',null,'Extension')->>'version')::text,'1','Reset without override creates version-one tombstone');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000004',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000004","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.get_class_session_timing('10000000-0000-4000-9500-000000000020')$p1$,'P0001','timing_authority_required','other-class teacher denied');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000005',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000005","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.get_class_session_timing('10000000-0000-4000-9500-000000000020')$p1$,'P0001','timing_authority_required','unprivileged role denied 5');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000006',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000006","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.get_class_session_timing('10000000-0000-4000-9500-000000000020')$p1$,'P0001','timing_authority_required','unprivileged role denied 6');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000007',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000007","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.get_class_session_timing('10000000-0000-4000-9500-000000000020')$p1$,'P0001','timing_authority_required','unprivileged role denied 7');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000008',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000008","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.get_class_session_timing('10000000-0000-4000-9500-000000000020')$p1$,'P0001','timing_authority_required','unprivileged role denied 8');
reset role; delete from public.manager_capability_grants where manager_user_id='10000000-0000-4000-9500-000000000005'; insert into public.manager_capability_grants(manager_user_id,capability,active,granted_by) values('10000000-0000-4000-9500-000000000005','CLASSES_ROSTER_VIEW',true,'10000000-0000-4000-9500-000000000001');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000005',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000005","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'version')::text,'4','Manager capability allowed CLASSES_ROSTER_VIEW');
reset role; delete from public.manager_capability_grants where manager_user_id='10000000-0000-4000-9500-000000000005'; insert into public.manager_capability_grants(manager_user_id,capability,active,granted_by) values('10000000-0000-4000-9500-000000000005','CLASSES_MANAGE',true,'10000000-0000-4000-9500-000000000001');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000005',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000005","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'version')::text,'4','Manager capability allowed CLASSES_MANAGE');
reset role; delete from public.manager_capability_grants where manager_user_id='10000000-0000-4000-9500-000000000005'; insert into public.manager_capability_grants(manager_user_id,capability,active,granted_by) values('10000000-0000-4000-9500-000000000005','FULL_ACCESS',true,'10000000-0000-4000-9500-000000000001');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000005',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000005","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'version')::text,'4','Manager capability allowed FULL_ACCESS');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000002',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000002","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'version')::text,'4','Office authorized');
reset role; update public.teacher_class_assignments set active=false where teacher_user_id='10000000-0000-4000-9500-000000000003';
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,3,'10000000-0000-4000-9500-000000000103',null,'Extension')$p1$,'P0001','timing_authority_required','revoked teacher cannot replay successful request');
reset role; update public.teacher_class_assignments set active=true where teacher_user_id='10000000-0000-4000-9500-000000000003';
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',0,4,'10000000-0000-4000-9500-000000000111',null,'Extension')->>'version')::text,'5','reset before boundary test');
reset role; update public.dismissal_policies set closes_at='23:30' where id='10000000-0000-4000-9500-000000000050';
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',60,5,'10000000-0000-4000-9500-000000000112',null,'Extension')->>'closesAt')::text,'23:59:00','23:30 plus 60 clamps without midnight wrap');
select extensions.is((public.get_class_session_timing('10000000-0000-4000-9500-000000000020')->>'deltaMinutesTotal')::text,'29','clamp records 29 actually applied minutes');
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,6,'10000000-0000-4000-9500-000000000113',null,'Extension')$p1$,'P0001','schedule_window_max_reached','already-max override denied');
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',0,6,'10000000-0000-4000-9500-000000000114',null,'Extension')->>'version')::text,'7','boundary override reset');
reset role; update public.dismissal_policies set closes_at='23:59' where id='10000000-0000-4000-9500-000000000050';
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,7,'10000000-0000-4000-9500-000000000115',null,'Extension')$p1$,'P0001','schedule_window_max_reached','base at max denied');
reset role; update public.dismissal_policies set closes_at='23:59:59' where id='10000000-0000-4000-9500-000000000050';
create function pg_temp.p1_save(v integer,rid uuid,entries jsonb) returns jsonb language sql as $$
 select public.save_attendance_register('10000000-0000-4000-9500-000000000020',(clock_timestamp() at time zone 'Africa/Tunis')::date,v,public.get_attendance_register('10000000-0000-4000-9500-000000000020',(clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000003')->>'rosterFingerprint',rid,entries,true,'P1 correction evidence','10000000-0000-4000-9500-000000000003'); $$;
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((pg_temp.p1_save(0,'10000000-0000-4000-9500-000000000200','[{"studentId": "10000000-0000-4000-9500-000000000030", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000031", "mark": "LATE"}, {"studentId": "10000000-0000-4000-9500-000000000032", "mark": "ABSENT"}, {"studentId": "10000000-0000-4000-9500-000000000033", "mark": "EXCUSED"}, {"studentId": "10000000-0000-4000-9500-000000000034", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000035", "mark": "PRESENT"}]'::jsonb)->>'status')::text,'SUBMITTED','initial submission auto-feeds Pickup');
select extensions.is((pg_temp.p1_save(0,'10000000-0000-4000-9500-000000000200','[{"studentId": "10000000-0000-4000-9500-000000000030", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000031", "mark": "LATE"}, {"studentId": "10000000-0000-4000-9500-000000000032", "mark": "ABSENT"}, {"studentId": "10000000-0000-4000-9500-000000000033", "mark": "EXCUSED"}, {"studentId": "10000000-0000-4000-9500-000000000034", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000035", "mark": "PRESENT"}]'::jsonb)->>'version')::text,'1','same attendance request replays without another write');
reset role;
select extensions.is((select count(*) from public.pickup_cycles where class_id='10000000-0000-4000-9500-000000000020' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date)::text,'2','PRESENT and LATE only; prior open and completed departure skipped');
select extensions.is((select count(*) from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000034')::text,'1','prior-day open cycle preserved');
select extensions.is((select count(*) from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000035')::text,'0','completed early departure has no normal cycle');
select extensions.is((select count(*) from public.pickup_events where class_id='10000000-0000-4000-9500-000000000020' and action='CYCLE_PROVISIONED')::text,'2','one provision event per actual insert');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((pg_temp.p1_save(1,'10000000-0000-4000-9500-000000000201','[{"studentId": "10000000-0000-4000-9500-000000000030", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000031", "mark": "LATE"}, {"studentId": "10000000-0000-4000-9500-000000000032", "mark": "ABSENT"}, {"studentId": "10000000-0000-4000-9500-000000000033", "mark": "EXCUSED"}, {"studentId": "10000000-0000-4000-9500-000000000034", "mark": "PRESENT"}, {"studentId": "10000000-0000-4000-9500-000000000035", "mark": "PRESENT"}]'::jsonb)->>'version')::text,'2','new correction request can resave without duplicate cycles');
select extensions.is((pg_temp.p1_save(2,'10000000-0000-4000-9500-000000000202','[{"studentId": "10000000-0000-4000-9500-000000000032", "mark": "PRESENT"}]'::jsonb)->>'version')::text,'3','ABSENT to PRESENT provisions newly eligible pupil');
reset role;
select extensions.is((select count(*) from public.pickup_cycles where class_id='10000000-0000-4000-9500-000000000020' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date)::text,'3','correction added exactly one cycle');
update public.pickup_cycles set state='PARENT_ARRIVED',version=2,arrival_at=clock_timestamp(),arrival_actor_user_id='10000000-0000-4000-9500-000000000006',collector_id='10000000-0000-4000-9500-000000000070' where student_id='10000000-0000-4000-9500-000000000030' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date;
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((pg_temp.p1_save(3,'10000000-0000-4000-9500-000000000203','[{"studentId": "10000000-0000-4000-9500-000000000030", "mark": "ABSENT"}]'::jsonb)->>'version')::text,'4','PRESENT to ABSENT correction retained');
reset role;
select extensions.is((select count(*) from public.pickup_cycles where class_id='10000000-0000-4000-9500-000000000020' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date)::text,'3','attendance correction never deletes custody history');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.release_pupil((select cycle_id from public.get_pickup_staff_board('10000000-0000-4000-9500-000000000020') where student_id='10000000-0000-4000-9500-000000000030'),'10000000-0000-4000-9500-000000000070','10000000-0000-4000-9500-000000000210',2,true,null)$p1$,'P0001','attendance_ineligible','live eligibility blocks release after absence correction');
reset role;
insert into public.school_calendar_events(id,title,category,start_date,end_date,created_by,audience_mode) values('10000000-0000-4000-9500-000000000090','P1 synthetic closure','CLOSURE',(clock_timestamp() at time zone 'Africa/Tunis')::date,(clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000001','WHOLE_SCHOOL');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((pg_temp.p1_save(4,'10000000-0000-4000-9500-000000000204','[{"studentId": "10000000-0000-4000-9500-000000000033", "mark": "PRESENT"}]'::jsonb)->>'version')::text,'5','closure does not abort attendance correction');
reset role;
select extensions.is((select count(*) from public.pickup_cycles where class_id='10000000-0000-4000-9500-000000000020' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date)::text,'3','closure prevents new cycle');
update public.school_calendar_events set status='CANCELLED',cancellation_reason='P1 test reopening' where id='10000000-0000-4000-9500-000000000090'; update public.dismissal_policies set closes_at='14:00' where id='10000000-0000-4000-9500-000000000050';
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,7,'10000000-0000-4000-9500-000000000116',null,'Extension')->>'version')::text,'8','timing overlay adjusts an existing custody cycle');
reset role;
select extensions.is((public.pickup_resolve_schedule('10000000-0000-4000-9500-000000000030',(clock_timestamp() at time zone 'Africa/Tunis')::date)->>'closesAt')::text,'14:15:00','canonical schedule uses timing overlay');
select extensions.is((public.pickup_resolve_schedule('10000000-0000-4000-9500-000000000030',(clock_timestamp() at time zone 'Africa/Tunis')::date)->>'policyRevision')::text,'1','resolver preserves dismissal policy revision');
select extensions.is((select policy_revision from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000030' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date)::text,'1','existing cycle revision unchanged');
select extensions.is((public.pickup_resolve_schedule('10000000-0000-4000-9500-000000000030',(clock_timestamp() at time zone 'Africa/Tunis')::date)->>'dismissalPolicyId')::text,'10000000-0000-4000-9500-000000000050','canonical dismissal policy identity retained');
select extensions.throws_ok($p1$delete from public.class_session_timing_events$p1$,'P0001','class_session_timing_audit_immutable','audit cannot be deleted');
select extensions.throws_ok($p1$update public.class_session_timing_events set reason='tampered'$p1$,'P0001','class_session_timing_audit_immutable','audit cannot be updated');
create temporary sequence p1_clock_calls;
create or replace function public.pickup_class_timing_now() returns timestamptz language sql volatile set search_path=pg_catalog as $$
 select ((((clock_timestamp() at time zone 'Africa/Tunis')::date + case when nextval('pg_temp.p1_clock_calls')>1 then 1 else 0 end) + time '12:00') at time zone 'Africa/Tunis'); $$;
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($p1$select public.adjust_class_session_timing('10000000-0000-4000-9500-000000000020',15,8,'10000000-0000-4000-9500-000000000117',null,'Extension')$p1$,'P0001','same_day_timing_required','midnight after lock wait rejected without switching locked date');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.is(jsonb_typeof(public.list_pickup_dismissal_policies()),'array','APP_ADMIN can list policies');
select extensions.ok(public.list_pickup_dismissal_policies() @> '[{"id":"10000000-0000-4000-9500-000000000050","className":"P1 synthetic class 20","revision":1}]'::jsonb,'reader includes class identity and revision');
select extensions.throws_ok('select * from public.dismissal_policies','42501',null,'direct policy reads remain forbidden');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000002',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000002","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok('select public.list_pickup_dismissal_policies()','P0001','dismissal_policy_authority_required','ADMINISTRATIVE_PERSONNEL cannot list policies');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is(jsonb_array_length(public.list_pickup_dismissal_policies()),1,'homeroom TEACHER sees only own class policies when listing');
select extensions.ok(public.list_pickup_dismissal_policies() @> '[{"classId":"10000000-0000-4000-9500-000000000020"}]'::jsonb,'homeroom TEACHER sees own class policy');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000005',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000005","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok('select public.list_pickup_dismissal_policies()','P0001','dismissal_policy_authority_required','MANAGER cannot list policies');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000006',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000006","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok('select public.list_pickup_dismissal_policies()','P0001','dismissal_policy_authority_required','PARENT cannot list policies');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000007',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000007","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok('select public.list_pickup_dismissal_policies()','P0001','dismissal_policy_authority_required','STUDENT cannot list policies');
reset role; select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000008',true); select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000008","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok('select public.list_pickup_dismissal_policies()','P0001','dismissal_policy_authority_required','SCHOOL_STAFF cannot list policies');
reset role; select * from extensions.finish(); rollback;
