-- Unified worker fixed shifts, repeating workdays, and manageable job roles catalog.
begin;

-- 1. Generalize worker_profile.fixed_shift and add fixed_workdays (Mon=1 .. Sun=64, max 5 days).
alter table public.worker_profile
  drop constraint if exists worker_profile_fixed_cleaner_shift;

alter table public.worker_profile
  drop constraint if exists worker_profile_fixed_shift_check;

alter table public.worker_profile
  add column if not exists fixed_workdays integer;

alter table public.worker_profile
  drop constraint if exists worker_profile_fixed_workdays_check;

alter table public.worker_profile
  add constraint worker_profile_fixed_shift_check check (
    fixed_shift is null
    or fixed_shift in ('morning', 'afternoon')
    or (fixed_shift = 'overnight' and lower(btrim(coalesce(job_role, ''))) = 'security guard')
  );

alter table public.worker_profile
  add constraint worker_profile_fixed_workdays_check check (
    fixed_workdays is null
    or (fixed_workdays between 1 and 127 and bit_count(fixed_workdays::bit(7)) <= 5)
  );

comment on column public.worker_profile.fixed_shift is
  'Default daily Malaysia-time shift (morning, afternoon, or overnight for security guards).';
comment on column public.worker_profile.fixed_workdays is
  'Bitmask of repeating weekly workdays (Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64; max 5 days).';

create or replace view maintenance_api.worker_profile with (security_invoker = true) as
  select * from public.worker_profile;

-- 2. Backfill existing workers:
--    a) Security guards: sync from uni360_private.fixed_patrol_roster.
update public.worker_profile w
set
  fixed_shift = case r.shift_hour
    when 0 then 'overnight'
    when 8 then 'morning'
    when 16 then 'afternoon'
    else 'morning'
  end,
  fixed_workdays = r.weekdays
from uni360_private.fixed_patrol_roster r
where r.worker_id = w.worker_id;

--    b) Existing workers who already have a fixed_shift (e.g. cleaners): default Mon-Fri (31) if workdays is null.
update public.worker_profile
set fixed_workdays = 31
where fixed_shift is not null and fixed_workdays is null;

--    c) Existing workers with null fixed_shift: split 50/50 between morning and afternoon, Mon-Fri (31).
with ranked as (
  select
    worker_id,
    case when row_number() over (order by worker_id) % 2 = 1
      then 'morning'
      else 'afternoon'
    end as assigned_shift
  from public.worker_profile
  where fixed_shift is null
)
update public.worker_profile w
set
  fixed_shift = ranked.assigned_shift,
  fixed_workdays = coalesce(w.fixed_workdays, 31)
from ranked
where w.worker_id = ranked.worker_id;

-- 3. Keep uni360_private.fixed_patrol_roster synced whenever a Security Guard profile is updated.
create or replace function uni360_private.sync_guard_patrol_roster_from_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  shift_hr integer;
  days_mask integer;
begin
  if lower(btrim(coalesce(new.job_role, ''))) = 'security guard' then
    if new.fixed_shift is not null then
      shift_hr := case new.fixed_shift
        when 'overnight' then 0
        when 'morning' then 8
        when 'afternoon' then 16
        else 8
      end;
      days_mask := coalesce(new.fixed_workdays, 31);
      insert into uni360_private.fixed_patrol_roster (worker_id, shift_hour, weekdays)
      values (new.worker_id, shift_hr, days_mask)
      on conflict (worker_id) do update
      set shift_hour = excluded.shift_hour,
          weekdays = excluded.weekdays;
    end if;
  elsif lower(btrim(coalesce(old.job_role, ''))) = 'security guard' then
    delete from uni360_private.fixed_patrol_roster where worker_id = new.worker_id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_sync_guard_patrol_roster on public.worker_profile;
create trigger trg_sync_guard_patrol_roster
after update of job_role, fixed_shift, fixed_workdays on public.worker_profile
for each row
execute function uni360_private.sync_guard_patrol_roster_from_profile();

