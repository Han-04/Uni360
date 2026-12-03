begin;

set local lock_timeout = '8s';

-- Active maintenance administrators can manage every facility on campus.
alter policy facility_read on public.preventive_facility
  using ((select public.can_manage_workforce()));
alter policy facility_create on public.preventive_facility
  with check ((select public.can_manage_workforce()));
alter policy facility_edit on public.preventive_facility
  using ((select public.can_manage_workforce()))
  with check ((select public.can_manage_workforce()));
alter policy facility_delete on public.preventive_facility
  using (parent_id is not null and (select public.can_manage_workforce()));

alter policy plan_manage on public.preventive_task_plan
  using ((facility_id is not null and (select public.can_manage_workforce()))
    or (select uni360_private.preventive_super_admin()))
  with check ((facility_id is not null and (select public.can_manage_workforce()))
    or (select uni360_private.preventive_super_admin()));

alter policy template_read on uni360_data.maintenance_template
  using (case record_kind
    when 'corrective_category' then uni360_private.corrective_active()
    when 'preventive_task_definition' then (select public.can_manage_workforce())
    else false
  end);
alter policy template_create on uni360_data.maintenance_template
  with check (record_kind in ('corrective_category', 'preventive_task_definition')
    and (select public.can_manage_workforce()));
alter policy template_update on uni360_data.maintenance_template
  using (record_kind in ('corrective_category', 'preventive_task_definition')
    and (select public.can_manage_workforce()))
  with check (record_kind in ('corrective_category', 'preventive_task_definition')
    and (select public.can_manage_workforce()));

alter policy scope_read on uni360_data.maintenance_scope
  using (case record_kind
    when 'preventive_campaign_target' then (select uni360_private.preventive_super_admin())
    when 'preventive_work_order_target' then exists (
      select 1 from public.preventive_work_order o where o.id = maintenance_scope.work_order_id)
    when 'corrective_site' then (select public.can_manage_workforce())
    else false
  end);
alter policy scope_manage on uni360_data.maintenance_scope
  using (record_kind = 'preventive_campaign_target'
    and (select uni360_private.preventive_super_admin()))
  with check (record_kind = 'preventive_campaign_target'
    and (select uni360_private.preventive_super_admin())
    and exists (select 1 from public.preventive_task_plan p
      where p.id = maintenance_scope.plan_id and p.facility_id is null));

alter policy execution_read on uni360_data.maintenance_execution
  using (case record_kind
    when 'corrective_visit' then exists (
      select 1 from public.corrective_incident i where i.id = maintenance_execution.incident_id
        and ((select public.can_manage_workforce())
          or (i.worker_id = auth.uid() and maintenance_execution.worker_id = auth.uid())))
    when 'corrective_position' then exists (
      select 1 from public.corrective_incident i where i.id = maintenance_execution.position_incident_id
        and (select public.can_manage_workforce()))
    when 'preventive_work_completion' then exists (
      select 1 from public.preventive_work_order o where o.id = maintenance_execution.work_order_id)
    else false
  end);

alter policy corrective_evidence_read on storage.objects
  using (
    bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
    and (
      (owner_id = auth.uid()::text and not uni360_private.corrective_registered_photo(name))
      or exists (select 1 from public.corrective_incident i
        where i.report_photo = objects.name
          or (objects.name = any(i.prior_report_photos)
            and (i.reporter_id = auth.uid() or (select public.can_manage_workforce()))))
      or exists (select 1 from maintenance_api.corrective_photo p where p.path = objects.name)
    )
  );

-- Preserve the association to the facility itself for all existing reports and plans.
alter table public.corrective_incident
  add constraint corrective_incident_facility_id_fkey
    foreign key (facility_id) references public.preventive_facility(id) not valid;
alter table public.preventive_task_plan
  add constraint preventive_task_plan_facility_id_fkey
    foreign key (facility_id) references public.preventive_facility(id) not valid;
alter table public.corrective_incident validate constraint corrective_incident_facility_id_fkey;
alter table public.preventive_task_plan validate constraint preventive_task_plan_facility_id_fkey;
alter table public.corrective_incident drop constraint corrective_incident_facility_scope_fkey;
alter table public.preventive_task_plan drop constraint preventive_task_plan_facility_scope_fkey;

drop trigger assign_facility_access_scope on public.preventive_facility;
drop trigger preventive_validate_plan_template on public.preventive_task_plan;
drop view maintenance_api.preventive_zone_admin;
drop view maintenance_api.preventive_zone;
drop function maintenance_api.preventive_task_definition(maintenance_api.preventive_task_plan);
drop function maintenance_api.preventive_schedule(maintenance_api.preventive_task_plan);
drop function maintenance_api.preventive_task_plan(maintenance_api.preventive_work_order);
drop view maintenance_api.preventive_task_plan;
drop view maintenance_api.preventive_task_definition;

delete from uni360_data.maintenance_scope where record_kind = 'preventive_zone_admin';

-- Rebuild the shared-table checks so the remaining record kinds keep their shape.
alter table uni360_data.maintenance_scope
  drop constraint valid_record_kind,
  drop constraint zone_admin_role_matches,
  drop constraint shape_preventive_zone_admin,
  drop constraint shape_corrective_deferrable_order,
  drop constraint shape_corrective_site,
  drop constraint shape_preventive_campaign_target,
  drop constraint shape_preventive_work_order_target,
  drop column administrator_id,
  drop column account_role,
  drop column zone_id,
  add constraint valid_record_kind check (record_kind in (
    'corrective_deferrable_order', 'corrective_site', 'preventive_campaign_target', 'preventive_work_order_target')),
  add constraint shape_corrective_deferrable_order check (
    record_kind <> 'corrective_deferrable_order' or (
      order_id is not null and marked_by is not null and marked_at is not null
      and facility_id is null and facility_name is null and facility_path is null and latitude is null
      and longitude is null and plan_id is null and qr_token is null and radius_m is null
      and site_facility_id is null and work_order_id is null)),
  add constraint shape_corrective_site check (
    record_kind <> 'corrective_site' or (
      site_facility_id is not null and latitude is not null and longitude is not null
      and radius_m is not null and qr_token is not null and facility_id is null and facility_name is null
      and facility_path is null and marked_at is null and marked_by is null and order_id is null
      and plan_id is null and work_order_id is null)),
  add constraint shape_preventive_campaign_target check (
    record_kind <> 'preventive_campaign_target' or (
      plan_id is not null and facility_id is not null and facility_name is null and facility_path is null
      and latitude is null and longitude is null and marked_at is null and marked_by is null
      and order_id is null and qr_token is null and radius_m is null and site_facility_id is null
      and work_order_id is null)),
  add constraint shape_preventive_work_order_target check (
    record_kind <> 'preventive_work_order_target' or (
      work_order_id is not null and facility_id is not null and facility_name is not null
      and facility_path is not null and latitude is null and longitude is null and marked_at is null
      and marked_by is null and order_id is null and plan_id is null and qr_token is null
      and radius_m is null and site_facility_id is null));

