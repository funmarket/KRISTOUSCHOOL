begin;
select extensions.plan(2);
select extensions.has_function('public','get_class_session_timing',array['uuid','date'],'P1 class timing read contract exists');
select extensions.has_function('public','adjust_class_session_timing',array['uuid','integer','integer','uuid','date','text'],'P1 atomic timing mutation contract exists');
select * from extensions.finish();
rollback;
