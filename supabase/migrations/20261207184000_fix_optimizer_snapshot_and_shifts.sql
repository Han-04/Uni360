begin;

-- Fix & optimize build_day_optimizer_snapshot:
-- 1. Support worker_profile.fixed_shift ('morning' / 'afternoon') in addition to dated worker_availability.
-- 2. Compute template_eligibility once per template (instead of per task) so large multi-location
--    selections (e.g. 2,000+ locations) run fast and produce compact JSON snapshots.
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
  ), dated_windows as materialized (
    select v.worker_id, v.shift_start, v.shift_end
    from maintenance_api.worker_availability v
    where v.shift_start < tomorrow and v.shift_end > origin
      and lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none', 'rejected')
  ), available_windows as materialized (
    select worker_id, shift_start, shift_end from dated_windows
    union all
    select w.worker_id,
      (work_date + slot.starts) at time zone 'Asia/Kuala_Lumpur',
      (work_date + slot.ends) at time zone 'Asia/Kuala_Lumpur'
    from public.worker_profile w
    cross join (values
      ('morning', time '08:00', time '12:00'),
      ('morning', time '13:00', time '16:00'),
      ('afternoon', time '14:00', time '18:00'),
      ('afternoon', time '19:00', time '22:00')
    ) slot(shift, starts, ends)
    where w.fixed_shift = slot.shift
      and not exists (select 1 from dated_windows v where v.worker_id = w.worker_id)
  ), staff as materialized (
    select w.worker_id as id, a.full_name as name, lower(btrim(w.job_role)) as role,
      least(480, w.daily_work_limit_minutes) as capacity
    from public.worker_profile w join public.account a on a.user_id = w.worker_id
    where a.is_active and a.role = 'worker' and lower(btrim(w.employment_status)) = 'active'
      and (work_date <> today or uni360_private.staff_on_duty(w.worker_id))
      and exists (select 1 from available_windows v where v.worker_id = w.worker_id)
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
  ), requested as materialized (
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
  ), distinct_templates as materialized (
    select distinct template_id, required_job_role, required_skill_id, cleaning_certification
    from requested
  ), template_eligibility as (
    select
      dt.template_id,
      array(
        select s.id from staff s
        where (nullif(btrim(dt.required_job_role), '') is null or s.role = lower(btrim(dt.required_job_role)))
          and (dt.required_skill_id is null or exists (
            select 1 from maintenance_api.worker_skill k where k.worker_id = s.id and k.skill_id = dt.required_skill_id
          ))
          and (nullif(btrim(dt.cleaning_certification), '') is null or exists (
            select 1 from maintenance_api.worker_certification c
            where c.worker_id = s.id and c.verified
              and lower(btrim(c.certification_name)) = lower(btrim(dt.cleaning_certification))
          ))
        order by s.id
      ) as eligible
    from distinct_templates dt
  ), target_facilities as materialized (
    select distinct facility_id from requested
  )
  select jsonb_build_object(
    'date', work_date,
    'origin', origin,
    'template_eligibility', (select coalesce(jsonb_object_agg(te.template_id, te.eligible), '{}'::jsonb)
      from template_eligibility te),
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
      'equipment', t.equipment,
      'allow_space_overlap', t.allow_space_overlap
    ) order by t.earliest, t.task_id), '[]'::jsonb) from requested t),
    'workers', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', s.id,
      'name', s.name,
      'capacity', s.capacity,
      'availability', (select coalesce(jsonb_agg(jsonb_build_array(
        ceil(extract(epoch from greatest(v.shift_start, origin) - origin) / 60)::integer,
        floor(extract(epoch from least(v.shift_end, tomorrow) - origin) / 60)::integer
      ) order by v.shift_start, v.shift_end), '[]'::jsonb)
        from available_windows v where v.worker_id = s.id),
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

-- Also avoid calling preventive_facility_active() per row in adhoc_routine_optimizer_inputs
-- (build_day_optimizer_snapshot already filters strictly to active facilities in `tree`).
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

  foreach work_date in array coalesce(target_dates, '{}'::date[])
  loop
    return next uni360_private.build_day_optimizer_snapshot(work_date, items);
  end loop;
end;
$$;

-- Fix maintenance_api.preventive_work_order_target reference in event_schedule_optimizer_inputs as well.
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
        coalesce(l.path, t.facility_path, t.facility_name) as location_path,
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
  cross join (select distinct unnest(location_ids) as id) l;

  foreach work_date in array clean_dates
  loop
    snapshots := snapshots || jsonb_build_array(
      uni360_private.build_day_optimizer_snapshot(work_date, items)
    );
  end loop;

  return jsonb_build_object('conflicts', '[]'::jsonb, 'snapshots', snapshots);
end;
$$;

notify pgrst, 'reload schema';
commit;
