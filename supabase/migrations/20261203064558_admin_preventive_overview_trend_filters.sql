create function public.admin_preventive_overview_trend(
  target_building uuid default null,
  task_type text default null
)
returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $$
declare
  local_date date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  today_start timestamptz := local_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  history_start timestamptz := (local_date - 30)::timestamp at time zone 'Asia/Kuala_Lumpur';
  trend jsonb;
begin
  if not (select public.can_manage_workforce()) then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  with recursive retired as materialized (
    select f.id
    from maintenance_api.preventive_facility f
    where f.metadata->'catalog_removed' = 'true'::jsonb
       or f.metadata->'arena_replaced' = 'true'::jsonb
  ),
  buildings as (
    select f.id, f.name
    from maintenance_api.preventive_facility f
    where f.parent_id is null and f.facility_type = 'building'
      and not exists (select 1 from retired r where r.id = f.id)
  ),
  building_locations(id) as (
    select b.id from buildings b where b.id = target_building
    union all
    select f.id
    from maintenance_api.preventive_facility f
    join building_locations parent on parent.id = f.parent_id
  ),
  daily as (
    select (o.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date as day,
      count(*) as scheduled,
      count(*) filter (where o.status = 'completed') as completed
    from maintenance_api.preventive_work_order o
    where o.cancelled_at is null
      and o.scheduled_for >= history_start and o.scheduled_for < today_start
      and (
        task_type is null
        or exists (
          select 1
          from maintenance_api.preventive_task_plan p
          join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
          where p.id = o.plan_id and d.category = task_type
        )
      )
      and (
        (
          target_building is null
          and not exists (
            select 1 from maintenance_api.preventive_work_order_target t
            where t.work_order_id = o.id
          )
        )
        or exists (
          select 1 from maintenance_api.preventive_work_order_target t
          where t.work_order_id = o.id
            and not exists (select 1 from retired r where r.id = t.facility_id)
            and (
              target_building is null
              or exists (select 1 from building_locations l where l.id = t.facility_id)
            )
        )
      )
    group by 1
  )
  select jsonb_build_object(
    'days', (
      select jsonb_agg(jsonb_build_object(
        'day', local_date - period.days_ago,
        'scheduled', coalesce(daily.scheduled, 0),
        'completed', coalesce(daily.completed, 0)
      ) order by period.days_ago desc)
      from generate_series(1, 30) as period(days_ago)
      left join daily on daily.day = local_date - period.days_ago
    ),
    'buildings', case when target_building is null and task_type is null then (
      select coalesce(jsonb_agg(to_jsonb(b) order by lower(b.name), b.id), '[]'::jsonb)
      from buildings b
    ) end,
    'task_types', case when target_building is null and task_type is null then (
      select coalesce(jsonb_agg(t.category order by t.category), '[]'::jsonb)
      from (
        select distinct d.category from maintenance_api.preventive_task_definition d
        where d.category is not null and btrim(d.category) <> ''
      ) t
    ) end
  ) into trend;

  return trend;
end;
$$;

revoke all on function public.admin_preventive_overview_trend(uuid, text) from public, anon, authenticated;
grant execute on function public.admin_preventive_overview_trend(uuid, text) to authenticated;
