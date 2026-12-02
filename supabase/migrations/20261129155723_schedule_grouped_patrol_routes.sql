begin;

create function uni360_private.manage_security_patrol_plan(target_plan uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.can_manage_workforce()
    and exists (
      select 1 from public.preventive_task_plan p
      where p.id = target_plan and p.facility_id is null
        and p.campaign_name = 'Security Patrol route'
    )
    and exists (
      select 1 from maintenance_api.preventive_campaign_target t
      where t.plan_id = target_plan
    )
    and not exists (
      select 1 from maintenance_api.preventive_campaign_target t
      where t.plan_id = target_plan
        and not uni360_private.preventive_manage_zone(
          uni360_private.facility_access_zone(t.facility_id))
    );
$$;

revoke all on function uni360_private.manage_security_patrol_plan(uuid)
  from public, anon, authenticated;
grant execute on function uni360_private.manage_security_patrol_plan(uuid)
  to authenticated;

create policy security_patrol_plan_read on public.preventive_task_plan
  for select to authenticated
  using (facility_id is null and campaign_name = 'Security Patrol route'
    and uni360_private.manage_security_patrol_plan(id));

-- Grouped patrols pass a fixed end time. Standard scheduling keeps its
-- existing window between consecutive requests.
do $migration$
declare
  target regprocedure;
  original text;
  updated text;
  definition text;
begin
  for target, original, updated in values
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'lead(o.occurrence, 1, closes) over (partition by o.facility_id, o.template_id order by o.occurrence) as cutoff',
      $sql$least(o.fixed_end, lead(o.occurrence, 1, closes) over (
        partition by o.facility_id, o.template_id order by o.occurrence)) as cutoff$sql$),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'select * from occurrences',
      'select occurrences.*, null::timestamptz as fixed_end from occurrences'),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'facility_id uuid, occurrence timestamptz',
      'facility_id uuid, occurrence timestamptz, fixed_end timestamptz'),
    ('uni360_private.review_work_submission(uuid,boolean,text)'::regprocedure,
      'and uni360_private.preventive_manage_zone(p.zone_id)',
      $sql$and (uni360_private.preventive_manage_zone(p.zone_id)
        or uni360_private.manage_security_patrol_plan(p.id))$sql$)
  loop
    definition := pg_get_functiondef(target);
    if length(definition) - length(replace(definition, original, '')) <> length(original) then
      raise exception 'Expected one matching patrol scheduling rule in %.', target;
    end if;
    execute replace(definition, original, updated);
  end loop;
end;
$migration$;

