begin;
select extensions.no_plan();
create or replace function public.pickup_class_timing_now() returns timestamptz
language sql volatile set search_path=pg_catalog as $$
 select ((clock_timestamp() at time zone 'Africa/Tunis')::date + time '12:00') at time zone 'Africa/Tunis';
$$;
-- R2_FIXTURE_BEGIN: synthetic, isolated/rollback test data only.
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,'authenticated','authenticated','p1-'||n||'@example.invalid','',now(),'{}',
 jsonb_build_object('username','p1_user_'||n,'full_name','P1 synthetic user '||n,'requested_role',role),now(),now()
from (values (1,'APP_ADMIN'),(2,'ADMINISTRATIVE_PERSONNEL'),(3,'TEACHER'),(4,'TEACHER'),(5,'MANAGER'),(6,'PARENT'),(7,'STUDENT'),(8,'SCHOOL_STAFF')) u(n,role);
update public.profiles set account_status='APPROVED' where id::text like '10000000-0000-4000-9500-%';
delete from public.role_assignments where user_id::text like '10000000-0000-4000-9500-%';
insert into public.role_assignments(user_id,role,active)
select ('10000000-0000-4000-9500-'||lpad(n::text,12,'0'))::uuid,role::public.app_role,true
from (values (1,'APP_ADMIN'),(2,'ADMINISTRATIVE_PERSONNEL'),(3,'TEACHER'),(4,'TEACHER'),(5,'MANAGER'),(6,'PARENT'),(7,'STUDENT'),(8,'SCHOOL_STAFF')) u(n,role);
insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values('10000000-0000-4000-9500-000000000009','authenticated','authenticated','r2-outsider@example.invalid','',now(),'{}','{"username":"r2_outsider","full_name":"R2 Outsider","requested_role":"PARENT"}',now(),now());
update public.profiles set account_status='APPROVED' where id='10000000-0000-4000-9500-000000000009';
delete from public.role_assignments where user_id='10000000-0000-4000-9500-000000000009';
insert into public.role_assignments(user_id,role,active) values('10000000-0000-4000-9500-000000000009','PARENT',true);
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

select extensions.ok(has_function_privilege('authenticated','public.cancel_early_departure_request(uuid,uuid,integer,text)','EXECUTE'),'authenticated may invoke early-departure revocation RPC');
select extensions.ok(not has_function_privilege('anon','public.cancel_early_departure_request(uuid,uuid,integer,text)','EXECUTE'),'anon cannot invoke early-departure revocation RPC');
select extensions.ok(not has_function_privilege('authenticated','public.reconcile_pickup_class_day(uuid,date)','EXECUTE'),'class/day reconciler stays private');
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($$select public.reconcile_pickup_class_day('10000000-0000-4000-9500-000000000021',(clock_timestamp() at time zone 'Africa/Tunis')::date)$$,'42501',null,'assigned teacher cannot directly reconcile a different class');
reset role;

-- Submitted attendance before any cycle: PRESENT/LATE only, excludes absent, excused, unmarked, completed departure.
insert into public.attendance_registers(id,academic_year_id,class_id,teacher_user_id,school_date,status,version,submitted_at,submitted_by)
select '10000000-0000-4000-9500-000000000200',id,'10000000-0000-4000-9500-000000000020','10000000-0000-4000-9500-000000000003',
 (clock_timestamp() at time zone 'Africa/Tunis')::date,'SUBMITTED',1,now(),'10000000-0000-4000-9500-000000000003'
from public.academic_years where code='2026-2027';
insert into public.attendance_entries(register_id,student_id,membership_id,mark,updated_by) values
 ('10000000-0000-4000-9500-000000000200','10000000-0000-4000-9500-000000000030','10000000-0000-4000-9500-000000000040','PRESENT','10000000-0000-4000-9500-000000000003'),
 ('10000000-0000-4000-9500-000000000200','10000000-0000-4000-9500-000000000031','10000000-0000-4000-9500-000000000041','LATE','10000000-0000-4000-9500-000000000003'),
 ('10000000-0000-4000-9500-000000000200','10000000-0000-4000-9500-000000000032','10000000-0000-4000-9500-000000000042','ABSENT','10000000-0000-4000-9500-000000000003'),
 ('10000000-0000-4000-9500-000000000200','10000000-0000-4000-9500-000000000033','10000000-0000-4000-9500-000000000043','EXCUSED','10000000-0000-4000-9500-000000000003'),
 ('10000000-0000-4000-9500-000000000200','10000000-0000-4000-9500-000000000035','10000000-0000-4000-9500-000000000045','PRESENT','10000000-0000-4000-9500-000000000003');

