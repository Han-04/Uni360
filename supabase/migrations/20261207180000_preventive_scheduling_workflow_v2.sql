begin;

-- 1. Task template frequency: temporary, daily, weekly, monthly.
alter table uni360_data.maintenance_template
  add column if not exists schedule_frequency text not null default 'temporary'
    check (schedule_frequency in ('temporary', 'daily', 'weekly', 'monthly'));

-- Backfill existing preventive task templates from their existing active routine rules.
update uni360_data.maintenance_template t
set schedule_frequency = case
  when exists (
    select 1
    from uni360_private.fixed_patrol_config cfg
    join public.preventive_task_plan p on p.id = cfg.plan_id
    where p.task_definition_id = t.id
  ) then 'daily'
  when exists (
    select 1
    from public.preventive_task_plan p
    join public.preventive_schedule s on s.plan_id = p.id
    where p.task_definition_id = t.id
      and p.cleaning_event_id is null
      and p.is_active and s.is_active
      and s.frequency in ('daily', 'every_two_days')
  ) then 'daily'
  when exists (
    select 1
    from public.preventive_task_plan p
    join public.preventive_schedule s on s.plan_id = p.id
    where p.task_definition_id = t.id
      and p.cleaning_event_id is null
      and p.is_active and s.is_active
      and s.frequency = 'weekly'
  ) then 'weekly'
  when exists (
    select 1
    from public.preventive_task_plan p
    join public.preventive_schedule s on s.plan_id = p.id
    where p.task_definition_id = t.id
      and p.cleaning_event_id is null
      and p.is_active and s.is_active
      and s.frequency = 'monthly'
  ) then 'monthly'
  when cardinality(t.cleaning_space_types) > 0 then 'daily'
  else 'temporary'
end
where t.record_kind = 'preventive_task_definition';

create or replace view maintenance_api.preventive_task_definition
with (security_invoker = true) as
select id, title, instructions, category, required_job_role, required_skill_id, checklist, is_active,
  duration_minutes, record_kind, cleaning_space_types, cleaning_certification, cleaning_equipment,
  schedule_frequency
from uni360_data.maintenance_template
where record_kind = 'preventive_task_definition';

grant select (schedule_frequency), insert (schedule_frequency), update (schedule_frequency)
on maintenance_api.preventive_task_definition, uni360_data.maintenance_template to authenticated;

-- 2. Dynamic space category helper and searchable/category-filtered location picker RPC.
create or replace function uni360_private.facility_space_category(kind text, metadata jsonb)
returns text language sql immutable set search_path = '' as $$
  select coalesce(
    nullif(initcap(btrim(metadata->>'facility_type_label')), ''),
    case
      when metadata->>'room_type' = 'toilet' then 'Toilet'
      when kind = 'room' then 'Room'
      when kind = 'outdoor_area' then 'Outdoor Area'
      when kind = 'asset' then 'Asset'
      when kind = 'floor' then 'Floor'
      when kind = 'building' then 'Building'
      else 'Other'
    end
  );
$$;
revoke all on function uni360_private.facility_space_category(text, jsonb) from public, anon, authenticated;
grant execute on function uni360_private.facility_space_category(text, jsonb) to authenticated;