-- Update create_guard_account_with_roster so worker_profile also stores fixed_shift & fixed_workdays.
create or replace function uni360_private.create_guard_account_with_roster(
  administrator_id uuid,
  guard_id uuid,
  employee_number text,
  guard_name text,
  guard_phone text,
  start_hour integer,
  workdays integer
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select from public.account
    where user_id = administrator_id
      and role in ('administrator', 'super_administrator')
      and is_active
  ) then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if start_hour is null or start_hour not in (0, 8, 16)
    or workdays is null or workdays not between 1 and 127 then
    raise exception 'Choose a valid shift and one to five workdays.' using errcode = '23514';
  end if;
  if bit_count(workdays::bit(7)) > 5 then
    raise exception 'A guard can work at most 35 hours per week.' using errcode = '23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  insert into public.account(user_id, employee_id, full_name, phone, role)
  values (guard_id, employee_number, guard_name, guard_phone, 'worker');

  update public.worker_profile
  set
    job_role = 'Security Guard',
    employment_status = 'active',
    fixed_shift = case start_hour
      when 0 then 'overnight'
      when 8 then 'morning'
      when 16 then 'afternoon'
      else 'morning'
    end,
    fixed_workdays = workdays
  where worker_id = guard_id;

  insert into uni360_private.fixed_patrol_roster(worker_id, shift_hour, weekdays)
  values (guard_id, start_hour, workdays)
  on conflict (worker_id) do update
  set shift_hour = excluded.shift_hour,
      weekdays = excluded.weekdays;
end;
$$;