select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true);
set local role authenticated;
select extensions.is((public.provision_pickup_cycles((clock_timestamp() at time zone 'Africa/Tunis')::date)->>'provisionedCount')::int,2,'schedule before attendance provisions only PRESENT and LATE');
select extensions.is((public.provision_pickup_cycles((clock_timestamp() at time zone 'Africa/Tunis')::date)->>'provisionedCount')::int,0,'duplicate provisioning delegates to idempotent reconciliation');
reset role;
select extensions.is((select count(*)::int from public.pickup_cycles where class_id='10000000-0000-4000-9500-000000000020' and school_date=(clock_timestamp() at time zone 'Africa/Tunis')::date and state='WAITING'),2,'ABSENT, EXCUSED, unmarked and COMPLETED departure remain outside the active queue');

-- Arrival survives corrections and policy replacement. A waiting present->absent row is cancelled, not deleted.
update public.pickup_cycles set state='PARENT_ARRIVED',version=version+1,arrival_at=clock_timestamp(),arrival_actor_user_id='10000000-0000-4000-9500-000000000006',collector_id='10000000-0000-4000-9500-000000000070'
 where student_id='10000000-0000-4000-9500-000000000030';
update public.attendance_entries set mark='ABSENT' where student_id='10000000-0000-4000-9500-000000000031';
update public.attendance_registers set version=version+1 where id='10000000-0000-4000-9500-000000000200';
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true);
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000031' order by created_at desc limit 1),'CANCELLED','cancelled cycle remains as history');
select extensions.is((select count(*)::int from public.pickup_events where student_id='10000000-0000-4000-9500-000000000031' and action='CYCLE_CANCELLED'),1,'cancellation appends an immutable audit event');
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000030'),'PARENT_ARRIVED','already-arrived custody is preserved despite later attendance change');