create or replace function public.preventive_picker_locations(
  search_text text default '',
  building_name text default '',
  space_category text default '',
  page_number integer default 0
) returns jsonb language sql stable set search_path = '' as $$
  with locations as materialized (
    select l.id, l.path, l.building,
      uni360_private.facility_space_category(f.facility_type, f.metadata) as category
    from uni360_private.active_preventive_locations(false, false) l
    join public.preventive_facility f on f.id = l.id
    where public.can_manage_workforce()
  ), matching as materialized (
    select * from locations l
    where (coalesce(building_name, '') = '' or l.building = building_name)
      and (coalesce(space_category, '') = '' or lower(l.category) = lower(btrim(space_category)))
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
revoke all on function public.preventive_picker_locations(text, text, text, integer) from public, anon, authenticated;
grant execute on function public.preventive_picker_locations(text, text, text, integer) to authenticated;

-- 3. Active task templates filtered by schedule frequency.
create or replace function public.templates_by_frequency(target_frequency text)
returns table(
  id uuid,
  title text,
  category text,
  duration_minutes integer,
  required_job_role text,
  schedule_frequency text
) language plpgsql stable security invoker set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if target_frequency is null or target_frequency not in ('temporary', 'daily', 'weekly', 'monthly') then
    raise exception 'Choose a valid schedule frequency.' using errcode = '23514';
  end if;
  return query
    select d.id, d.title, d.category, d.duration_minutes, d.required_job_role, d.schedule_frequency
    from maintenance_api.preventive_task_definition d
    where d.is_active and d.schedule_frequency = target_frequency
    order by d.title, d.id;
end;
$$;
revoke all on function public.templates_by_frequency(text) from public, anon, authenticated;
grant execute on function public.templates_by_frequency(text) to authenticated;

-- 4. Shared optimizer snapshot builder for a single day given explicit task items.
-- Each task item jsonb has: {task_id, template_id, facility_id, earliest, cutoff, allow_space_overlap}
create or replace function uni360_private.build_day_optimizer_snapshot(
  work_date date,
  task_items jsonb
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  origin timestamptz := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  tomorrow timestamptz := origin + interval '1 day';
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  result jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if work_date is null or not isfinite(work_date) or work_date < today then
    raise exception 'Choose a current or future date.' using errcode = '23514';
  end if;

  with recursive tree as (
    select f.id, f.facility_type, f.metadata, f.name as path, f.id as building_id, null::uuid as level_id
    from public.preventive_facility f
    where f.parent_id is null and f.is_active
    union all
    select f.id, f.facility_type, f.metadata, parent.path || ' / ' || f.name, parent.building_id,
      case when f.facility_type = 'floor' then f.id else parent.level_id end
    from tree parent join public.preventive_facility f on f.parent_id = parent.id where f.is_active
  ), staff as (
    select w.worker_id as id, a.full_name as name, lower(btrim(w.job_role)) as role,
      least(480, w.daily_work_limit_minutes) as capacity
    from public.worker_profile w join public.account a on a.user_id = w.worker_id
    where a.is_active and a.role = 'worker' and lower(btrim(w.employment_status)) = 'active'
      and (work_date <> today or uni360_private.staff_on_duty(w.worker_id))
      and exists (select 1 from maintenance_api.worker_availability v where v.worker_id = w.worker_id
        and lower(btrim(v.availability_status)) = 'available' and v.shift_start < tomorrow and v.shift_end > origin)
      and not exists (select 1 from maintenance_api.worker_leave_request r where r.worker_id = w.worker_id
        and r.status = 'approved' and work_date between r.starts_on and r.ends_on)
  ), busy as (
    select o.worker_id, o.scheduled_for as starts, o.due_at as ends, true as booked
    from public.preventive_work_order o join staff w on w.id = o.worker_id
    where o.cancelled_at is null and o.scheduled_for < tomorrow and o.due_at > origin
    union all
    select i.worker_id, i.due_at - interval '1 hour', i.due_at, true
    from public.corrective_incident i join staff w on w.id = i.worker_id
    where i.status in ('assigned', 'acknowledged', 'checked_in', 'in_progress')
      and i.due_at > greatest(now(), origin) and i.due_at - interval '1 hour' < tomorrow
    union all
    select v.worker_id, v.shift_start, v.shift_end, false
    from maintenance_api.worker_availability v join staff w on w.id = v.worker_id
    where v.shift_start < tomorrow and v.shift_end > origin
      and (lower(btrim(v.availability_status)) = 'unavailable' or lower(btrim(v.leave_status)) = 'approved')
  ), requested as (
    select
      item.task_id,
      d.id as template_id,
      f.id as facility_id,
      f.building_id,
      f.level_id,
      f.path,
      d.title,
      d.required_job_role,
      d.required_skill_id,
      d.cleaning_certification,
      nullif(lower(btrim(d.cleaning_equipment)), '') as equipment,
      coalesce(d.duration_minutes, 30) as duration,
      greatest(0, least(1439, coalesce(item.earliest, 0))) as earliest,
      greatest(1, least(1440, coalesce(item.cutoff, 1440))) as cutoff,
      coalesce(item.allow_space_overlap, false) as allow_space_overlap
    from jsonb_to_recordset(task_items) item(
      task_id text, template_id uuid, facility_id uuid,
      earliest integer, cutoff integer, allow_space_overlap boolean
    )
    join maintenance_api.preventive_task_definition d on d.id = item.template_id and d.is_active
    join tree f on f.id = item.facility_id
  ), tasks as (
    select r.*,
      array(
        select s.id from staff s
        where (nullif(btrim(r.required_job_role), '') is null or s.role = lower(btrim(r.required_job_role)))
          and (r.required_skill_id is null or exists (
            select 1 from maintenance_api.worker_skill k where k.worker_id = s.id and k.skill_id = r.required_skill_id
          ))
          and (nullif(btrim(r.cleaning_certification), '') is null or exists (
            select 1 from maintenance_api.worker_certification c
            where c.worker_id = s.id and c.verified
              and lower(btrim(c.certification_name)) = lower(btrim(r.cleaning_certification))
          ))
        order by s.id
      ) as eligible
    from requested r
  ), target_facilities as (
    select distinct facility_id from requested
  )
  select jsonb_build_object(
    'date', work_date,
    'origin', origin,
    'tasks', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', t.task_id,
      'template_id', t.template_id,
      'facility_id', t.facility_id,
      'building_id', t.building_id,
      'level_id', t.level_id,
      'path', t.path,
      'title', t.title,
      'earliest', t.earliest,
      'cutoff', t.cutoff,
      'occurrence', origin + make_interval(mins => t.earliest),
      'duration', t.duration,
      'eligible', t.eligible,
      'equipment', t.equipment,
      'allow_space_overlap', t.allow_space_overlap
    ) order by t.earliest, t.task_id), '[]'::jsonb) from tasks t),
    'workers', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', s.id,
      'name', s.name,
      'capacity', s.capacity,
      'availability', (select coalesce(jsonb_agg(jsonb_build_array(
        ceil(extract(epoch from greatest(v.shift_start, origin) - origin) / 60)::integer,
        floor(extract(epoch from least(v.shift_end, tomorrow) - origin) / 60)::integer
      ) order by v.shift_start, v.shift_end), '[]'::jsonb)
        from maintenance_api.worker_availability v
        where v.worker_id = s.id and lower(btrim(v.availability_status)) = 'available'
          and lower(btrim(v.leave_status)) in ('none', 'rejected')
          and v.shift_start < tomorrow and v.shift_end > origin),
      'busy', (select coalesce(jsonb_agg(jsonb_build_array(
        floor(extract(epoch from greatest(b.starts, origin) - origin) / 60)::integer,
        ceil(extract(epoch from least(b.ends, tomorrow) - origin) / 60)::integer,
        b.booked
      ) order by b.starts, b.ends, b.booked), '[]'::jsonb) from busy b where b.worker_id = s.id)
    ) order by s.id), '[]'::jsonb) from staff s),
    'equipment', (select coalesce(jsonb_object_agg(e.name, e.quantity), '{}'::jsonb)
      from uni360_private.cleaning_equipment_capacity e),
    'space_busy', (select coalesce(jsonb_agg(jsonb_build_object(
      'facility_id', t.facility_id,
      'start', floor(extract(epoch from greatest(o.scheduled_for, origin) - origin) / 60)::integer,
      'end', ceil(extract(epoch from least(o.due_at, tomorrow) - origin) / 60)::integer
    ) order by o.id, t.facility_id), '[]'::jsonb)
      from public.preventive_work_order o
      join maintenance_api.preventive_work_order_target t on t.work_order_id = o.id
      join target_facilities tf on tf.facility_id = t.facility_id
      where o.worker_id is not null and o.cancelled_at is null
        and o.scheduled_for < tomorrow and o.due_at > origin),
    'equipment_busy', (select coalesce(jsonb_agg(jsonb_build_object(
      'name', lower(btrim(d.cleaning_equipment)),
      'start', floor(extract(epoch from greatest(o.scheduled_for, origin) - origin) / 60)::integer,
      'end', ceil(extract(epoch from least(o.due_at, tomorrow) - origin) / 60)::integer
    ) order by o.id), '[]'::jsonb)
      from public.preventive_work_order o
      join public.preventive_task_plan p on p.id = o.plan_id
      join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
      where o.worker_id is not null and o.cancelled_at is null
        and nullif(btrim(d.cleaning_equipment), '') is not null
        and o.scheduled_for < tomorrow and o.due_at > origin)
  ) into result;

  return result || jsonb_build_object(
    'revision', md5(result::text),
    'now_minute', case when work_date = today then ceil(extract(epoch from now() - origin) / 60)::integer else 0 end
  );