create function uni360_private.review_security_patrol_route(
  target_facilities uuid[], target_template uuid, first_date date, last_date date,
  reviewed jsonb, verified jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  route_name constant text := 'Security Patrol route';
  round_minutes constant integer := 60;
  route_times constant time[] := array[
    time '08:00', time '09:00', time '10:00', time '11:00',
    time '13:00', time '14:00', time '15:00', time '16:00',
    time '17:00', time '18:00', time '19:00'
  ];
  facilities uuid[];
  definition maintenance_api.preventive_task_definition%rowtype;
  route_plan uuid;
  plan_active boolean;
  day date;
  opens timestamptz;
  closes timestamptz;
  location_label text;
  prior_load jsonb;
  slots jsonb;
  draft jsonb := '[]'::jsonb;
  warnings jsonb;
  item record;
  target_schedule uuid;
  published integer := 0;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if first_date is null or last_date is null or not isfinite(first_date)
    or not isfinite(last_date) or last_date < first_date then
    raise exception 'Choose a valid patrol date range.' using errcode = '23514';
  end if;

  select array_agg(distinct id order by id) into facilities
  from unnest(target_facilities) selected(id) where id is not null;
  if facilities is null or cardinality(facilities) <> cardinality(target_facilities) then
    raise exception 'Select at least one distinct facility for the patrol route.' using errcode = '23514';
  end if;

  select d.* into definition from maintenance_api.preventive_task_definition d
  where d.id = target_template and d.is_active
    and (lower(btrim(d.category)) = 'security patrol' or lower(btrim(d.title)) = 'security patrol')
    and (d.zone_id is null or uni360_private.preventive_manage_zone(d.zone_id));
  if not found then
    raise exception 'Choose an active Security Patrol template you manage.' using errcode = '23514';
  end if;

  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;
  if (select count(*) from public.preventive_facility f
      where f.id = any(facilities) and uni360_private.preventive_facility_active(f.id)
        and uni360_private.preventive_manage_zone(uni360_private.facility_access_zone(f.id)))
      <> cardinality(facilities) then
    raise exception 'Select active facilities you manage for the patrol route.' using errcode = '23514';
  end if;

  -- Keep one plan for a template and exact set of route locations. Each
  -- published order snapshots all its locations through the existing trigger.
  select p.id, p.is_active into route_plan, plan_active
  from public.preventive_task_plan p
  where p.facility_id is null and p.campaign_name = route_name
    and p.task_definition_id = target_template
    and (select array_agg(t.facility_id order by t.facility_id)
      from maintenance_api.preventive_campaign_target t where t.plan_id = p.id) = facilities
  order by p.id limit 1;
  if route_plan is not null and not plan_active then
    raise exception 'This Security Patrol route is inactive.' using errcode = '23514';
  end if;

  opens := first_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  closes := (last_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  location_label := 'Patrol route (' || cardinality(facilities) || ' facilities)';
  select coalesce(jsonb_object_agg(t.worker_id, t.minutes), '{}'::jsonb) into prior_load
  from (
    select o.worker_id, sum(coalesce(c.actual_minutes,
      ceil(extract(epoch from (least(o.due_at, closes) - greatest(o.scheduled_for, opens))) / 60)::integer)) as minutes
    from public.preventive_work_order o
    left join maintenance_api.preventive_work_completion c on c.work_order_id = o.id
    where o.worker_id is not null and o.cancelled_at is null and o.scheduled_for < closes and o.due_at > opens
    group by o.worker_id
  ) t;

  for day in select first_date + offset_day
    from generate_series(0, last_date - first_date) as days(offset_day) order by offset_day
  loop
    select jsonb_agg(jsonb_build_object(
      'plan_id', route_plan, 'title', definition.title, 'facility', location_label,
      'template_id', target_template, 'required_job_role', definition.required_job_role,
      'required_skill_id', definition.required_skill_id, 'duration_minutes', round_minutes,
      'occurrence', slot.starts,
      'fixed_end', slot.starts + interval '1 hour'
    ) order by slot.starts)
    into slots
    from unnest(route_times) AS t(local_time)
    cross join lateral (select (day + t.local_time) at time zone 'Asia/Kuala_Lumpur' as starts) slot;
    draft := draft || uni360_private.assign_preventive_day(day, null, slots, draft, prior_load);
  end loop;

  warnings := uni360_private.preventive_schedule_warnings(
    draft, facilities, target_template, 'daily', first_date, last_date
  ) || (
    select coalesce(jsonb_agg(jsonb_build_object(
      'date', (o.occurrence_at at time zone 'Asia/Kuala_Lumpur')::date,
      'location', 'Overlapping patrol route',
      'task', definition.title,
      'time', (o.occurrence_at at time zone 'Asia/Kuala_Lumpur')::time,
      'source', 'Work order'
    ) order by o.occurrence_at, o.id), '[]'::jsonb)
    from public.preventive_work_order o
    join public.preventive_task_plan p on p.id = o.plan_id
    where o.cancelled_at is null and o.occurrence_at >= opens and o.occurrence_at < closes
      and p.id is distinct from route_plan and p.task_definition_id = target_template
      and p.facility_id is null and p.campaign_name = route_name
      and uni360_private.manage_security_patrol_plan(p.id)
      and exists (select 1 from maintenance_api.preventive_campaign_target t
        where t.plan_id = p.id and t.facility_id = any(facilities))
  );
  if reviewed is null then
    return jsonb_build_object('rows', draft, 'warnings', warnings);
  end if;

  perform uni360_private.require_schedule_verification(warnings, verified);
  if reviewed is distinct from draft then
    raise exception 'The patrol draft changed. Run Auto Schedule again and review it.' using errcode = '23514';
  end if;
  if not exists (select 1 from jsonb_to_recordset(draft) r(worker_id uuid) where r.worker_id is not null) then
    return jsonb_build_object('approved', 0, 'plan_id', route_plan);
  end if;

  if route_plan is null then
    insert into public.preventive_task_plan(task_definition_id, campaign_name)
    values (target_template, route_name) returning id into route_plan;
    insert into maintenance_api.preventive_campaign_target (plan_id, facility_id)
    select route_plan, selected.id from unnest(facilities) selected(id);
  end if;

  insert into public.preventive_schedule as s (plan_id, frequency, starts_on, ends_on, local_time, duration_minutes)
  select route_plan, 'daily', first_date, last_date, t.local_time, round_minutes
  from unnest(route_times) t(local_time)
  on conflict (plan_id, frequency, starts_on, local_time) do update
  set ends_on = greatest(s.ends_on, excluded.ends_on), duration_minutes = excluded.duration_minutes, is_active = true;

  for item in select * from jsonb_to_recordset(draft) r(
    worker_id uuid, existing_id uuid, occurrence timestamptz, starts timestamptz, ends timestamptz
  ) where r.worker_id is not null
  loop
    select s.id into strict target_schedule from public.preventive_schedule s
    where s.plan_id = route_plan and s.starts_on = first_date and s.frequency = 'daily'
      and s.local_time = (item.occurrence at time zone 'Asia/Kuala_Lumpur')::time;
    if item.existing_id is null then
      insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
      values (target_schedule, item.worker_id, item.occurrence, item.starts, item.ends);
    else
      update public.preventive_work_order set schedule_id = target_schedule, worker_id = item.worker_id,
        scheduled_for = item.starts, due_at = item.ends
      where id = item.existing_id and worker_id is null and cancelled_at is null;
      if not found then
        raise exception 'A patrol assignment changed. Generate a new draft.' using errcode = '23514';
      end if;
    end if;
    published := published + 1;
  end loop;
  return jsonb_build_object('approved', published, 'plan_id', route_plan);
end;
$$;

create function public.review_security_patrol_route(
  target_facilities uuid[], target_template uuid, first_date date, last_date date,
  reviewed jsonb default null, verified jsonb default null
) returns jsonb language sql security invoker set search_path = '' as $$
  select uni360_private.review_security_patrol_route(target_facilities, target_template,
    first_date, last_date, reviewed, verified);
$$;

revoke all on function uni360_private.review_security_patrol_route(uuid[],uuid,date,date,jsonb,jsonb),
  public.review_security_patrol_route(uuid[],uuid,date,date,jsonb,jsonb) from public, anon, authenticated;
grant execute on function uni360_private.review_security_patrol_route(uuid[],uuid,date,date,jsonb,jsonb),
  public.review_security_patrol_route(uuid[],uuid,date,date,jsonb,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
