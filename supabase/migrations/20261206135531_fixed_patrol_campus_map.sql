begin;

create function uni360_private.campus_patrol_map_checkpoint_names()
returns text[] language sql immutable security invoker set search_path='' as $$
  select array[
    'TARUMT Arena','Block A','Block H','Red Bricks Cafeteria','Block K','Block D','Block P',
    'Block Q','Library','Block UA (Sports Complex)','Hostel Courtyard','Block SD','Block SA','VTAR Institute'
  ];
$$;

create function uni360_private.work_order_has_campus_patrol_map(target_order uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select exists (
    select from uni360_private.fixed_patrol_round r
    join public.preventive_work_order o on o.id=r.work_order_id
    join uni360_private.work_order_checkpoint_order checkpoints on checkpoints.work_order_id=o.id
    where o.id=target_order and o.worker_id=auth.uid() and o.cancelled_at is null
      and (
        select array_agg(t.facility_name::text order by c.position)
        from unnest(checkpoints.facilities) with ordinality c(facility_id,position)
        join maintenance_api.preventive_work_order_target t
          on t.work_order_id=o.id and t.facility_id=c.facility_id
      )=uni360_private.campus_patrol_map_checkpoint_names()
  );
$$;

create function public.work_order_has_campus_patrol_map(target_order uuid)
returns boolean language sql stable security invoker set search_path='' as $$
  select uni360_private.work_order_has_campus_patrol_map(target_order);
$$;

revoke all on function uni360_private.campus_patrol_map_checkpoint_names(),
  uni360_private.work_order_has_campus_patrol_map(uuid),public.work_order_has_campus_patrol_map(uuid)
  from public,anon,authenticated;
grant execute on function uni360_private.work_order_has_campus_patrol_map(uuid),
  public.work_order_has_campus_patrol_map(uuid) to authenticated;

do $seed$
declare
  ordered_ids uuid[];
  target_template uuid;
  new_plan uuid;
begin
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select array_agg(f.id order by mapped.position) into ordered_ids
  from unnest(uni360_private.campus_patrol_map_checkpoint_names()) with ordinality mapped(name,position)
  join public.preventive_facility f on f.name=mapped.name and f.parent_id is null and f.is_active
  join uni360_private.facility_work_qr qr on qr.facility_id=f.id;
  target_template := uni360_private.fixed_patrol_template();
  -- An empty installation can apply the feature before loading the campus catalog.
  if target_template is null or cardinality(ordered_ids) is distinct from 14 or
     (select count(distinct id) from unnest(ordered_ids) id)<>14 then
    return;
  end if;
  if exists (
    select from uni360_private.fixed_patrol_config c
    join public.preventive_task_plan p on p.id=c.plan_id
    where c.checkpoints=ordered_ids and p.task_definition_id=target_template and p.is_active
  ) then return; end if;

  insert into public.preventive_task_plan(task_definition_id,campaign_name)
  values (target_template,'Fixed Security Patrol') returning id into new_plan;
  insert into maintenance_api.preventive_campaign_target(plan_id,facility_id)
  select new_plan,id from unnest(ordered_ids) id;
  insert into uni360_private.fixed_patrol_config(singleton,plan_id,checkpoints,enabled)
  values (true,new_plan,ordered_ids,false)
  on conflict(singleton) do update
    set plan_id=excluded.plan_id,checkpoints=excluded.checkpoints;
end;
$seed$;

notify pgrst,'reload schema';
commit;