end;
$$;
revoke all on function uni360_private.build_day_optimizer_snapshot(date, jsonb) from public, anon, authenticated;

-- 5. Ad-hoc Routine Task optimizer inputs (Daily / Weekly / Monthly with admin-selected locations).
create or replace function public.adhoc_routine_optimizer_inputs(
  schedule_kind text,
  template_ids uuid[],
  location_ids uuid[],
  first_date date,
  last_date date
) returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  target_dates date[];
  work_date date;
  items jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if schedule_kind is null or schedule_kind not in ('daily', 'weekly', 'monthly')
    or first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or first_date < today or last_date - first_date not between 0 and 30 then
    raise exception 'Choose Daily, Weekly, or Monthly and a valid date range of up to 31 days.' using errcode = '23514';
  end if;
  if coalesce(cardinality(template_ids), 0) = 0 or coalesce(cardinality(location_ids), 0) = 0 then
    raise exception 'Select at least one task template and one location.' using errcode = '23514';
  end if;
  if exists (
    select 1 from unnest(template_ids) t(id)
    left join maintenance_api.preventive_task_definition d on d.id = t.id and d.is_active
    where d.id is null or d.schedule_frequency <> schedule_kind
  ) then
    raise exception 'Select only active task templates matching the chosen schedule type.' using errcode = '23514';
  end if;

  if schedule_kind = 'daily' then
    select array_agg(first_date + n order by n) into target_dates
    from generate_series(0, last_date - first_date) n;
  elsif schedule_kind = 'weekly' then
    -- One scheduled day per 7-day week bucket in the chosen date range (preferring Mon-Sat).
    select array_agg(bucket_day order by bucket_day) into target_dates
    from (
      select distinct on ((d - first_date) / 7) d as bucket_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by (d - first_date) / 7, case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) w;
  else
    -- One scheduled day per calendar month in the chosen date range (preferring Mon-Sat).
    select array_agg(month_day order by month_day) into target_dates
    from (
      select distinct on (date_trunc('month', d)) d as month_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by date_trunc('month', d), case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) m;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'task_id', d.id::text || '|' || l.id::text,
    'template_id', d.id,
    'facility_id', l.id,
    'earliest', 0,
    'cutoff', 1440,
    'allow_space_overlap', false
  ) order by d.id, l.id), '[]'::jsonb) into items
  from (select distinct unnest(template_ids) as id) d
  cross join (select distinct unnest(location_ids) as id) l
  where uni360_private.preventive_facility_active(l.id);

  foreach work_date in array coalesce(target_dates, '{}'::date[])
  loop
    return next uni360_private.build_day_optimizer_snapshot(work_date, items);
  end loop;
