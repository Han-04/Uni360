begin;

-- 1. Update build_day_optimizer_snapshot so active non-cleaner/non-guard workers (e.g. technicians)
--    have a default Mon-Fri shift (08:00-12:00, 13:00-17:00) on future weekdays when no dated
--    worker_availability row exists yet (dated availability and approved leave still take precedence).
create or replace function uni360_private.build_day_optimizer_snapshot(
  work_date date,
  task_items jsonb
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  origin timestamptz := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  tomorrow timestamptz := origin + interval '1 day';
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  day_of_week integer := extract(isodow from work_date)::integer;
  day_bit integer := 1 << (day_of_week - 1);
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
  ), dated_any as materialized (
    select distinct v.worker_id
    from maintenance_api.worker_availability v
    where v.shift_start < tomorrow and v.shift_end > origin
  ), dated_windows as materialized (
    select v.worker_id, v.shift_start, v.shift_end
    from maintenance_api.worker_availability v
    where v.shift_start < tomorrow and v.shift_end > origin
      and lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none', 'rejected')
  ), available_windows as materialized (
    select worker_id, shift_start, shift_end from dated_windows
    union all
    -- Cleaners with fixed morning/afternoon shifts (Mon-Sat)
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
      and day_of_week <= 6
      and not exists (select 1 from dated_any v where v.worker_id = w.worker_id)
    union all
    -- Security guards with repeating 8-hour patrol roster shifts
    select r.worker_id,
      origin + pg_catalog.make_interval(hours => r.shift_hour),
      origin + pg_catalog.make_interval(hours => r.shift_hour + 8)
    from uni360_private.fixed_patrol_roster r
    where (r.weekdays & day_bit) <> 0
      and not exists (select 1 from dated_any v where v.worker_id = r.worker_id)
    union all
    -- Other active staff (e.g. Technicians) default Mon-Fri shift when no dated availability is set
    select w.worker_id,
      (work_date + slot.starts) at time zone 'Asia/Kuala_Lumpur',
      (work_date + slot.ends) at time zone 'Asia/Kuala_Lumpur'
    from public.worker_profile w
    cross join (values
      (time '08:00', time '12:00'),
      (time '13:00', time '17:00')
    ) slot(starts, ends)
    where day_of_week <= 5
      and w.fixed_shift is null
      and not exists (select 1 from uni360_private.fixed_patrol_roster r where r.worker_id = w.worker_id)
      and not exists (select 1 from dated_any v where v.worker_id = w.worker_id)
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
      'occurrence', origin + pg_catalog.make_interval(mins => t.earliest),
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

-- 2. Spread Monthly maintenance strictly across Monday-Friday weekdays (extract(isodow from d) <= 5).
do $patch$
declare
  src text := pg_get_functiondef('public.adhoc_routine_optimizer_inputs(text,uuid[],uuid[],date,date,time[])'::regprocedure);
begin
  if strpos(src, 'extract(isodow from d) < 7') > 0 then
    src := replace(src, 'extract(isodow from d) < 7', 'extract(isodow from d) <= 5');
    execute src;
  end if;
end;
$patch$;

notify pgrst, 'reload schema';
commit;
