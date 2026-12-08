begin;

-- 1. Record last_serviced_on date on each facility / asset.
alter table public.preventive_facility
  add column if not exists last_serviced_on date;

-- Backfill from existing completed work orders.
update public.preventive_facility f
set last_serviced_on = sub.last_date
from (
  select t.facility_id,
    max((o.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date) as last_date
  from public.preventive_work_order o
  join maintenance_api.preventive_work_order_target t on t.work_order_id = o.id
  where o.cancelled_at is null and o.status = 'completed'
  group by t.facility_id
) sub
where f.id = sub.facility_id
  and (f.last_serviced_on is null or sub.last_date > f.last_serviced_on);

-- Automatically update last_serviced_on whenever a work order is completed.
create or replace function uni360_private.record_facility_last_serviced()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  service_date date;
begin
  if new.cancelled_at is null and new.status = 'completed'
    and (tg_op = 'INSERT' or old.status is distinct from 'completed') then
    service_date := (new.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date;
    update public.preventive_facility f
    set last_serviced_on = greatest(coalesce(f.last_serviced_on, service_date), service_date)
    from maintenance_api.preventive_work_order_target t
    where t.work_order_id = new.id and f.id = t.facility_id;
  end if;
  return new;
end;
$$;

drop trigger if exists record_facility_last_serviced on public.preventive_work_order;
create trigger record_facility_last_serviced
after insert or update of status on public.preventive_work_order
for each row execute function uni360_private.record_facility_last_serviced();

-- Also update last_serviced_on when a monthly service is published? Keep last_serviced_on
-- accurate for actual completions AND include it in preventive_picker_locations.
drop function if exists public.preventive_picker_locations(text, text, text, text[], text[], text[], integer);

create or replace function public.preventive_picker_locations(
  search_text text default '',
  building_name text default '',
  space_category text default '',
  space_categories text[] default '{}'::text[],
  allowed_space_types text[] default '{}'::text[],
  allowed_categories text[] default '{}'::text[],
  page_number integer default 0
) returns jsonb language sql stable set search_path = '' as $$
  with locations as materialized (
    select l.id, l.path, l.building,
      uni360_private.facility_space_category(f.facility_type, f.metadata) as category,
      f.last_serviced_on
    from uni360_private.active_preventive_locations(false, false) l
    join public.preventive_facility f on f.id = l.id
    where public.can_manage_workforce()
      and (
        coalesce(cardinality(allowed_space_types), 0) = 0
        or uni360_private.cleaning_space_type(f.facility_type, f.metadata) = any(allowed_space_types)
      )
      and (
        coalesce(cardinality(allowed_categories), 0) = 0
        or lower(uni360_private.facility_space_category(f.facility_type, f.metadata)) = any(
          select lower(btrim(c)) from unnest(allowed_categories) c where btrim(c) <> ''
        )
      )
  ), matching as materialized (
    select * from locations l
    where (coalesce(building_name, '') = '' or l.building = building_name)
      and (
        case
          when coalesce(cardinality(space_categories), 0) > 0 then
            lower(l.category) = any(
              select lower(btrim(c)) from unnest(space_categories) c where btrim(c) <> ''
            )
          when coalesce(btrim(space_category), '') <> '' then
            lower(l.category) = lower(btrim(space_category))
          else true
        end
      )
      and (coalesce(btrim(search_text), '') = '' or strpos(lower(l.path), lower(btrim(search_text))) > 0)
  )
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(to_jsonb(p) order by p.path, p.id) from (
      select * from matching order by path, id
      limit case when page_number is null then null else 50 end
      offset case when page_number is null then 0 else greatest(0, page_number)::bigint * 50 end
    ) p), '[]'::jsonb),
    'total', (select count(*) from matching),
    'buildings', coalesce((select jsonb_agg(building order by building)
      from (select distinct building from locations where building is not null and building <> '') b), '[]'::jsonb),
    'categories', coalesce((select jsonb_agg(category order by category)
      from (select distinct category from locations where category is not null and category <> '') c), '[]'::jsonb)
  );
$$;
revoke all on function public.preventive_picker_locations(text, text, text, text[], text[], text[], integer) from public, anon, authenticated;
grant execute on function public.preventive_picker_locations(text, text, text, text[], text[], text[], integer) to authenticated;

-- 2. Allow multi-month routine schedules (up to 180 days = 6 x 30-day cycles) in routine_draft.
alter table uni360_private.routine_draft
  drop constraint if exists routine_draft_check;
alter table uni360_private.routine_draft
  add constraint routine_draft_check
    check (isfinite(first_date) and isfinite(last_date) and last_date - first_date between 0 and 180);

