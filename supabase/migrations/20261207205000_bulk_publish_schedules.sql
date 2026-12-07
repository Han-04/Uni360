begin;

-- Replace row-by-row publish loops with fast bulk set-based upserts + 120s local timeout
-- so publishing thousands of work orders (e.g. 3,628 Sweep & Mop tasks) completes in seconds.

create or replace function uni360_private.publish_adhoc_routine_schedule(
  schedule_kind text,
  first_date date,
  last_date date,
  template_ids uuid[],
  draft jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  titles text[];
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

  perform pg_catalog.set_config('statement_timeout', '120000', true);
  perform pg_catalog.pg_advisory_xact_lock(360, 2);

  select array_agg(d.title order by d.title, d.id) into titles
  from maintenance_api.preventive_task_definition d
  where d.id = any(template_ids) and d.is_active;

  if coalesce(cardinality(titles), 0) = 0 then
    raise exception 'Selected templates are no longer available.' using errcode = '23514';
  end if;

  -- Flatten all draft assignments into a temporary working table.
  create temp table _pub_rows on commit drop as
  select distinct on (a.template_id, a.facility_id, (day->>'date')::date, a.starts)
    (day->>'date')::date as work_date,
    ((day->>'date')::date::timestamp at time zone 'Asia/Kuala_Lumpur') as origin,
    a.template_id,
    a.facility_id,
    a.worker_id,
    a.starts,
    a.ends,
    pg_catalog.make_time((a.starts / 60)::int, (a.starts % 60)::int, 0::double precision) as local_time,
    (a.ends - a.starts)::int as duration_mins
  from jsonb_array_elements(draft->'days') day
  cross join lateral jsonb_to_recordset(coalesce(day->'assignments', '[]'::jsonb))
    a(template_id uuid, facility_id uuid, worker_id uuid, starts integer, ends integer)
  where a.template_id is not null and a.facility_id is not null and a.worker_id is not null
    and a.starts is not null and a.ends is not null and a.ends > a.starts and a.starts < 1440;

  if not exists (select 1 from _pub_rows) then
    raise exception 'There are no assignments to publish.' using errcode = '23514';
  end if;

  -- 1. Bulk upsert preventive_task_plan.
  insert into public.preventive_task_plan(task_definition_id, facility_id)
  select distinct r.template_id, r.facility_id from _pub_rows r
  on conflict (facility_id, task_definition_id) where cleaning_event_id is null
  do update set is_active = true;

  -- 2. Bulk upsert preventive_schedule.
  insert into public.preventive_schedule(
    plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, is_active
  )
  select distinct on (p.id, schedule_kind, r.work_date, r.local_time)
    p.id, schedule_kind, r.work_date, r.work_date, r.local_time, r.duration_mins, true
  from _pub_rows r
  join public.preventive_task_plan p
    on p.task_definition_id = r.template_id
   and p.facility_id = r.facility_id
   and p.cleaning_event_id is null
  on conflict (plan_id, frequency, starts_on, local_time)
  do update set ends_on = greatest(public.preventive_schedule.ends_on, excluded.ends_on),
    duration_minutes = excluded.duration_minutes, is_active = true;

  -- 3. Bulk upsert preventive_work_order.
  insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
  select
    s.id,
    r.worker_id,
    r.origin + pg_catalog.make_interval(mins => r.starts),
    r.origin + pg_catalog.make_interval(mins => r.starts),
    r.origin + pg_catalog.make_interval(mins => r.ends)
  from _pub_rows r
  join public.preventive_task_plan p
    on p.task_definition_id = r.template_id
   and p.facility_id = r.facility_id
   and p.cleaning_event_id is null
  join public.preventive_schedule s
    on s.plan_id = p.id
   and s.frequency = schedule_kind
   and s.starts_on = r.work_date
   and s.local_time = r.local_time
  on conflict (plan_id, occurrence_at) do update
  set worker_id = excluded.worker_id,
    schedule_id = excluded.schedule_id,
    scheduled_for = excluded.scheduled_for,
    due_at = excluded.due_at,
    cancelled_at = null;

  get diagnostics published = row_count;

  insert into uni360_private.routine_draft(
    schedule_kind, template_titles, first_date, last_date, published_at, published_count, payload
  ) values (
    schedule_kind, titles, first_date, last_date, clock_timestamp(), published, draft
  ) returning id into saved_id;

  return jsonb_build_object('id', saved_id, 'count', published);
end;
$$;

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

  perform pg_catalog.set_config('statement_timeout', '120000', true);
  perform pg_catalog.pg_advisory_xact_lock(360, 2);

  select array_agg(d.title order by d.title, d.id) into titles
  from maintenance_api.preventive_task_definition d
  where d.id = any(template_ids) and d.is_active;

  if coalesce(cardinality(titles), 0) = 0 then
    raise exception 'Selected templates are no longer available.' using errcode = '23514';
  end if;

  create temp table _pub_event_rows on commit drop as
  select distinct on (a.template_id, a.facility_id, (day->>'date')::date, a.starts)
    (day->>'date')::date as work_date,
    ((day->>'date')::date::timestamp at time zone 'Asia/Kuala_Lumpur') as origin,
    a.template_id,
    a.facility_id,
    a.worker_id,
    a.starts,
    a.ends,
    pg_catalog.make_time((a.starts / 60)::int, (a.starts % 60)::int, 0::double precision) as local_time,
    (a.ends - a.starts)::int as duration_mins
  from jsonb_array_elements(draft->'days') day
  cross join lateral jsonb_to_recordset(coalesce(day->'assignments', '[]'::jsonb))
    a(template_id uuid, facility_id uuid, worker_id uuid, starts integer, ends integer)
  where a.template_id is not null and a.facility_id is not null and a.worker_id is not null
    and a.starts is not null and a.ends is not null and a.ends > a.starts and a.starts < 1440;

  if not exists (select 1 from _pub_event_rows) then
    raise exception 'There are no assignments to publish.' using errcode = '23514';
  end if;

  insert into uni360_private.saved_cleaning_schedule(name, starts_on)
  values (clean_name, clean_dates[1])
  returning id into anchor_id;

  insert into public.preventive_task_plan(task_definition_id, facility_id, cleaning_event_id, allow_event_overlap)
  select distinct r.template_id, r.facility_id, anchor_id, coalesce(allow_overlap, false)
  from _pub_event_rows r
  on conflict (cleaning_event_id, facility_id, task_definition_id) where cleaning_event_id is not null
  do update set is_active = true, allow_event_overlap = excluded.allow_event_overlap;

  insert into public.preventive_schedule(
    plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, is_active
  )
  select distinct on (p.id, r.work_date, r.local_time)
    p.id, 'daily', r.work_date, r.work_date, r.local_time, r.duration_mins, true
  from _pub_event_rows r
  join public.preventive_task_plan p
    on p.cleaning_event_id = anchor_id
   and p.task_definition_id = r.template_id
   and p.facility_id = r.facility_id
  on conflict (plan_id, frequency, starts_on, local_time)
  do update set duration_minutes = excluded.duration_minutes, is_active = true;

  insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
  select
    s.id,
    r.worker_id,
    r.origin + pg_catalog.make_interval(mins => r.starts),
    r.origin + pg_catalog.make_interval(mins => r.starts),
    r.origin + pg_catalog.make_interval(mins => r.ends)
  from _pub_event_rows r
  join public.preventive_task_plan p
    on p.cleaning_event_id = anchor_id
   and p.task_definition_id = r.template_id
   and p.facility_id = r.facility_id
  join public.preventive_schedule s
    on s.plan_id = p.id
   and s.frequency = 'daily'
   and s.starts_on = r.work_date
   and s.local_time = r.local_time
  on conflict (plan_id, occurrence_at) do update
  set worker_id = excluded.worker_id,
    schedule_id = excluded.schedule_id,
    scheduled_for = excluded.scheduled_for,
    due_at = excluded.due_at,
    cancelled_at = null;

  get diagnostics published = row_count;

  insert into uni360_private.published_event_schedule(
    name, event_dates, template_titles, published_at, published_count, payload
  ) values (
    clean_name, clean_dates, titles, clock_timestamp(), published, draft
  ) returning id into saved_id;

  return jsonb_build_object('id', saved_id, 'count', published);
end;
$$;

grant execute on function uni360_private.publish_adhoc_routine_schedule(text, date, date, uuid[], jsonb) to authenticated;
grant execute on function uni360_private.publish_event_schedule_draft(text, date[], uuid[], boolean, jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