alter table uni360_data.maintenance_template
  drop constraint shape_corrective_category,
  drop constraint shape_corrective_training_example,
  drop column zone_id,
  add constraint shape_corrective_category check (
    record_kind <> 'corrective_category' or (
      name is not null and team is not null and active is not null and category is null
      and checklist is null and duration_minutes is null and example_category is null
      and example_description is null and id is null and instructions is null and is_active is null
      and required_job_role is null and required_skill_id is null and title is null)),
  add constraint shape_corrective_training_example check (
    record_kind <> 'corrective_training_example' or (
      example_category is not null and example_description is not null and active is null
      and category is null and checklist is null and duration_minutes is null and id is null
      and instructions is null and is_active is null and name is null and required_job_role is null
      and required_skill_id is null and team is null and title is null and worker_role is null));

alter table public.corrective_incident drop column zone_id;
alter table public.preventive_task_plan drop column zone_id;

create view maintenance_api.preventive_task_plan with (security_invoker = true) as
  select id, task_definition_id, facility_id, campaign_name, is_active
  from public.preventive_task_plan;
create view maintenance_api.preventive_task_definition with (security_invoker = true) as
  select id, title, instructions, category, required_job_role, required_skill_id,
    checklist, is_active, duration_minutes, record_kind
  from uni360_data.maintenance_template
  where record_kind = 'preventive_task_definition'
  with local check option;

revoke all on maintenance_api.preventive_task_plan, maintenance_api.preventive_task_definition
  from public, anon, authenticated, service_role;
grant select, insert on maintenance_api.preventive_task_plan, maintenance_api.preventive_task_definition
  to authenticated;
grant select, insert, update, delete on maintenance_api.preventive_task_plan, maintenance_api.preventive_task_definition
  to service_role;
grant update (campaign_name, is_active) on maintenance_api.preventive_task_plan to authenticated;
grant update (title, instructions, category, required_job_role, required_skill_id, checklist, is_active, duration_minutes)
  on maintenance_api.preventive_task_definition to authenticated;

-- PostgREST uses these computed relationships to embed plans and templates.
create function maintenance_api.preventive_task_definition(plan maintenance_api.preventive_task_plan)
returns setof maintenance_api.preventive_task_definition
language sql stable rows 1 set search_path = '' as $$
  select t.* from maintenance_api.preventive_task_definition t where t.id = plan.task_definition_id;
$$;
create function maintenance_api.preventive_schedule(plan maintenance_api.preventive_task_plan)
returns setof maintenance_api.preventive_schedule
language sql stable set search_path = '' as $$
  select s.* from maintenance_api.preventive_schedule s where s.plan_id = plan.id;
$$;
create function maintenance_api.preventive_task_plan(work maintenance_api.preventive_work_order)
returns setof maintenance_api.preventive_task_plan
language sql stable rows 1 set search_path = '' as $$
  select p.* from maintenance_api.preventive_task_plan p where p.id = work.plan_id;
$$;
revoke all on function maintenance_api.preventive_task_definition(maintenance_api.preventive_task_plan),
  maintenance_api.preventive_schedule(maintenance_api.preventive_task_plan),
  maintenance_api.preventive_task_plan(maintenance_api.preventive_work_order) from public, anon, authenticated;
grant execute on function maintenance_api.preventive_task_definition(maintenance_api.preventive_task_plan),
  maintenance_api.preventive_schedule(maintenance_api.preventive_task_plan),
  maintenance_api.preventive_task_plan(maintenance_api.preventive_work_order) to authenticated, service_role;

create trigger preventive_validate_plan_template
  before insert or update of task_definition_id on public.preventive_task_plan
  for each row execute function uni360_private.preventive_validate_plan_template();

-- Install the same scheduling and reporting workflows with the campus-wide admin gate.
-- Older daily scheduling RPCs still accept their retired zone argument.