-- Update publish_adhoc_routine_schedule to allow up to 180 days for monthly cycles
-- and also update public.preventive_facility.last_serviced_on on publish if needed (tracked via work orders too).
do $patch$
declare
  src text := pg_get_functiondef('uni360_private.publish_adhoc_routine_schedule(text,date,date,uuid[],jsonb)'::regprocedure);
begin
  if strpos(src, 'last_date - first_date not between 0 and 30') > 0 then
    src := replace(src, 'last_date - first_date not between 0 and 30', 'last_date - first_date not between 0 and 180');
    execute src;
  end if;
end;
$patch$;

-- 3. Update adhoc_routine_optimizer_inputs so Monthly schedules:
--    - Split [first_date, last_date] into 30-day cycles (e.g. 30 days = 1 service, 60 days = 2 services).
--    - Spread assets evenly across working days (Mon-Sat) within each 30-day cycle, grouped by
--      building/path so technicians finish all assets with 0 unassigned.
--    - Respect each asset's last service/scheduled date (next due = last_service + 30 days).
create or replace function public.adhoc_routine_optimizer_inputs(
  schedule_kind text,
  template_ids uuid[],
  location_ids uuid[],
  first_date date,
  last_date date,
  round_times time[] default '{}'::time[]
) returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  max_span integer := case when schedule_kind = 'monthly' then 180 else 30 end;
  target_dates date[];
  work_date date;
  items jsonb;
  anchor_facility uuid;
  has_patrol boolean := false;
  day_rec record;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if schedule_kind is null or schedule_kind not in ('daily', 'weekly', 'monthly')
    or first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or first_date < today or last_date - first_date not between 0 and max_span then
    raise exception 'Choose Daily, Weekly, or Monthly and a valid date range.' using errcode = '23514';
  end if;
  if coalesce(cardinality(template_ids), 0) = 0 then
    raise exception 'Select a task template.' using errcode = '23514';
  end if;
  if exists (
    select 1 from unnest(template_ids) t(id)
    left join maintenance_api.preventive_task_definition d on d.id = t.id and d.is_active
    where d.id is null or d.schedule_frequency <> schedule_kind
  ) then
    raise exception 'Select only active task templates matching the chosen schedule type.' using errcode = '23514';
  end if;

  select exists (
    select 1 from maintenance_api.preventive_task_definition d
    where d.id = any(template_ids) and jsonb_array_length(d.patrol_checkpoints) > 0
  ) into has_patrol;

  if not has_patrol and coalesce(cardinality(location_ids), 0) = 0 then
    raise exception 'Select at least one location.' using errcode = '23514';
  end if;

  -- Monthly 30-day cycle spreading + 30-day last-serviced interval tracking.
  if schedule_kind = 'monthly' and not has_patrol then
    for day_rec in
      with cycles as (
        select
          c as cycle_idx,
          first_date + c * 30 as cycle_start,
          least(last_date, first_date + c * 30 + 29) as cycle_end
        from generate_series(0, (last_date - first_date) / 30) c
      ), cycle_days as (
        select
          c.cycle_idx,
          c.cycle_start,
          c.cycle_end,
          d as work_date,
          row_number() over (partition by c.cycle_idx order by d) as day_slot,
          count(*) over (partition by c.cycle_idx) as total_days
        from cycles c
        cross join lateral generate_series(c.cycle_start, c.cycle_end, interval '1 day') g(d_ts)
        cross join lateral (select g.d_ts::date as d) dd
        where extract(isodow from d) < 7 -- Mon-Sat working days
      ), selected_assets as (
        select
          t.id as template_id,
          l.id as facility_id,
          coalesce(ap.path, f.name) as path,
          greatest(
            f.last_serviced_on,
            (
              select max((o.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date)
              from public.preventive_work_order o
              join public.preventive_task_plan p on p.id = o.plan_id
              where p.task_definition_id = t.id
                and p.facility_id = l.id
                and o.cancelled_at is null
            )
          ) as last_service_date,
          row_number() over (order by coalesce(ap.path, f.name), l.id, t.id) as asset_idx,
          count(*) over () as total_assets
        from (select distinct unnest(template_ids) as id) t
        cross join (select distinct unnest(location_ids) as id) l
        join public.preventive_facility f on f.id = l.id and f.is_active
        left join uni360_private.active_preventive_locations(false, false) ap on ap.id = l.id
      ), planned as (
        select
          a.template_id,
          a.facility_id,
          c.cycle_idx,
          case
            -- If asset was previously serviced and its +30-day due date falls in this cycle, schedule on/after due date.
            when a.last_service_date is not null
              and (a.last_service_date + ((c.cycle_idx + 1) * 30)) between c.cycle_start and c.cycle_end then
              coalesce(
                (select min(cd.work_date) from cycle_days cd
                 where cd.cycle_idx = c.cycle_idx
                   and cd.work_date >= (a.last_service_date + ((c.cycle_idx + 1) * 30))),
                (select max(cd.work_date) from cycle_days cd where cd.cycle_idx = c.cycle_idx)
              )
            -- If already serviced within the last 30 days of this cycle's end, skip this cycle.
            when a.last_service_date is not null
              and (a.last_service_date + 30) > c.cycle_end then
              null::date
            -- Otherwise distribute contiguously by building/path across working days in this cycle.
            else
              (select cd.work_date from cycle_days cd
               where cd.cycle_idx = c.cycle_idx
                 and cd.day_slot = least(
                   cd.total_days,
                   1 + floor(((a.asset_idx - 1)::numeric * cd.total_days) / greatest(1, a.total_assets))::integer
                 )
               limit 1)
          end as assigned_date
        from selected_assets a
        cross join cycles c
      )
      select
        p.assigned_date as work_date,
        jsonb_agg(jsonb_build_object(
          'task_id', p.template_id::text || '|' || p.facility_id::text || '|' || p.assigned_date::text,
          'template_id', p.template_id,
          'facility_id', p.facility_id,
          'earliest', 0,
          'cutoff', 1440,
          'allow_space_overlap', false
        ) order by p.template_id, p.facility_id) as day_items
      from planned p
      where p.assigned_date is not null
      group by p.assigned_date
      order by p.assigned_date
    loop
      return next uni360_private.build_day_optimizer_snapshot(day_rec.work_date, day_rec.day_items);
    end loop;
    return;
  end if;

  if schedule_kind = 'daily' then
    select array_agg(first_date + n order by n) into target_dates
    from generate_series(0, last_date - first_date) n;
  elsif schedule_kind = 'weekly' then
    select array_agg(bucket_day order by bucket_day) into target_dates
    from (
      select distinct on ((d - first_date) / 7) d as bucket_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by (d - first_date) / 7, case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) w;
  else
    select array_agg(month_day order by month_day) into target_dates
    from (
      select distinct on (date_trunc('month', d)) d as month_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by date_trunc('month', d), case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) m;
  end if;

  if has_patrol and coalesce(cardinality(location_ids), 0) = 0 then
    select f.id into anchor_facility
    from public.preventive_facility f
    where f.is_active and f.parent_id is null
    order by case when lower(f.name) like '%arena%' then 0 else 1 end, f.name, f.id
    limit 1;

    if anchor_facility is null then
      raise exception 'Add at least one active campus building in Facilities first.' using errcode = '23514';
    end if;

    if coalesce(cardinality(round_times), 0) > 0 then
      select coalesce(jsonb_agg(jsonb_build_object(
        'task_id', d.id::text || '|' || anchor_facility::text || '|' || to_char(rt, 'HH24:MI'),
        'template_id', d.id,
        'facility_id', anchor_facility,
        'earliest', (extract(hour from rt)::integer * 60 + extract(minute from rt)::integer),
        'cutoff', least(1440, (extract(hour from rt)::integer * 60 + extract(minute from rt)::integer) + coalesce(d.duration_minutes, 60)),
        'allow_space_overlap', true
      ) order by rt, d.id), '[]'::jsonb) into items
      from maintenance_api.preventive_task_definition d
      cross join unnest(round_times) rt
      where d.id = any(template_ids);
    else
      select coalesce(jsonb_agg(jsonb_build_object(
        'task_id', d.id::text || '|' || anchor_facility::text,
        'template_id', d.id,
        'facility_id', anchor_facility,
        'earliest', 0,
        'cutoff', 1440,
        'allow_space_overlap', true
      ) order by d.id), '[]'::jsonb) into items
      from maintenance_api.preventive_task_definition d
      where d.id = any(template_ids);
    end if;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
      'task_id', d.id::text || '|' || l.id::text,
      'template_id', d.id,
      'facility_id', l.id,
      'earliest', 0,
      'cutoff', 1440,
      'allow_space_overlap', false
    ) order by d.id, l.id), '[]'::jsonb) into items
    from (select distinct unnest(template_ids) as id) d
    cross join (select distinct unnest(location_ids) as id) l;
  end if;

  foreach work_date in array coalesce(target_dates, '{}'::date[])
  loop
    return next uni360_private.build_day_optimizer_snapshot(work_date, items);
  end loop;
end;
$$;

notify pgrst, 'reload schema';
commit;