end;
$$;
revoke all on function public.adhoc_routine_optimizer_inputs(text, uuid[], uuid[], date, date) from public, anon, authenticated;
grant execute on function public.adhoc_routine_optimizer_inputs(text, uuid[], uuid[], date, date) to authenticated;

-- 6. Event Schedule conflict detection + optimizer inputs.
-- task_specs: [{"template_id": uuid, "start_times": ["09:00", "14:00"]}]
create or replace function public.event_schedule_optimizer_inputs(
  event_dates date[],
  location_ids uuid[],
  task_specs jsonb,
  allow_overlap boolean default false
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  clean_dates date[];
  conflicts jsonb;
  snapshots jsonb := '[]'::jsonb;
  work_date date;
  items jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if coalesce(cardinality(event_dates), 0) = 0 or cardinality(event_dates) > 31 then
    raise exception 'Select between 1 and 31 event dates.' using errcode = '23514';
  end if;
  select array_agg(distinct d order by d) into clean_dates from unnest(event_dates) d;
  if exists (select 1 from unnest(clean_dates) d where d is null or not isfinite(d) or d < today) then
    raise exception 'Choose current or future event dates.' using errcode = '23514';
  end if;
  if coalesce(cardinality(location_ids), 0) = 0
    or jsonb_typeof(task_specs) is distinct from 'array'
    or jsonb_array_length(task_specs) = 0 then
    raise exception 'Select at least one location and one temporary task template.' using errcode = '23514';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(task_specs) s(template_id uuid, start_times time[])
    left join maintenance_api.preventive_task_definition d on d.id = s.template_id and d.is_active
    where d.id is null or d.schedule_frequency <> 'temporary'
      or coalesce(cardinality(s.start_times), 0) = 0
      or exists (select 1 from unnest(s.start_times) st where st is null or st >= time '24:00')
  ) then
    raise exception 'Select active temporary task templates with valid start times.' using errcode = '23514';
  end if;

  if not coalesce(allow_overlap, false) then
    with proposed as (
      select
        d_day as work_date,
        d.title as event_task,
        st as event_start,
        (st + make_interval(mins => coalesce(d.duration_minutes, 30)))::time as event_end,
        (d_day + st) at time zone 'Asia/Kuala_Lumpur' as starts_ts,
        ((d_day + st) at time zone 'Asia/Kuala_Lumpur') + make_interval(mins => coalesce(d.duration_minutes, 30)) as ends_ts,
        loc.id as facility_id
      from unnest(clean_dates) d_day
      cross join jsonb_to_recordset(task_specs) s(template_id uuid, start_times time[])
      join maintenance_api.preventive_task_definition d on d.id = s.template_id
      cross join unnest(s.start_times) st
      cross join (select distinct unnest(location_ids) as id) loc
    ), locations as (
      select id, path from uni360_private.active_preventive_locations(false, false)
    ), found as (
      select
        p.work_date as date,
        p.event_task,
        to_char(p.event_start, 'HH24:MI') as event_start,
        to_char(p.event_end, 'HH24:MI') as event_end,
        o.title as existing_task,
        to_char(o.scheduled_for at time zone 'Asia/Kuala_Lumpur', 'HH24:MI') as existing_start,
        to_char(o.due_at at time zone 'Asia/Kuala_Lumpur', 'HH24:MI') as existing_end,
        coalesce(l.path, t.facility_name) as location_path,
        coalesce(a.full_name, 'Assigned worker') as worker_name
      from proposed p
      join maintenance_api.preventive_work_order_target t on t.facility_id = p.facility_id
      join public.preventive_work_order o on o.id = t.work_order_id
      left join locations l on l.id = t.facility_id
      left join public.account a on a.user_id = o.worker_id
      where o.cancelled_at is null
        and o.worker_id is not null
        and o.scheduled_for < p.ends_ts
        and o.due_at > p.starts_ts
    )
    select coalesce(jsonb_agg(to_jsonb(f) order by f.date, f.event_start, f.location_path, f.existing_task), '[]'::jsonb)
    into conflicts from found f;

    if jsonb_array_length(conflicts) > 0 then
      return jsonb_build_object('conflicts', conflicts, 'snapshots', '[]'::jsonb);
    end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'task_id', d.id::text || '|' || l.id::text || '|' || to_char(st, 'HH24:MI'),
    'template_id', d.id,
    'facility_id', l.id,
    'earliest', (extract(hour from st)::integer * 60 + extract(minute from st)::integer),
    'cutoff', least(1440, (extract(hour from st)::integer * 60 + extract(minute from st)::integer) + coalesce(d.duration_minutes, 30)),
    'allow_space_overlap', coalesce(allow_overlap, false)
  ) order by st, d.id, l.id), '[]'::jsonb) into items
  from jsonb_to_recordset(task_specs) s(template_id uuid, start_times time[])
  join maintenance_api.preventive_task_definition d on d.id = s.template_id
  cross join unnest(s.start_times) st
  cross join (select distinct unnest(location_ids) as id) l
  where uni360_private.preventive_facility_active(l.id);

  foreach work_date in array clean_dates
  loop
    snapshots := snapshots || jsonb_build_array(
      uni360_private.build_day_optimizer_snapshot(work_date, items)
    );
  end loop;

  return jsonb_build_object('conflicts', '[]'::jsonb, 'snapshots', snapshots);