CREATE OR REPLACE FUNCTION uni360_private.preventive_facility_tree()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 1);
  if exists (
    with recursive ancestors(id, parent_id) as (
      select id, parent_id from public.preventive_facility where id = new.parent_id
      union
      select f.id, f.parent_id from public.preventive_facility f join ancestors a on f.id = a.parent_id
    )
    select 1 from ancestors where id = new.id
  ) then
    raise exception 'A facility cannot be its own ancestor.' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_preventive_facility_schedule(target_facility uuid, target_template uuid, repeat_frequency text, first_date date, last_date date, times time without time zone[], replaced_schedule uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  target_plan uuid;
  previous public.preventive_schedule%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if not uni360_private.preventive_facility_active(target_facility) then
    raise exception 'Choose an active facility.' using errcode = '23514';
  end if;
  if not exists (
    select 1 from maintenance_api.preventive_task_definition
    where id = target_template and is_active
  ) then
    raise exception 'Choose an active task template.' using errcode = '23514';
  end if;
  if repeat_frequency is null or repeat_frequency not in ('daily', 'weekly', 'monthly')
     or first_date is null or last_date < first_date then
    raise exception 'Choose a frequency and valid start and end dates.' using errcode = '23514';
  end if;
  if coalesce(cardinality(times), 0) = 0
     or exists (select 1 from unnest(times) as slot(value) where value is null)
     or cardinality(times) <> (select count(distinct value) from unnest(times) as slot(value)) then
    raise exception 'Enter at least one time. Each time must be different.' using errcode = '23514';
  end if;
  if replaced_schedule is not null and cardinality(times) <> 1 then
    raise exception 'Edit one schedule time at a time.' using errcode = '23514';
  end if;

  insert into public.preventive_task_plan (facility_id, task_definition_id)
  values (target_facility, target_template)
  on conflict (facility_id, task_definition_id) do nothing;

  select id into strict target_plan from public.preventive_task_plan
  where facility_id = target_facility and task_definition_id = target_template for update;
  update public.preventive_task_plan set is_active = true where id = target_plan and not is_active;

  if replaced_schedule is not null then
    select * into previous from public.preventive_schedule
      where id = replaced_schedule and plan_id = target_plan and is_active for update;
    if not found then
      raise exception 'This schedule has changed. Reopen it and try again.' using errcode = '23514';
    end if;
    if exists (
      select 1 from public.preventive_schedule
      where plan_id = target_plan and is_active and id <> previous.id
        and frequency = repeat_frequency and starts_on = first_date and local_time = times[1]
    ) then
      raise exception 'This frequency, start date and time already exist.' using errcode = '23514';
    end if;
    if previous.frequency <> repeat_frequency or previous.starts_on <> first_date or previous.local_time <> times[1] then
      update public.preventive_schedule set is_active = false where id = previous.id;
    end if;
  end if;

  insert into public.preventive_schedule (plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, fixed_monthly_interval, checklist_override)
  select target_plan, repeat_frequency, first_date, last_date, slot.value, previous.duration_minutes,
    repeat_frequency = 'monthly' and coalesce(previous.fixed_monthly_interval, false), previous.checklist_override from unnest(times) as slot(value)
  on conflict (plan_id, frequency, starts_on, local_time) do update
    set is_active = true, ends_on = excluded.ends_on,
        duration_minutes = coalesce(excluded.duration_minutes, preventive_schedule.duration_minutes),
        fixed_monthly_interval = case when replaced_schedule is null
          then preventive_schedule.fixed_monthly_interval else excluded.fixed_monthly_interval end,
        checklist_override = case when replaced_schedule is null
          then preventive_schedule.checklist_override else previous.checklist_override end
    where not preventive_schedule.is_active or preventive_schedule.id = replaced_schedule;
  return target_plan;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.assign_preventive_day(work_date date, target_zone uuid, requested jsonb, earlier jsonb, prior_load jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  opens timestamptz := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  closes timestamptz := (work_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  occupied jsonb;
  draft jsonb := '[]'::jsonb;
  item record;
  choice record;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if work_date is null or not isfinite(work_date) then
    raise exception 'Choose a valid date.' using errcode = '23514';
  end if;

  -- Existing orders count towards worker capacity.
  select coalesce(jsonb_agg(jsonb_build_object(
    'worker', o.worker_id, 'starts', o.scheduled_for, 'ends', o.due_at,
    'minutes', coalesce(c.actual_minutes, ceil(extract(epoch from
      (least(o.due_at, closes) - greatest(o.scheduled_for, opens))) / 60)::integer),
    'completed', c.work_order_id is not null, 'proposed', false
  )), '[]'::jsonb) into occupied
  from public.preventive_work_order o
  left join maintenance_api.preventive_work_completion c on c.work_order_id = o.id
  where o.worker_id is not null and o.cancelled_at is null and o.scheduled_for < closes and o.due_at > opens;

  -- Hold the same reservation window checked by the work-order write guard.
  -- Corrective reservations affect start times, while booked/worked minutes
  -- remain the Preventive report totals.
  occupied := occupied || (
    select coalesce(jsonb_agg(jsonb_build_object(
      'worker', i.worker_id, 'starts', i.due_at - interval '1 hour', 'ends', i.due_at,
      'minutes', 0, 'completed', false, 'proposed', false
    )), '[]'::jsonb)
    from public.corrective_incident i
    where i.worker_id is not null and i.status in ('assigned','acknowledged','checked_in','in_progress')
      and i.due_at > greatest(now(), opens) and i.due_at - interval '1 hour' < closes
  );

  for item in
    with occurrences as (
      select distinct on (p.id, s.local_time) p.id as plan_id, s.id as schedule_id,
        d.title, d.required_job_role, d.required_skill_id, coalesce(s.duration_minutes, d.duration_minutes) as duration_minutes, d.id as template_id,
        f.name as facility, f.id as facility_id,
        ((work_date + s.local_time) at time zone 'Asia/Kuala_Lumpur') as occurrence
      from public.preventive_schedule s
      join public.preventive_task_plan p on p.id = s.plan_id
      join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
      join public.preventive_facility f on f.id = p.facility_id
      where requested is null and p.is_active and s.is_active and d.is_active
        and uni360_private.preventive_facility_active(f.id)
        and work_date >= s.starts_on and (s.ends_on is null or work_date <= s.ends_on)
        and (s.frequency = 'daily'
          or (s.frequency = 'weekly' and extract(isodow from work_date) = extract(isodow from s.starts_on))
          or (s.frequency = 'monthly' and case when s.fixed_monthly_interval then mod(work_date - s.starts_on, 30) = 0
            else extract(day from work_date) = extract(day from s.starts_on) end))
        and (not (d.category = 'Toilet Cleaning' or (d.category = 'Cleaning' and d.title = 'Toilet Cleaning'))
          or (f.facility_type = 'room' and f.metadata->>'room_type' = 'toilet'))
      order by p.id, s.local_time, s.starts_on desc, s.id
    ), windows as (
      select o.*, least(o.fixed_end, lead(o.occurrence, 1, closes) over (
        partition by o.facility_id, o.template_id order by o.occurrence)) as cutoff
      from (
        select occurrences.*, null::timestamptz as fixed_end from occurrences
        union all
        select r.* from jsonb_to_recordset(coalesce(requested, '[]'::jsonb)) as r(
          plan_id uuid, schedule_id uuid, title text, required_job_role text, required_skill_id uuid,
          duration_minutes integer, template_id uuid, facility text, facility_id uuid, occurrence timestamptz, fixed_end timestamptz
        )
      ) o
    )
    select w.*, existing.id as existing_id
    from windows w left join public.preventive_work_order existing
      on existing.plan_id = w.plan_id and existing.occurrence_at = w.occurrence
    where existing.id is null or (existing.worker_id is null and existing.cancelled_at is null)
    order by w.occurrence, w.cutoff, w.duration_minutes desc, w.facility, w.facility_id, w.schedule_id
  loop
    with busy as (
      select * from jsonb_to_recordset(occupied)
        as b(worker uuid, starts timestamptz, ends timestamptz, minutes integer, completed boolean, proposed boolean)
    ), earlier_totals as (
      select worker_id, sum(duration_minutes) as minutes
      from jsonb_to_recordset(earlier) as e(worker_id uuid, duration_minutes integer)
      group by worker_id
    ), candidates as (
      select w.worker_id, a.full_name, a.employee_id, w.current_workload, w.daily_work_limit_minutes,
        coalesce(t.minutes, 0) as booked, coalesce(t.worked, 0) as worked,
        coalesce((prior_load->>w.worker_id::text)::bigint, 0) + coalesce(e.minutes, 0)
          + coalesce(t.added, 0) as range_load,
        slot.starts, slot.starts + make_interval(mins => item.duration_minutes) as ends
      from public.worker_profile w join public.account a on a.user_id = w.worker_id
      left join earlier_totals e on e.worker_id = w.worker_id
      cross join lateral (
        select sum(b.minutes) as minutes, sum(b.minutes) filter (where b.completed) as worked, sum(b.minutes) filter (where b.proposed) as added
        from busy b where b.worker = w.worker_id
      ) t
      cross join lateral (
        select min(start_time) as starts
        from maintenance_api.worker_availability v
        cross join lateral (
          select greatest(v.shift_start, item.occurrence) as start_time
          union
          select opens + interval '13 hours'
          where opens + interval '13 hours' >= greatest(v.shift_start, item.occurrence)
          union
          select b.ends from busy b where b.worker = w.worker_id and b.ends >= greatest(v.shift_start, item.occurrence)
          union
          select u.shift_end from maintenance_api.worker_availability u
            where u.worker_id = w.worker_id and lower(btrim(u.availability_status)) = 'unavailable'
              and u.shift_end >= greatest(v.shift_start, item.occurrence) and u.shift_end < v.shift_end
        ) options
        where v.worker_id = w.worker_id and lower(btrim(v.availability_status)) = 'available'
          and lower(btrim(v.leave_status)) in ('none', 'rejected')
          and start_time + make_interval(mins => item.duration_minutes) <= least(v.shift_end, item.cutoff)
          and not uni360_private.preventive_overlaps_lunch(
            start_time, start_time + make_interval(mins => item.duration_minutes))
          and not exists (
            select 1 from busy b where b.worker = w.worker_id and b.starts < start_time + make_interval(mins => item.duration_minutes)
              and b.ends > start_time
          )
          and not exists (
            select 1 from maintenance_api.worker_availability u
            where u.worker_id = w.worker_id and lower(btrim(u.availability_status)) = 'unavailable'
              and u.shift_start < start_time + make_interval(mins => item.duration_minutes) and u.shift_end > start_time
          )
      ) slot
      where a.is_active and a.role = 'worker' and lower(btrim(w.employment_status)) = 'active'
        and (item.required_job_role is null or lower(btrim(w.job_role)) = lower(btrim(item.required_job_role)))
        and (item.required_skill_id is null or exists (
          select 1 from maintenance_api.worker_skill ws where ws.worker_id = w.worker_id and ws.skill_id = item.required_skill_id
        ))
        and slot.starts is not null
        and coalesce(t.minutes, 0) + item.duration_minutes <= w.daily_work_limit_minutes
        and not exists (
          select 1 from maintenance_api.worker_availability leave_record
          where leave_record.worker_id = w.worker_id and lower(btrim(leave_record.leave_status)) = 'approved'
            and leave_record.shift_start < closes and leave_record.shift_end > opens
        )
    )
    select * into choice from candidates
    order by case when requested is null then booked else range_load end, booked,
      current_workload, starts, employee_id, worker_id limit 1;

    draft := draft || jsonb_build_array(jsonb_build_object(
      'schedule_id', item.schedule_id, 'plan_id', item.plan_id, 'existing_id', item.existing_id,
      'title', item.title, 'facility', item.facility, 'facility_id', item.facility_id, 'occurrence', item.occurrence, 'duration_minutes', item.duration_minutes,
      'worker_id', choice.worker_id, 'worker_name', choice.full_name, 'employee_id', choice.employee_id,
      'starts', choice.starts, 'ends', choice.ends, 'worked_minutes', choice.worked,
      'booked_before', choice.booked, 'work_limit', choice.daily_work_limit_minutes
    ));
    if choice.worker_id is not null then
      occupied := occupied || jsonb_build_array(jsonb_build_object(
        'worker', choice.worker_id, 'starts', choice.starts, 'ends', choice.ends,
        'minutes', item.duration_minutes, 'completed', false, 'proposed', true
      ));
    end if;
  end loop;
  return draft;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.auto_schedule_range(target_facilities uuid[], target_template uuid, repeat_frequency text, first_date date, last_date date, times time without time zone[], work_minutes integer, reviewed jsonb, facility_checklist text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  definition maintenance_api.preventive_task_definition%rowtype;
  locations jsonb;
  occupied jsonb;
  slots jsonb;
  draft jsonb := '[]'::jsonb;
  date_cursor date;
  starts timestamptz;
  ends timestamptz;
  item record;
  schedule uuid;
  approved integer := 0;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or last_date < first_date or repeat_frequency is null or repeat_frequency not in ('daily', 'weekly', 'monthly')
    or work_minutes is null or work_minutes not between 1 and 720 then
    raise exception 'Enter valid start and end dates, a repeat frequency and a duration.' using errcode = '23514';
  end if;
  if repeat_frequency = 'weekly' and (last_date - first_date < 7 or mod(last_date - first_date, 7) <> 0) then
    raise exception 'Choose an end date 7 days or a multiple of 7 days after the start date.' using errcode = '23514';
  end if;
  if repeat_frequency = 'monthly' and (last_date - first_date < 30 or mod(last_date - first_date, 30) <> 0) then
    raise exception 'Choose an end date 30 days or a multiple of 30 days after the start date.' using errcode = '23514';
  end if;
  if coalesce(cardinality(times), 0) = 0
    or cardinality(times) <> (select count(distinct t) from unnest(times) as slots(t))
    or exists (select 1 from unnest(times) as slots(t) where t >= time '24:00') then
    raise exception 'Enter at least one distinct start time.' using errcode = '23514';
  end if;
  if coalesce(cardinality(target_facilities), 0) = 0
    or cardinality(target_facilities) <> (select count(distinct f) from unnest(target_facilities) as choices(f)) then
    raise exception 'Choose at least one location.' using errcode = '23514';
  end if;
  if facility_checklist is not null and
    (cardinality(target_facilities) <> 1 or not uni360_private.valid_facility_schedule_checklist(facility_checklist)) then
    raise exception 'A custom checklist requires one facility and nonblank tasks.' using errcode = '23514';
  end if;
  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;

  select * into definition from maintenance_api.preventive_task_definition
  where id = target_template and is_active;
  if not found then raise exception 'Choose an active task template.' using errcode = '23514'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'facility_id', f.id, 'facility', f.name, 'plan_id', p.id
  )), '[]'::jsonb) into locations
  from public.preventive_facility f
  left join public.preventive_task_plan p on p.facility_id = f.id and p.task_definition_id = target_template
  where f.id = any(target_facilities)
    and uni360_private.preventive_facility_active(f.id)
    and (not (definition.category = 'Toilet Cleaning' or (definition.category = 'Cleaning' and definition.title = 'Toilet Cleaning'))
      or (f.facility_type = 'room' and f.metadata->>'room_type' = 'toilet'));
  if jsonb_array_length(locations) <> cardinality(target_facilities) then
    raise exception 'Select active locations you manage that match the task template.' using errcode = '23514';
  end if;

  starts := first_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  ends := (last_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  select coalesce(jsonb_object_agg(total.worker_id, total.minutes), '{}'::jsonb) into occupied
  from (
    select o.worker_id, sum(coalesce(c.actual_minutes, ceil(extract(epoch from
      (least(o.due_at, ends) - greatest(o.scheduled_for, starts))) / 60)::integer)) as minutes
    from public.preventive_work_order o
    left join maintenance_api.preventive_work_completion c on c.work_order_id = o.id
    where o.worker_id is not null and o.cancelled_at is null and o.scheduled_for < ends and o.due_at > starts
    group by o.worker_id
  ) total;

  for date_cursor in select first_date + i from generate_series(0, last_date - first_date) as dates(i)
    where true
      and (repeat_frequency = 'daily'
        or (repeat_frequency = 'weekly' and mod(i, 7) = 0)
        or (repeat_frequency = 'monthly' and mod(i, 30) = 0))
    order by i
  loop
    select jsonb_agg(location || jsonb_build_object(
      'title', definition.title, 'required_job_role', definition.required_job_role,
      'required_skill_id', definition.required_skill_id, 'duration_minutes', work_minutes,
      'template_id', definition.id, 'occurrence', (date_cursor + t) at time zone 'Asia/Kuala_Lumpur'
    )) into slots
    from jsonb_array_elements(locations) as x(location) cross join unnest(times) as y(t);
    draft := draft || uni360_private.assign_preventive_day(date_cursor, null, slots, draft, occupied);
  end loop;
  if reviewed is null then return draft; end if;
  if reviewed is distinct from draft then
    raise exception 'The draft changed. Run Auto Schedule again and review the updated assignments.' using errcode = '23514';
  end if;
  if not exists (select 1 from jsonb_array_elements(draft) as rows(row) where row->>'worker_id' is not null) then
    return to_jsonb(0);
  end if;

  perform public.save_preventive_template_schedule(target_facilities, target_template, repeat_frequency, first_date, last_date, times);
  update public.preventive_schedule s set duration_minutes = work_minutes, ends_on = last_date,
    fixed_monthly_interval = (repeat_frequency = 'monthly'),
    checklist_override = coalesce(facility_checklist, s.checklist_override)
  from public.preventive_task_plan p
  where p.id = s.plan_id and p.facility_id = any(target_facilities) and p.task_definition_id = target_template
    and s.frequency = repeat_frequency and s.starts_on = first_date and s.local_time = any(times);

  for item in select * from jsonb_to_recordset(draft) as rows(
    facility_id uuid, worker_id uuid, existing_id uuid, occurrence timestamptz, starts timestamptz, ends timestamptz
  ) where worker_id is not null loop
    select s.id into strict schedule from public.preventive_schedule s join public.preventive_task_plan p on p.id = s.plan_id
    where p.facility_id = item.facility_id and p.task_definition_id = target_template and s.frequency = repeat_frequency
      and s.starts_on = first_date and s.local_time = (item.occurrence at time zone 'Asia/Kuala_Lumpur')::time;
    if item.existing_id is null then
      insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at)
      values (schedule, item.worker_id, item.occurrence, item.starts, item.ends);
    else
      update public.preventive_work_order set schedule_id = schedule, worker_id = item.worker_id,
        scheduled_for = item.starts, due_at = item.ends,
        checklist = case when facility_checklist is not null and status = 'assigned' and started_at is null
          then facility_checklist else checklist end,
        checked_items = case when facility_checklist is not null and status = 'assigned' and started_at is null
          then '{}'::integer[] else checked_items end
      where id = item.existing_id and worker_id is null and cancelled_at is null;
      if not found then raise exception 'An assignment changed. Generate a new draft.' using errcode = '23514'; end if;
    end if;
    approved := approved + 1;
  end loop;
  return to_jsonb(approved);
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.manage_security_patrol_plan(target_plan uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select public.can_manage_workforce()
    and exists (
      select 1 from public.preventive_task_plan p
      where p.id = target_plan and p.facility_id is null
        and p.campaign_name = 'Security Patrol route'
    )
    and exists (
      select 1 from maintenance_api.preventive_campaign_target t
      where t.plan_id = target_plan
    );
$function$;

CREATE OR REPLACE FUNCTION uni360_private.review_security_patrol_route(target_facilities uuid[], target_template uuid, first_date date, last_date date, reviewed jsonb, verified jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    and (lower(btrim(d.category)) = 'security patrol' or lower(btrim(d.title)) = 'security patrol');
  if not found then
    raise exception 'Choose an active Security Patrol template you manage.' using errcode = '23514';
  end if;

  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;
  if (select count(*) from public.preventive_facility f
      where f.id = any(facilities) and uni360_private.preventive_facility_active(f.id))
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
$function$;

CREATE OR REPLACE FUNCTION uni360_private.review_work_submission(target_order uuid, approve boolean, feedback text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  order_row public.preventive_work_order%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  select o.* into order_row from public.preventive_work_order o
  join public.preventive_task_plan p on p.id = o.plan_id
  where o.id = target_order and o.cancelled_at is null
    and (p.facility_id is not null or uni360_private.preventive_super_admin()
      or uni360_private.manage_security_patrol_plan(p.id))
  for update of o;
  if not found then
    raise exception 'This work order is outside your scope or is unavailable.' using errcode = '42501';
  end if;
  if order_row.status = 'completed' and approve then return 'completed'; end if;
  if order_row.status <> 'submitted' or approve is null then
    raise exception 'Refresh the queue. This work order is no longer awaiting review.' using errcode = '23514';
  end if;
  if approve then
    insert into maintenance_api.preventive_work_completion(work_order_id, worker_id, notes, photo_path)
    values (target_order, order_row.worker_id, order_row.worker_notes, (
      select path from maintenance_api.preventive_work_evidence where work_order_id = target_order order by created_at, path limit 1
    ));
    return 'completed';
  end if;
  if nullif(btrim(feedback), '') is null then
    raise exception 'Enter feedback so the worker knows what to fix.' using errcode = '23514';
  end if;
  update public.preventive_work_order set status = 'in_progress', submitted_at = null, review_note = btrim(feedback)
  where id = target_order;
  return 'in_progress';
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_access(target uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select uni360_private.corrective_active() and exists (
    select 1 from public.corrective_incident i where i.id = target and (
      i.worker_id = auth.uid() or i.reporter_id = auth.uid()
      or (select public.can_manage_workforce())
    )
  );
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_admin(target uuid, command text, payload jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  item public.corrective_incident%rowtype;
  note text := left(btrim(coalesce(payload->>'note','')), 2000);
  chosen uuid := (payload->>'worker_id')::uuid;
  order_id uuid := (payload->>'order_id')::uuid;
  new_start timestamptz := (payload->>'new_start')::timestamptz;
  order_row public.preventive_work_order%rowtype;
  new_end timestamptz;
  notify_group text := coalesce(payload->>'notify_group', 'both');
  selected_category text := payload->>'category';
  category_row maintenance_api.corrective_category%rowtype;
  primary_case public.corrective_incident%rowtype;
  result text;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or not public.can_manage_workforce() then
    raise exception 'This incident is unavailable or you cannot manage it.' using errcode = '42501';
  end if;
  if command in ('archive','restore') then
    if item.status not in ('resolved','rejected','dismissed') then
      raise exception 'Only closed cases can be archived or restored.';
    end if;
    if (command = 'archive') = (item.archived_at is not null) then return item.status; end if;
    if note = '' then raise exception 'Enter a reason for this archive decision.'; end if;
    update public.corrective_incident set archived_at = case when command = 'archive' then now() end,
      updated_at = now() where id = target;
    perform uni360_private.corrective_log(target,
      case when command = 'archive' then 'Case archived' else 'Case restored from archive' end, note);
    return item.status;
  end if;
  if command in ('dispatch','assign','escalate','external','dismiss','requirements','mark_deferrable','postpone')
    and item.status not in ('reported','needs_info','inspection','approved','escalated','assigned','acknowledged','checked_in','external','rework') then
    raise exception 'The current incident status does not allow this action.';
  end if;
  if command in ('review_approve','request_information','inspect','merge') then
    if item.status not in ('reported','needs_info','inspection','approved') then
      raise exception 'Only cases awaiting assignment can be reviewed or merged.';
    end if;
    if command = 'review_approve' then
      select * into category_row from maintenance_api.corrective_category
        where name = coalesce(selected_category, item.category) and active;
      if not found then raise exception 'Select an active category before approval.'; end if;
      update public.corrective_incident set status = 'approved', approved_at = now(),
        category = category_row.name, urgency = coalesce(payload->>'urgency', urgency),
        target_at = now() + case coalesce(payload->>'urgency', urgency)
          when 'Critical' then interval '1 hour' when 'High' then interval '4 hours'
          when 'Medium' then interval '1 day' else interval '3 days' end,
        required_role = case when category_row.name = item.category then required_role else category_row.worker_role end,
        required_skill_id = case when category_row.name = item.category then required_skill_id end,
        updated_at = now() where id = target;
      perform uni360_private.corrective_log(target, 'Report approved',
        concat_ws(' · ', category_row.name, coalesce(payload->>'urgency', item.urgency), nullif(note,'')));
      return 'approved';
    end if;
    if note = '' then raise exception 'Enter a reason for this review decision.'; end if;
    if command = 'merge' then
      select * into primary_case from public.corrective_incident
      where id = (payload->>'primary_id')::uuid and id <> target and facility_id = item.facility_id
        and status not in ('merged','resolved','rejected','dismissed') for update;
      if not found or exists (select 1 from public.corrective_incident where merged_into = target) then
        raise exception 'Select an unresolved case at the same facility and keep any existing primary case.';
      end if;
      update public.corrective_incident set status = 'merged', merged_into = primary_case.id,
        linked_reference = primary_case.reference, linked_status = primary_case.status, updated_at = now() where id = target;
      perform uni360_private.corrective_log(target, 'Report merged', note);
      perform uni360_private.corrective_log(primary_case.id, 'Duplicate report linked', 'Report CM-' || item.reference);
      return 'merged';
    end if;
    result := case when command = 'inspect' then 'inspection' else 'needs_info' end;
    update public.corrective_incident set status = result, approved_at = null, updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, case when command = 'inspect' then 'Inspection requested'
      else 'More information requested' end, note);
    return result;
  elsif command = 'requirements' then
    if item.status not in ('reported','approved','escalated','external') then
      raise exception 'Escalate the incident before changing the requirements of an assigned job.';
    end if;
    update public.corrective_incident set required_role = nullif(lower(btrim(payload->>'role')), ''),
      required_skill_id = (payload->>'skill_id')::uuid,
      urgency = coalesce(payload->>'urgency', urgency), updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Assignment requirements updated', note);
    return item.status;
  elsif command in ('dispatch','assign') then
    if item.approved_at is null then raise exception 'Approve this report before assigning work.'; end if;
    if command = 'assign' and chosen is null then raise exception 'Select a worker.'; end if;
    perform uni360_private.corrective_log(target, 'Verified by administrator', note);
    return uni360_private.corrective_dispatch(target, chosen, note);
  elsif command in ('mark_deferrable','postpone') then
    if note = '' then raise exception 'Enter a reason for changing preventive work.'; end if;
    select * into order_row from public.preventive_work_order o where o.id = order_id
      and o.status = 'assigned' and o.cancelled_at is null
      and o.id::text in (select value->>'id' from jsonb_array_elements(uni360_private.corrective_admin_options(target)->'preventive'))
      for update;
    if not found then raise exception 'This preventive order is unavailable or has started.'; end if;
    if command = 'mark_deferrable' then
      insert into maintenance_api.corrective_deferrable_order(order_id, marked_by) values (order_row.id, auth.uid()) on conflict do nothing;
      perform uni360_private.corrective_log(target, 'Preventive order marked lower priority', order_row.title || ' · ' || note);
      return item.status;
    end if;
    if not exists (select 1 from maintenance_api.corrective_deferrable_order p where p.order_id = order_row.id) then
      raise exception 'Only work explicitly marked lower priority can be postponed.';
    end if;
    new_end := new_start + (order_row.due_at - order_row.scheduled_for);
    if new_start is null or new_start < greatest(order_row.scheduled_for, now() + interval '1 hour')
      or exists (select 1 from public.preventive_work_order o where o.worker_id = order_row.worker_id
        and o.id <> order_id and o.cancelled_at is null and o.status in ('assigned','in_progress')
        and o.scheduled_for < new_end and o.due_at > new_start)
      or not exists (select 1 from maintenance_api.worker_availability v where v.worker_id = order_row.worker_id
        and lower(btrim(v.availability_status)) = 'available' and lower(btrim(v.leave_status)) in ('none','rejected')
        and v.shift_start <= new_start and v.shift_end >= new_end)
      or exists (select 1 from maintenance_api.worker_availability v where v.worker_id = order_row.worker_id
        and (lower(btrim(v.availability_status)) = 'unavailable' or lower(btrim(v.leave_status)) = 'approved')
        and v.shift_start < new_end and v.shift_end > new_start) then
      raise exception 'Choose a later time within the worker shift with no conflicting assignment.';
    end if;
    update public.preventive_work_order set scheduled_for = new_start, due_at = new_end where id = order_id;
    perform uni360_private.corrective_log(target, 'Preventive work postponed', order_row.title || ' · ' || note);
    return item.status;
  elsif command in ('escalate','external','dismiss') then
    if note = '' then raise exception 'Enter a reason.'; end if;
    if notify_group not in ('both','administrators','zone','supervisors') then raise exception 'Select a notification group.'; end if;
    result := case command when 'escalate' then 'escalated' when 'external' then 'external' else 'dismissed' end;
    update public.corrective_incident set status = result, worker_id = null, worker_name = null,
      attempt = attempt + (status = 'checked_in')::integer,
      due_at = null, urgency = coalesce(payload->>'urgency', urgency), updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, case command when 'escalate' then 'Escalated'
      when 'external' then 'External assistance required' else 'Report dismissed' end,
      case when command = 'escalate' then concat_ws(' · ', note,
        'Urgency ' || coalesce(payload->>'urgency', item.urgency),
        case
           when notify_group in ('administrators', 'zone') then 'Administrators notified'
          when notify_group = 'supervisors' then 'Super administrators notified'
          else 'All administrators notified' end)
      else note end, notify_group);
    if item.worker_id is not null then
      insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
      values (item.worker_id, target, 'Assignment withdrawn', item.title);
    end if;
  elsif command in ('approve','rework','reject') and item.status = 'submitted' then
    if note = '' then raise exception 'Enter review remarks.'; end if;
    result := case command when 'approve' then 'resolved' when 'rework' then 'rework' else 'rejected' end;
    update public.corrective_incident set status = result, attempt = attempt + (command = 'rework')::integer,
      resolved_at = case when command = 'approve' then now() end, updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, case command when 'approve' then 'Work approved'
      when 'rework' then 'Rework requested' else 'Evidence rejected' end, note);
  else
    raise exception 'The current incident status does not allow this action.';
  end if;
  return result;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_admin_options(target uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare incident public.corrective_incident%rowtype;
begin
  select * into incident from public.corrective_incident where id = target;
  if not found or not public.can_manage_workforce() then
    raise exception 'This incident is unavailable or you cannot manage it.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'triage', incident.triage || jsonb_build_object(
      'review_required', coalesce((incident.triage->>'confidence')::numeric,0) < 60
        or coalesce(incident.triage->>'evidence_quality','unchecked') <> 'clear',
      'evidence_quality', coalesce(incident.triage->>'evidence_quality',
        case when incident.report_photo is null then 'missing' else 'unchecked' end)),
    'team', (select team from maintenance_api.corrective_category where name = incident.category),
    'duplicates', coalesce((
      select jsonb_agg(to_jsonb(matches) order by matches.similarity desc, matches.reference desc)
      from (
        select i.id, i.reference, i.title, i.status, i.category, i.created_at,
          greatest(round(100 * compared.score), coalesce(visual.score, 0)) similarity,
          round(100 * compared.score) text_similarity, visual.score photo_similarity
        from public.corrective_incident i
        cross join lateral (select uni360_private.corrective_similarity(
          uni360_private.corrective_terms(i.title || ' ' || i.description),
          uni360_private.corrective_terms(incident.title || ' ' || incident.description)
        ) score) compared
        cross join lateral (select case
          when i.triage->>'photo_fingerprint' ~ '^[0-9a-f]{16}$'
            and incident.triage->>'photo_fingerprint' ~ '^[0-9a-f]{16}$'
          then round(100 * (64 - bit_count(
            ('x' || (i.triage->>'photo_fingerprint'))::bit(64)
            # ('x' || (incident.triage->>'photo_fingerprint'))::bit(64)
          ))::numeric / 64) end score) visual
        where i.id <> target and i.facility_id = incident.facility_id
          and i.status not in ('resolved','rejected','dismissed','merged')
          and (compared.score >= .15 or visual.score >= 90 or (i.category = incident.category and compared.score > 0))
        order by similarity desc, i.created_at desc limit 5
      ) matches
    ), '[]'::jsonb),
    'candidates', coalesce((select jsonb_agg(to_jsonb(c)) from uni360_private.corrective_candidates(target) c), '[]'::jsonb),
    'preventive', coalesce((
      select jsonb_agg(jsonb_build_object('id', o.id, 'plan_id', o.plan_id, 'title', o.title,
        'start', o.scheduled_for, 'worker', a.full_name, 'deferrable', p.order_id is not null) order by o.scheduled_for)
      from public.preventive_work_order o join public.account a on a.user_id = o.worker_id
      left join maintenance_api.corrective_deferrable_order p on p.order_id = o.id
      where incident.urgency in ('High','Critical') and o.status = 'assigned' and o.cancelled_at is null
        and o.scheduled_for < now() + interval '1 hour' and o.due_at > now()
        and exists (select 1 from uni360_private.corrective_candidates(target, true) c where c.worker_id = o.worker_id)
        and exists (select 1 from maintenance_api.preventive_work_order_target t where t.work_order_id = o.id)
    ), '[]'::jsonb)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_catalog()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with recursive locations(id, parent_id, label) as (
    select f.id, f.parent_id, f.name::text label
    from public.preventive_facility f where f.parent_id is null and f.is_active
    union all
    select f.id, f.parent_id, l.label || ' / ' || f.name
    from public.preventive_facility f join locations l on l.id = f.parent_id
    where f.is_active
  )
  select jsonb_build_object(
    'categories', coalesce((select jsonb_agg(to_jsonb(c) order by c.name) from maintenance_api.corrective_category c
      where c.active and uni360_private.corrective_active()), '[]'::jsonb),
    'facilities', coalesce((select jsonb_agg(jsonb_build_object(
      'id', l.id, 'label', l.label, 'zone', 'Campus', 'can_manage', (select public.can_manage_workforce())
    ) order by l.label, l.id) from locations l
      where uni360_private.corrective_active()), '[]'::jsonb),
    'skills', coalesce((select jsonb_agg(jsonb_build_object('id', s.skill_id, 'label', s.skill_name) order by s.skill_name)
      from public.skill s where public.can_manage_workforce()), '[]'::jsonb),
    'roles', coalesce((select jsonb_agg(r.job_role order by r.job_role) from
      (select distinct lower(btrim(job_role)) job_role from public.worker_profile where job_role is not null) r
      where public.can_manage_workforce()), '[]'::jsonb)
  );
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_configure_site(target uuid, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  site maintenance_api.corrective_site%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.preventive_facility where id = target) then
    raise exception 'This facility is unavailable.' using errcode = '23514';
  end if;
  insert into maintenance_api.corrective_site (facility_id, latitude, longitude, radius_m)
  values (target, (payload->>'latitude')::double precision, (payload->>'longitude')::double precision, (payload->>'radius_m')::integer)
  on conflict (facility_id) do update set latitude = excluded.latitude, longitude = excluded.longitude,
    radius_m = excluded.radius_m,
    qr_token = case when coalesce((payload->>'rotate')::boolean, false) then excluded.qr_token
                    else corrective_site.qr_token end
  returning * into site;
  return to_jsonb(site);
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_log(target uuid, event_name text, details text DEFAULT ''::text, escalation_to text DEFAULT 'both'::text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  insert into maintenance_api.corrective_event (incident_id, actor_id, actor_name, event, note)
  select target, user_id, full_name, event_name, coalesce(details, '')
  from public.account where user_id = auth.uid() and is_active;
  insert into maintenance_api.corrective_notification (recipient_id, incident_id, title, incident_title)
  select a.user_id, i.id, event_name, i.title
  from public.corrective_incident i join public.account a on a.is_active and (
    (a.user_id = i.worker_id and event_name in ('Assigned','Reassigned','Work approved','Rework requested','Evidence rejected'))
    or (a.user_id = i.reporter_id and event_name in ('Reported','Report approved','More information requested','Inspection requested','Report merged','Assigned','Reassigned','Escalated','External assistance required','Work approved','Evidence rejected','Report dismissed','Issue reopened','Report withdrawn'))
    or (event_name in ('Reported','Pending report updated','Report withdrawn','Additional information provided','Issue reopened','Escalated','Evidence submitted','External assistance required','Worker requested assistance') and (
      (escalation_to in ('both','supervisors') and a.role = 'super_administrator')
      or (escalation_to in ('both','administrators','zone') and a.role = 'administrator')
    ))
  )
  where i.id = target;
  if event_name in ('Assigned','Reassigned','Work approved','Rework requested','Evidence rejected','Report dismissed','Issue reopened') then
    insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
    select i.reporter_id, i.id, event_name, i.title
    from public.corrective_incident i join public.account a on a.user_id = i.reporter_id and a.is_active
    where i.merged_into = target;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_report(payload jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target uuid := (payload->>'id')::uuid;
  facility uuid := (payload->>'facility_id')::uuid;
  photo text := nullif(payload->>'photo', '');
  item_category text := coalesce(payload->>'category', 'Other');
  item_urgency text := coalesce(payload->>'urgency', 'Medium');
  site_token text := nullif(btrim(payload->>'qr'), '');
  account_row public.account%rowtype;
  location_label text;
begin
  select * into account_row from public.account where user_id = auth.uid() and is_active;
  if not found then raise exception 'Sign in with an active Uni360 account.' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if exists (select 1 from public.corrective_incident where id = target and reporter_id = auth.uid()) then
    return target;
  end if;
  if site_token is not null and not exists (select 1 from maintenance_api.corrective_site s
      where s.facility_id = facility and 'uni360:' || s.qr_token::text = site_token) then
    raise exception 'This location QR is no longer valid. Scan again or select the facility manually.';
  end if;
  if not exists (select 1 from maintenance_api.corrective_category c where c.name = item_category and c.active) then
    raise exception 'Select an active report category.';
  end if;
  with recursive ancestors(id, parent_id, label) as (
    select f.id, f.parent_id, f.name from public.preventive_facility f where f.id = facility
    union all
    select p.id, p.parent_id, p.name || ' / ' || a.label
    from public.preventive_facility p join ancestors a on a.parent_id = p.id
  )
  select label into location_label from ancestors where parent_id is null;
  if location_label is null then raise exception 'Select an existing campus facility.'; end if;
  if not uni360_private.preventive_facility_active(facility) then
    raise exception 'This campus location is inactive. Select another facility.';
  end if;
  if photo is null and account_row.role not in ('administrator','super_administrator') then
    raise exception 'Attach a photograph of the fault before submitting.';
  end if;
  if photo is not null and not uni360_private.corrective_owned_photo(photo, target, 'report') then
    raise exception 'The report photograph could not be verified.';
  end if;
  insert into public.corrective_incident (
    id, facility_id, facility_name, category, title, description, location_detail, urgency,
    required_role, reporter_id, reporter_name, checklist, report_photo, location_method, triage
  ) select target, f.id, location_label, item_category, btrim(payload->>'title'),
    btrim(payload->>'description'), btrim(payload->>'location_detail'), item_urgency,
    (select worker_role from maintenance_api.corrective_category c where c.name = item_category),
    account_row.user_id, account_row.full_name,
    array['Assess the fault and secure the affected area',
          'Perform or document the corrective work',
          'Verify the outcome and record any remaining issue'], photo,
    case when site_token is null then 'manual' else 'qr' end,
    uni360_private.corrective_predict(concat_ws(' ', payload->>'title', payload->>'description'),
      item_category, item_urgency, photo is not null)
    || uni360_private.corrective_photo_diagnostics(payload->'photo_diagnostics', photo is not null)
  from public.preventive_facility f where f.id = facility;
  perform uni360_private.corrective_log(target, 'Reported');
  return target;
end;
$function$;

drop function uni360_private.assign_facility_access_scope();
drop function uni360_private.new_facility_access_zone(uuid);
drop function uni360_private.facility_access_zone(uuid);
drop function uni360_private.corrective_manage(uuid);
drop table uni360_private.facility_access_scope;
drop table public.preventive_zone;
drop function uni360_private.preventive_manage_zone(uuid);

notify pgrst, 'reload schema';

commit;