-- 4. Update admin_planned_worker_availability to respect fixed_workdays and avoid double-counting guards.
create or replace function uni360_private.admin_planned_worker_availability(
  target_worker uuid, first_date date, end_date date
) returns table (
  availability text, shift_start timestamptz, shift_end timestamptz,
  availability_status text, leave_status text
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Workforce administrator access required.' using errcode = '42501';
  end if;
  if first_date is null or end_date is null
    or not isfinite(first_date) or not isfinite(end_date)
    or end_date - first_date not between 1 and 31 then
    raise exception 'Choose a date range of up to 31 days.' using errcode = '23514';
  end if;

  return query
  with profile as (
    select w.fixed_shift, w.fixed_workdays, r.shift_hour, r.weekdays
    from public.worker_profile w
    join public.account a on a.user_id = w.worker_id
    left join uni360_private.fixed_patrol_roster r on r.worker_id = w.worker_id
    where w.worker_id = target_worker and a.is_active and a.role = 'worker'
      and lower(btrim(w.employment_status)) = 'active'
  ), dates as (
    select first_date + offset_day as work_date
    from generate_series(0, end_date - first_date - 1) as offsets(offset_day)
    where first_date + offset_day >= (now() at time zone 'Asia/Kuala_Lumpur')::date
  ), days as (
    select d.work_date,
      d.work_date::timestamp at time zone 'Asia/Kuala_Lumpur' as starts,
      (d.work_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur' as ends,
      extract(isodow from d.work_date)::int as weekday,
      exists (
        select from maintenance_api.worker_leave_request l
        where l.worker_id = target_worker and l.status = 'approved'
          and d.work_date between l.starts_on and l.ends_on
      ) as approved_leave
    from dates d
  ), recurring as (
    select d.starts + make_interval(mins => slot.first_minute) as starts,
      d.starts + make_interval(mins => slot.last_minute) as ends
    from days d cross join profile w
    cross join lateral (
      select first_minute, last_minute from (values
        ('morning', 480, 720), ('morning', 780, 960),
        ('afternoon', 840, 1080), ('afternoon', 1140, 1320)
      ) s(shift_name, first_minute, last_minute)
      where w.shift_hour is null
        and w.fixed_shift = s.shift_name
        and (coalesce(w.fixed_workdays, 31) & (1 << (d.weekday - 1))) <> 0
      union all
      select w.shift_hour * 60, (w.shift_hour + 8) * 60
      where w.shift_hour is not null
        and (w.weekdays & (1 << (d.weekday - 1))) <> 0
      union all
      select first_minute, last_minute from (values
        (480, 720), (780, 1020)
      ) s(first_minute, last_minute)
      where w.fixed_shift is null and w.shift_hour is null and d.weekday <= 5
    ) slot
    where not d.approved_leave and not exists (
      select from maintenance_api.worker_availability v
      where v.worker_id = target_worker and v.shift_start < d.ends and v.shift_end > d.starts
    )
  )
  select 'Planned shift'::text, r.starts, r.ends, 'available'::text, 'none'::text
  from recurring r
  union all
  select 'Approved leave'::text, d.starts, d.ends, 'unavailable'::text, 'approved'::text
  from days d
  where d.approved_leave and not exists (
    select from maintenance_api.worker_availability v
    where v.worker_id = target_worker and v.shift_start < d.ends and v.shift_end > d.starts
      and lower(btrim(v.leave_status)) = 'approved'
  );
end;
$$;

-- 5. Update build_day_optimizer_snapshot to use fixed_workdays and avoid double-counting guards.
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
    -- Non-guard workers with fixed morning/afternoon shifts + repeating workdays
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
      and (coalesce(w.fixed_workdays, 31) & day_bit) <> 0
      and not exists (select 1 from uni360_private.fixed_patrol_roster r where r.worker_id = w.worker_id)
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
    -- Fallback for any worker with null fixed_shift and no patrol roster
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

-- 6. Manageable Job Roles table + RPCs.
create table if not exists public.worker_job_role (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 2 and 120),
  created_at timestamptz not null default now()
);

create unique index if not exists worker_job_role_name_lower_uidx
  on public.worker_job_role (lower(btrim(name)));

alter table public.worker_job_role enable row level security;

drop policy if exists worker_job_role_read on public.worker_job_role;
create policy worker_job_role_read on public.worker_job_role
  for select to authenticated using (true);

drop policy if exists worker_job_role_manage on public.worker_job_role;
create policy worker_job_role_manage on public.worker_job_role
  for all to authenticated
  using (public.can_manage_workforce())
  with check (public.can_manage_workforce());

-- Seed defaults and existing roles from worker_profile.
insert into public.worker_job_role (name)
select distinct on (lower(btrim(src.name))) btrim(src.name)
from (
  values ('Security Guard'), ('Cleaner')
  union all
  select job_role from public.worker_profile where nullif(btrim(job_role), '') is not null
  union all
  select required_job_role from maintenance_api.preventive_task_definition where nullif(btrim(required_job_role), '') is not null
) as src(name)
where length(btrim(src.name)) between 2 and 120
on conflict do nothing;

create or replace function public.list_worker_job_roles()
returns table (name text, worker_count bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with all_roles as (
    select lower(btrim(r.name)) as key, btrim(r.name) as label
    from public.worker_job_role r
    union
    select lower(btrim(w.job_role)) as key, min(btrim(w.job_role)) as label
    from public.worker_profile w
    where nullif(btrim(w.job_role), '') is not null
    group by lower(btrim(w.job_role))
  ),
  dedup as (
    select distinct on (key) key, label
    from all_roles
    order by key, label
  ),
  counts as (
    select lower(btrim(w.job_role)) as key, count(*)::bigint as cnt
    from public.worker_profile w
    where nullif(btrim(w.job_role), '') is not null
    group by lower(btrim(w.job_role))
  )
  select d.label as name, coalesce(c.cnt, 0)::bigint as worker_count
  from dedup d
  left join counts c on c.key = d.key
  where (select public.can_manage_workforce())
  order by d.key;
$$;

create or replace function public.add_worker_job_role(role_name text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  cleaned text := btrim(coalesce(role_name, ''));
  existing_name text;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if length(cleaned) < 2 or length(cleaned) > 120 then
    raise exception 'Job role must be between 2 and 120 characters.' using errcode = '23514';
  end if;

  select r.name into existing_name
  from public.worker_job_role r
  where lower(btrim(r.name)) = lower(cleaned)
  limit 1;

  if existing_name is not null then
    raise exception 'This job role already exists.' using errcode = '23505';
  end if;

  insert into public.worker_job_role (name) values (cleaned);
  return cleaned;
end;
$$;

create or replace function public.delete_worker_job_role(role_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cleaned text := btrim(coalesce(role_name, ''));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if cleaned = '' then
    raise exception 'Choose a job role to delete.' using errcode = '23514';
  end if;
  if exists (
    select 1 from public.worker_profile w
    where lower(btrim(coalesce(w.job_role, ''))) = lower(cleaned)
  ) then
    raise exception 'This job role is currently assigned to workers and cannot be deleted.' using errcode = '23514';
  end if;

  delete from public.worker_job_role
  where lower(btrim(name)) = lower(cleaned);
end;
$$;

create or replace function public.workforce_job_roles()
returns text[]
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(array_agg(roles.label order by roles.sort_key), array[]::text[])
  from (
    select lower(btrim(name)) as sort_key, min(btrim(name)) as label
    from (
      select r.name from public.worker_job_role r
      union all
      select w.job_role as name from maintenance_api.worker_profile w
      where nullif(btrim(w.job_role), '') is not null
    ) combined
    where (select public.can_manage_workforce())
    group by lower(btrim(name))
  ) roles;
$$;

revoke all on function
  public.list_worker_job_roles(),
  public.add_worker_job_role(text),
  public.delete_worker_job_role(text)
  from public, anon, authenticated;

grant execute on function
  public.list_worker_job_roles(),
  public.add_worker_job_role(text),
  public.delete_worker_job_role(text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