-- An ABSENT->PRESENT correction provisions a fresh active cycle while retaining cancelled history.
update public.attendance_entries set mark='PRESENT' where student_id='10000000-0000-4000-9500-000000000032';
update public.attendance_registers set version=version+1 where id='10000000-0000-4000-9500-000000000200';
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true);
select extensions.is((select count(*)::int from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000031'),'1','absence cancellation preserves exactly one historical cycle row');
select extensions.is((select count(*)::int from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000032' and state='WAITING'),'1','corrected PRESENT pupil receives one active cycle');

-- A newly-created day policy reconciles attendance that was already submitted.
insert into public.school_classes(id,academic_year_id,level_code,name,capacity,created_by)
select '10000000-0000-4000-9500-000000000023',id,'CP','R2 no-schedule class',20,'10000000-0000-4000-9500-000000000001' from public.academic_years where code='2026-2027';
insert into public.teacher_class_assignments(teacher_user_id,class_id,is_homeroom,active,assigned_by)
values('10000000-0000-4000-9500-000000000003','10000000-0000-4000-9500-000000000023',true,true,'10000000-0000-4000-9500-000000000001');
insert into public.students(id,student_code,full_name,birth_date,status,created_by) values
 ('10000000-0000-4000-9500-000000000036','R2-36','R2 schedule-after-attendance','2018-01-01','ACTIVE','10000000-0000-4000-9500-000000000001');
insert into public.student_class_memberships(id,student_id,class_id,academic_year_id,status,started_at,assigned_by)
select '10000000-0000-4000-9500-000000000046','10000000-0000-4000-9500-000000000036','10000000-0000-4000-9500-000000000023',id,'ACTIVE',(clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000001' from public.academic_years where code='2026-2027';
insert into public.attendance_registers(id,academic_year_id,class_id,teacher_user_id,school_date,status,version,submitted_at,submitted_by)
select '10000000-0000-4000-9500-000000000201',id,'10000000-0000-4000-9500-000000000023','10000000-0000-4000-9500-000000000003',(clock_timestamp() at time zone 'Africa/Tunis')::date,'SUBMITTED',1,now(),'10000000-0000-4000-9500-000000000003' from public.academic_years where code='2026-2027';
insert into public.attendance_entries(register_id,student_id,membership_id,mark,updated_by) values
 ('10000000-0000-4000-9500-000000000201','10000000-0000-4000-9500-000000000036','10000000-0000-4000-9500-000000000046','PRESENT','10000000-0000-4000-9500-000000000003');
insert into public.parent_child_links(parent_user_id,student_id,relationship_label,active,verified_by)
values('10000000-0000-4000-9500-000000000006','10000000-0000-4000-9500-000000000036','Parent',true,'10000000-0000-4000-9500-000000000001');
insert into public.authorized_pickup_persons(id,student_id,display_name,relationship_label,verification_method,verification_reference,verified_by,verified_at,valid_from,valid_until)
values('10000000-0000-4000-9500-000000000076','10000000-0000-4000-9500-000000000036','R2 collector','Parent','ID checked','R2-ref','10000000-0000-4000-9500-000000000001',now(),(clock_timestamp() at time zone 'Africa/Tunis')::date,(clock_timestamp() at time zone 'Africa/Tunis')::date+1);
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true);
select extensions.is((select count(*)::int from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036'),0,'submitted attendance without a schedule creates no pickup cycle');
insert into public.dismissal_policies(id,class_id,weekday,opens_at,closes_at,effective_from,revision,active,created_by)
values('10000000-0000-4000-9500-000000000054','10000000-0000-4000-9500-000000000023',extract(dow from (clock_timestamp() at time zone 'Africa/Tunis')::date)::smallint,'00:00','14:00',(clock_timestamp() at time zone 'Africa/Tunis')::date,1,true,'10000000-0000-4000-9500-000000000001');
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036'),'WAITING','policy creation reconciles a previously-submitted present pupil');

-- Same-day adjustment and reset both run the canonical reconciler without dropping an eligible pupil.
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000023',15,0,'10000000-0000-4000-9500-000000000310',null,'R2 extension')->>'version')::int,1,'same-day extension writes timing override');
reset role;
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036' and state in ('WAITING','PARENT_ARRIVED')),'WAITING','same-day extension reconciliation preserves eligible active pupil');
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.adjust_class_session_timing('10000000-0000-4000-9500-000000000023',0,1,'10000000-0000-4000-9500-000000000311',null,'R2 reset')->>'version')::int,2,'same-day reset writes timing override');
reset role;
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036' and state in ('WAITING','PARENT_ARRIVED')),'WAITING','same-day reset reconciliation preserves eligible active pupil');

-- The existing approval/rejection/completion path triggers reconciliation. Completed requests must not be re-queued.
select extensions.is((select count(*)::int from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000035' and state in ('WAITING','PARENT_ARRIVED')),0,'COMPLETED early departure remains excluded');
select extensions.ok(not exists(select 1 from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036' and state='CANCELLED'),'scheduled attendance remains active when no early departure exists');


-- A rejected early-departure request does not exclude a pupil from normal pickup.
update public.attendance_entries set mark='PRESENT' where student_id='10000000-0000-4000-9500-000000000031';
update public.attendance_registers set version=version+1 where id='10000000-0000-4000-9500-000000000200';
insert into public.early_departure_requests(id,student_id,membership_id,cycle_id,school_date,requested_by,collector_id,reason,status,version)
select '10000000-0000-4000-9500-000000000083','10000000-0000-4000-9500-000000000031','10000000-0000-4000-9500-000000000041',
 (select cycle_id from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000031' and state='CANCELLED'),
 (clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000006','10000000-0000-4000-9500-000000000071','R2 rejected departure','PENDING',1;
update public.early_departure_requests set status='REJECTED',reviewed_by='10000000-0000-4000-9500-000000000001',reviewed_at=now(),review_reason='No',version=2
 where id='10000000-0000-4000-9500-000000000083';
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000031' and state='WAITING'),'WAITING','rejection leaves eligible student in the active pickup queue');

-- Early-departure revocation is available to the Parent requester and authorized release staff only.
insert into public.early_departure_requests(id,student_id,membership_id,cycle_id,school_date,requested_by,collector_id,reason,status,version)
select '10000000-0000-4000-9500-000000000081','10000000-0000-4000-9500-000000000036','10000000-0000-4000-9500-000000000046',
 (select cycle_id from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000036' and state='WAITING'),
 (clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000006','10000000-0000-4000-9500-000000000076','R2 parent request pending','PENDING',1;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000006',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000006","role":"authenticated"}',true); set local role authenticated;
select extensions.is(public.cancel_early_departure_request('10000000-0000-4000-9500-000000000081','10000000-0000-4000-9500-000000000300',1,'Parent no longer needs departure')->>'status','CANCELLED','Parent requester can revoke their pending request');
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000009',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000009","role":"authenticated"}',true); set local role authenticated;
select extensions.throws_ok($$select public.cancel_early_departure_request('10000000-0000-4000-9500-000000000081','10000000-0000-4000-9500-000000000303',2,'Outsider attempt')$$,'P0001','early_departure_cancel_authority_required','cross-family parent cannot revoke another requester’s departure');
reset role;
insert into public.early_departure_requests(id,student_id,membership_id,cycle_id,school_date,requested_by,collector_id,reason,status,version)
select '10000000-0000-4000-9500-000000000082','10000000-0000-4000-9500-000000000032','10000000-0000-4000-9500-000000000042',
 (select cycle_id from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000032' and state='WAITING'),
 (clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000006','10000000-0000-4000-9500-000000000072','R2 staff revoke approved request','PENDING',1;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true);
update public.early_departure_requests set status='APPROVED',reviewed_by='10000000-0000-4000-9500-000000000001',reviewed_at=now(),review_reason='Approved for test',version=2
 where id='10000000-0000-4000-9500-000000000082';
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true);
select extensions.is(public.cancel_early_departure_request('10000000-0000-4000-9500-000000000082','10000000-0000-4000-9000-000000000301',2,'Staff revoked approved request')->>'status','CANCELLED','authorized release staff can revoke an approved request');

-- Replacing a policy cancels/re-provisions WAITING rows but preserves an arrived pupil; that pupil can still be handed over.
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select public.replace_pickup_dismissal_policy('10000000-0000-4000-9500-000000000050','00:00','23:59:59',(clock_timestamp() at time zone 'Africa/Tunis')::date,null,'R2 policy replacement');
reset role;
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000030' and state='PARENT_ARRIVED'),'PARENT_ARRIVED','policy replacement preserves PARENT_ARRIVED custody');
select extensions.is((select count(*)::int from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000032' and state='WAITING'),1,'policy replacement provisions against the new active revision');
select set_config('test.r2_arrived_cycle_id',(select cycle_id::text from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000030' and state='PARENT_ARRIVED'),true);
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.release_pupil(current_setting('test.r2_arrived_cycle_id')::uuid,'10000000-0000-4000-9500-000000000070','10000000-0000-4000-9500-000000000302',2,true,'Confirmed after schedule change')->>'code'),'pupil_released','arrived pupil remains releasable after policy revision replacement');
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.provision_pickup_cycles((clock_timestamp() at time zone 'Africa/Tunis')::date)->>'provisionedCount')::int,0,'duplicate retry does not change released or active custody');
reset role;
select extensions.is((select state from public.pickup_cycles where student_id='10000000-0000-4000-9500-000000000030' order by created_at desc limit 1),'RELEASED','RELEASED remains a physical handoff after reconciliation');

-- Build parent-arrived and newly-cancelled examples for R3 read-model coverage.
select set_config('test.r3_arrived_cycle_id',(select cycle_id::text from public.pickup_cycles
  where student_id='10000000-0000-4000-9500-000000000031' and state='WAITING' order by created_at desc limit 1),true);
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000006',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000006","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.parent_arrived(current_setting('test.r3_arrived_cycle_id')::uuid,'10000000-0000-4000-9500-000000000071','10000000-0000-4000-9500-000000000390',1)->>'state'),'PARENT_ARRIVED','parent arrival command establishes the read-model arrived state');
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000003',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000003","role":"authenticated"}',true); set local role authenticated;
select extensions.is((public.save_attendance_register(
  '10000000-0000-4000-9500-000000000023',(clock_timestamp() at time zone 'Africa/Tunis')::date,1,
  public.get_attendance_register('10000000-0000-4000-9500-000000000023',(clock_timestamp() at time zone 'Africa/Tunis')::date,'10000000-0000-4000-9500-000000000003')->>'rosterFingerprint',
  '10000000-0000-4000-9500-000000000391',
  '[{"studentId":"10000000-0000-4000-9500-000000000036","mark":"ABSENT"}]'::jsonb,
  true,'R3 attendance correction','10000000-0000-4000-9500-000000000003')->>'version'),'2','teacher correction uses the authoritative attendance RPC');
reset role;

-- R3 read models: verified links and authorized classes remain visible without cycles.
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000006',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000006","role":"authenticated"}',true); set local role authenticated;
select extensions.is((select count(*)::int from public.get_pickup_parent_board()),7,'parent board returns every active verified linked child, including zero-cycle children');
select extensions.is((select read_model->>'attendanceState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000034'),'NOT_MARKED','parent read model represents an unmarked attendance entry explicitly');
select extensions.is((select read_model->>'attendanceState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000032'),'ABSENT','parent read model represents submitted absence');
select extensions.is((select read_model->>'attendanceState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000033'),'EXCUSED','parent read model represents excused attendance');
select extensions.is((select read_model->>'cycleState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000031'),'PARENT_ARRIVED','parent read model represents announced arrival');
select extensions.is((select read_model->>'cycleState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000030'),'RELEASED','parent read model represents completed handoff');
select extensions.is((select read_model->>'cycleState' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000036'),'CANCELLED','parent read model exposes cancellation without treating it as release');
select extensions.is((select read_model->'earlyDeparture'->>'status' from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000035'),'COMPLETED','parent read model exposes completed early departure');
select extensions.is((select jsonb_array_length(read_model->'collectors') from public.get_pickup_parent_board() where student_id='10000000-0000-4000-9500-000000000030'),1,'parent board includes a verified active collector on a zero or active cycle child');
select extensions.is((select jsonb_array_length(c->'pickupAuthorizedNames') from jsonb_array_elements(public.get_my_school_context()->'children') c where c->>'id'='10000000-0000-4000-9500-000000000030'),1,'My Kids projection uses the verified collector read model');
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000004',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000004","role":"authenticated"}',true); set local role authenticated;
select extensions.is((select read_model->>'boardState' from public.get_pickup_staff_board('10000000-0000-4000-9500-000000000021') where read_model->>'rowKind'='CLASS_SUMMARY'),'ATTENDANCE_NOT_SUBMITTED','assigned teacher receives a class summary even when its queue has zero cycles');
select extensions.throws_ok($$select * from public.get_pickup_staff_board('10000000-0000-4000-9500-000000000020')$$,'P0001','insufficient_pickup_scope','teacher cannot read a different class');
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-4000-9500-000000000001',true);
select set_config('request.jwt.claims','{"sub":"10000000-0000-4000-9500-000000000001","role":"authenticated"}',true); set local role authenticated;
select extensions.ok(has_function_privilege('authenticated','public.get_pickup_parent_board()','EXECUTE'),'authenticated role can execute parent read RPC');
select extensions.ok(not has_function_privilege('anon','public.get_pickup_parent_board()','EXECUTE'),'anon cannot execute parent read RPC');
select extensions.ok(not has_function_privilege('authenticated','public.pickup_resolve_class_schedule(uuid,date)','EXECUTE'),'class schedule helper is private');
reset role;

select * from extensions.finish();
rollback;
