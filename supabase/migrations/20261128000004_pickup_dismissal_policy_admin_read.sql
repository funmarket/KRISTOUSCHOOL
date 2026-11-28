-- P1: narrow APP_ADMIN policy reader; existing table ACLs and RLS remain unchanged.
create or replace function public.list_pickup_dismissal_policies(p_include_expired boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.pickup_actor_is_app_admin() then
    raise exception 'dismissal_policy_authority_required' using errcode = 'P0001';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', d.id, 'classId', d.class_id, 'className', c.name,
      'weekday', d.weekday, 'opensAt', d.opens_at, 'closesAt', d.closes_at,
      'effectiveFrom', d.effective_from, 'effectiveUntil', d.effective_until,
      'revision', d.revision, 'reason', a.reason, 'createdAt', d.created_at
    ) order by (d.class_id is not null), c.name asc nulls first,
      d.weekday asc, d.effective_from desc, d.revision desc), '[]'::jsonb)
    from public.dismissal_policies d
    left join public.school_classes c on c.id = d.class_id
    left join lateral (
      select l.reason from public.pickup_dismissal_policy_audit_logs l
      where l.policy_id = d.id and l.action in ('CREATED','REPLACED')
      order by l.id desc limit 1
    ) a on true
    where d.active and (coalesce(p_include_expired,false)
      or d.effective_until is null
      or d.effective_until >= (clock_timestamp() at time zone 'Africa/Tunis')::date)
  );
end;
$$;
revoke all on function public.list_pickup_dismissal_policies(boolean) from public, anon;
grant execute on function public.list_pickup_dismissal_policies(boolean) to authenticated;