end;
$$;
revoke all on function public.event_schedule_optimizer_inputs(date[], uuid[], jsonb, boolean) from public, anon, authenticated;
grant execute on function public.event_schedule_optimizer_inputs(date[], uuid[], jsonb, boolean) to authenticated;

-- 7. Routine Task atomic publish + published-only listing.
alter table uni360_private.routine_draft
  drop constraint if exists routine_draft_schedule_kind_check;
alter table uni360_private.routine_draft
  add constraint routine_draft_schedule_kind_check
    check (schedule_kind in ('daily', 'campus_cleaning', 'weekly', 'monthly', 'patrol'));

create or replace function public.list_routine_drafts(page_number integer)
returns table(
  id uuid,
  schedule_kind text,
  template_titles text[],
  first_date date,
  last_date date,
  generated_at timestamptz,
  published_at timestamptz
) language sql stable security invoker set search_path = '' as $$
  select d.id, d.schedule_kind, d.template_titles, d.first_date, d.last_date, d.generated_at, d.published_at
  from uni360_private.routine_draft d
  where d.published_at is not null
  order by d.published_at desc, d.id desc
  limit 16 offset greatest(page_number, 0)::bigint * 15;
$$;

create or replace function uni360_private.publish_adhoc_routine_schedule(
  schedule_kind text,
  first_date date,
  last_date date,
  template_ids uuid[],
  draft jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  titles text[];
  day jsonb;
  work_date date;
  origin timestamptz;
  assignment record;
  plan_id uuid;
  sched_id uuid;
  start_time time;
  duration_mins integer;
  published integer := 0;
  saved_id uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if schedule_kind is null or schedule_kind not in ('daily', 'weekly', 'monthly')
    or first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or last_date - first_date not between 0 and 30
    or coalesce(cardinality(template_ids), 0) = 0
    or jsonb_typeof(draft->'days') is distinct from 'array' then
    raise exception 'Generate a valid routine draft before publishing.' using errcode = '23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);

  select array_agg(d.title order by d.title, d.id) into titles
  from maintenance_api.preventive_task_definition d
  where d.id = any(template_ids) and d.is_active;

  if coalesce(cardinality(titles), 0) = 0 then
    raise exception 'Selected templates are no longer available.' using errcode = '23514';
  end if;

  for day in select * from jsonb_array_elements(draft->'days')
  loop
    work_date := (day->>'date')::date;
    origin := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
    for assignment in
      select * from jsonb_to_recordset(coalesce(day->'assignments', '[]'::jsonb))
        a(template_id uuid, facility_id uuid, worker_id uuid, starts integer, ends integer)
    loop
      if assignment.template_id is null or assignment.facility_id is null or assignment.worker_id is null
        or assignment.starts is null or assignment.ends is null or assignment.ends <= assignment.starts then
        raise exception 'Invalid assignment in draft.' using errcode = '23514';
      end if;
      start_time := make_time(assignment.starts / 60, assignment.starts % 60, 0);
      duration_mins := assignment.ends - assignment.starts;

      insert into public.preventive_task_plan(task_definition_id, facility_id)
      values (assignment.template_id, assignment.facility_id)
      on conflict (facility_id, task_definition_id) where cleaning_event_id is null
      do update set is_active = true
      returning id into plan_id;

      insert into public.preventive_schedule(plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, is_active)
      values (plan_id, schedule_kind, work_date, work_date, start_time, duration_mins, true)
      on conflict (plan_id, frequency, starts_on, local_time)
      do update set ends_on = greatest(public.preventive_schedule.ends_on, excluded.ends_on),
        duration_minutes = excluded.duration_minutes, is_active = true
      returning id into sched_id;

      insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
      values (
        sched_id,
        assignment.worker_id,
        origin + make_interval(mins => assignment.starts),
        origin + make_interval(mins => assignment.starts),
        origin + make_interval(mins => assignment.ends)
      )
      on conflict (plan_id, occurrence_at) do update
      set worker_id = excluded.worker_id,
        schedule_id = excluded.schedule_id,
        scheduled_for = excluded.scheduled_for,
        due_at = excluded.due_at,
        cancelled_at = null;

      published := published + 1;
    end loop;
  end loop;

  if published = 0 then
    raise exception 'There are no assignments to publish.' using errcode = '23514';
  end if;

  insert into uni360_private.routine_draft(
    schedule_kind, template_titles, first_date, last_date, published_at, published_count, payload
  ) values (
    schedule_kind, titles, first_date, last_date, clock_timestamp(), published, draft
  ) returning id into saved_id;

  return jsonb_build_object('id', saved_id, 'count', published);
end;
$$;

create or replace function public.publish_adhoc_routine_schedule(
  schedule_kind text,
  first_date date,
  last_date date,
  template_ids uuid[],
  draft jsonb
) returns jsonb language sql security invoker set search_path = '' as $$
  select uni360_private.publish_adhoc_routine_schedule(schedule_kind, first_date, last_date, template_ids, draft);
$$;
revoke all on function uni360_private.publish_adhoc_routine_schedule(text, date, date, uuid[], jsonb),
  public.publish_adhoc_routine_schedule(text, date, date, uuid[], jsonb) from public, anon, authenticated;
grant execute on function public.publish_adhoc_routine_schedule(text, date, date, uuid[], jsonb) to authenticated;

-- 8. Published Event Schedule table + atomic publish + published-only list/get RPCs.
create table if not exists uni360_private.published_event_schedule (
  id uuid primary key default gen_random_uuid(),
  name text not null check (nullif(btrim(name), '') is not null),
  event_dates date[] not null check (cardinality(event_dates) > 0),
  template_titles text[] not null check (cardinality(template_titles) > 0),
  published_at timestamptz not null default now(),
  published_count integer not null check (published_count > 0),
  payload jsonb not null check (jsonb_typeof(payload) = 'object')
);
create index if not exists published_event_schedule_published_idx
  on uni360_private.published_event_schedule(published_at desc, id desc);

alter table uni360_private.published_event_schedule enable row level security;
drop policy if exists published_event_schedule_admin_read on uni360_private.published_event_schedule;
create policy published_event_schedule_admin_read on uni360_private.published_event_schedule
  for select to authenticated using ((select public.can_manage_workforce()));
revoke all on uni360_private.published_event_schedule from public, anon, authenticated;
grant select on uni360_private.published_event_schedule to authenticated;

create or replace function uni360_private.publish_event_schedule_draft(
  event_name text,
  event_dates date[],
  template_ids uuid[],
  allow_overlap boolean,
  draft jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  clean_name text := btrim(coalesce(event_name, ''));
  clean_dates date[];
  titles text[];
  anchor_id uuid;
  day jsonb;
  work_date date;
  origin timestamptz;
  assignment record;
  plan_id uuid;
  sched_id uuid;
  start_time time;
  duration_mins integer;
  published integer := 0;
  saved_id uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if clean_name = '' or char_length(clean_name) > 120
    or coalesce(cardinality(event_dates), 0) = 0
    or coalesce(cardinality(template_ids), 0) = 0
    or jsonb_typeof(draft->'days') is distinct from 'array' then
    raise exception 'Generate a valid event schedule draft before publishing.' using errcode = '23514';
  end if;

  select array_agg(distinct d order by d) into clean_dates from unnest(event_dates) d;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);

  select array_agg(d.title order by d.title, d.id) into titles
  from maintenance_api.preventive_task_definition d
  where d.id = any(template_ids) and d.is_active;

  if coalesce(cardinality(titles), 0) = 0 then
    raise exception 'Selected templates are no longer available.' using errcode = '23514';
  end if;

  -- Create an anchor row in saved_cleaning_schedule so cleaning_event_id FK isolates event plans.
  insert into uni360_private.saved_cleaning_schedule(name, starts_on)
  values (clean_name, clean_dates[1])
  returning id into anchor_id;

  for day in select * from jsonb_array_elements(draft->'days')
  loop
    work_date := (day->>'date')::date;
    origin := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
    for assignment in
      select * from jsonb_to_recordset(coalesce(day->'assignments', '[]'::jsonb))
        a(template_id uuid, facility_id uuid, worker_id uuid, starts integer, ends integer)
    loop
      if assignment.template_id is null or assignment.facility_id is null or assignment.worker_id is null
        or assignment.starts is null or assignment.ends is null or assignment.ends <= assignment.starts then
        raise exception 'Invalid assignment in event draft.' using errcode = '23514';
      end if;
      start_time := make_time(assignment.starts / 60, assignment.starts % 60, 0);
      duration_mins := assignment.ends - assignment.starts;

      insert into public.preventive_task_plan(task_definition_id, facility_id, cleaning_event_id, allow_event_overlap)
      values (assignment.template_id, assignment.facility_id, anchor_id, coalesce(allow_overlap, false))
      on conflict (cleaning_event_id, facility_id, task_definition_id) where cleaning_event_id is not null
      do update set is_active = true, allow_event_overlap = excluded.allow_event_overlap
      returning id into plan_id;

      insert into public.preventive_schedule(plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, is_active)
      values (plan_id, 'daily', work_date, work_date, start_time, duration_mins, true)
      on conflict (plan_id, frequency, starts_on, local_time)
      do update set duration_minutes = excluded.duration_minutes, is_active = true
      returning id into sched_id;

      insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
      values (
        sched_id,
        assignment.worker_id,
        origin + make_interval(mins => assignment.starts),
        origin + make_interval(mins => assignment.starts),
        origin + make_interval(mins => assignment.ends)
      )
      on conflict (plan_id, occurrence_at) do update
      set worker_id = excluded.worker_id,
        schedule_id = excluded.schedule_id,
        scheduled_for = excluded.scheduled_for,
        due_at = excluded.due_at,
        cancelled_at = null;

      published := published + 1;
    end loop;
  end loop;

  if published = 0 then
    raise exception 'There are no assignments to publish.' using errcode = '23514';
  end if;

  insert into uni360_private.published_event_schedule(
    name, event_dates, template_titles, published_at, published_count, payload
  ) values (
    clean_name, clean_dates, titles, clock_timestamp(), published, draft
  ) returning id into saved_id;

  return jsonb_build_object('id', saved_id, 'count', published);
end;
$$;

create or replace function public.publish_event_schedule_draft(
  event_name text,
  event_dates date[],
  template_ids uuid[],
  allow_overlap boolean,
  draft jsonb
) returns jsonb language sql security invoker set search_path = '' as $$
  select uni360_private.publish_event_schedule_draft(event_name, event_dates, template_ids, allow_overlap, draft);
$$;

create or replace function public.list_published_event_schedules(page_number integer)
returns table(
  id uuid,
  name text,
  event_dates date[],
  template_titles text[],
  published_at timestamptz,
  published_count integer
) language sql stable security invoker set search_path = '' as $$
  select e.id, e.name, e.event_dates, e.template_titles, e.published_at, e.published_count
  from uni360_private.published_event_schedule e
  order by e.published_at desc, e.id desc
  limit 16 offset greatest(page_number, 0)::bigint * 15;
$$;

create or replace function public.get_published_event_schedule(target_event uuid)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'id', e.id,
    'name', e.name,
    'event_dates', e.event_dates,
    'template_titles', e.template_titles,
    'published_at', e.published_at,
    'published_count', e.published_count,
    'payload', e.payload
  )
  from uni360_private.published_event_schedule e
  where e.id = target_event;
$$;

revoke all on function uni360_private.publish_event_schedule_draft(text, date[], uuid[], boolean, jsonb),
  public.publish_event_schedule_draft(text, date[], uuid[], boolean, jsonb),
  public.list_published_event_schedules(integer),
  public.get_published_event_schedule(uuid) from public, anon, authenticated;
grant execute on function public.publish_event_schedule_draft(text, date[], uuid[], boolean, jsonb),
  public.list_published_event_schedules(integer),
  public.get_published_event_schedule(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
