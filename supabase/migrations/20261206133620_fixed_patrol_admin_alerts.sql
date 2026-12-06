begin;

create function uni360_private.fixed_patrol_gap_count()
returns integer language sql stable security definer set search_path='' as $$
  select count(*)::integer from uni360_private.fixed_patrol_round r
  left join public.preventive_work_order o on o.id=r.work_order_id
  where (select public.can_manage_workforce()) and r.starts>=now()
    and (o.worker_id is null or o.cancelled_at is not null);
$$;
create function public.fixed_patrol_gap_count()
returns integer language sql stable security invoker set search_path='' as $$
  select uni360_private.fixed_patrol_gap_count();
$$;
revoke all on function uni360_private.fixed_patrol_gap_count(),public.fixed_patrol_gap_count()
  from public,anon,authenticated;
grant execute on function uni360_private.fixed_patrol_gap_count(),public.fixed_patrol_gap_count()
  to authenticated;

do $migration$
declare
  definition text := pg_get_functiondef('uni360_private.fixed_patrol_admin_summary(date)'::regprocedure);
  marker constant text := '''week'',w.monday,';
begin
  if position(marker in definition)=0 then raise exception 'Missing patrol week output'; end if;
  execute replace(definition,marker,$body$'weeks',coalesce((
      select jsonb_agg(monday order by monday desc)
      from (select p.monday from uni360_private.fixed_patrol_week p
        order by p.monday desc limit 8) dates
    ),'[]'::jsonb),
    'week',w.monday,$body$);
end;
$migration$;

notify pgrst,'reload schema';
commit;
