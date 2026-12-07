create function uni360_private.patrol_optimizer_input(target_week date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  current_template uuid;
  route_ready boolean;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  if target_week is null or not isfinite(target_week) or extract(isodow from target_week)<>1
    or target_week<=(now() at time zone 'Asia/Kuala_Lumpur')::date then
    raise exception 'Choose an upcoming Monday.' using errcode='23514';
  end if;
  if exists (select from uni360_private.fixed_patrol_week w where w.monday=target_week) then
    raise exception 'The patrol roster for that week has already been published.' using errcode='23514';
  end if;
  select p.task_definition_id, p.is_active and d.is_active and not exists (
    select from unnest(c.checkpoints) f where not uni360_private.preventive_facility_active(f)
  )
  into current_template,route_ready
  from uni360_private.fixed_patrol_config c
  join public.preventive_task_plan p on p.id=c.plan_id
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id;
  if current_template is null then
    raise exception 'Save a fixed patrol route before generating a patrol draft.' using errcode='23514';
  end if;

  return (
    with duties as (
      select r.worker_id, n*24+r.shift_hour as first_round,
        ((target_week+n)::timestamp+make_interval(hours=>r.shift_hour)) at time zone 'Asia/Kuala_Lumpur' as starts,
        least(420,w.daily_work_limit_minutes) as work_limit
      from uni360_private.fixed_patrol_roster r
      join public.worker_profile w on w.worker_id=r.worker_id
      cross join generate_series(0,6) n
      where (r.weekdays & (1<<n))<>0
        and uni360_private.fixed_patrol_guard(r.worker_id,current_template)
    ), capacity as (
      select d.worker_id,d.first_round,
        exists (select from maintenance_api.worker_availability v
          where v.worker_id=d.worker_id and lower(btrim(v.leave_status))='approved'
            and v.shift_start<d.starts+interval '8 hours' and v.shift_end>d.starts) as on_leave,
        coalesce((select sum(1<<hour) from generate_series(0,7) hour
          where uni360_private.fixed_patrol_hour_free(d.worker_id,d.starts+make_interval(hours=>hour))),0) as free_hours,
        greatest(0,floor((d.work_limit-coalesce((
          select sum(extract(epoch from (least(o.due_at,d.starts+interval '8 hours')-greatest(o.scheduled_for,d.starts)))/60)
          from public.preventive_work_order o where o.worker_id=d.worker_id and o.cancelled_at is null
            and o.scheduled_for<d.starts+interval '8 hours' and o.due_at>d.starts
        ),0))/60))::int as patrol_limit
      from duties d
    )
    select jsonb_build_object('week',target_week,'route_ready',route_ready,'duties',
      coalesce(jsonb_agg(to_jsonb(c) order by c.first_round,c.worker_id),'[]'::jsonb))
    from capacity c
  );
end;
$$;

create function public.patrol_optimizer_input(target_week date)
returns jsonb language sql stable security invoker set search_path='' as $$
  select uni360_private.patrol_optimizer_input(target_week);
$$;
revoke all on function uni360_private.patrol_optimizer_input(date),public.patrol_optimizer_input(date)
  from public,anon,authenticated;
grant execute on function uni360_private.patrol_optimizer_input(date),public.patrol_optimizer_input(date)
  to authenticated;
