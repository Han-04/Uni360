begin;

-- Range schedules use a fixed 30-day interval. Existing calendar-month schedules
-- and schedules created directly from Facilities retain their recurrence.
alter table public.preventive_schedule
  add column fixed_monthly_interval boolean not null default false,
  add constraint preventive_schedule_fixed_monthly_frequency
    check (not fixed_monthly_interval or frequency = 'monthly');

grant update (fixed_monthly_interval) on public.preventive_schedule to authenticated;

-- Update the existing function bodies in place to retain unrelated scheduling
-- and access rules. Each expected fragment must occur exactly once.
do $migration$
declare
  target regprocedure;
  original text;
  updated text;
  definition text;
begin
  for target, original, updated in values
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb)'::regprocedure,
      '  if coalesce(cardinality(times), 0) = 0',
      $sql$  if repeat_frequency = 'weekly' and (last_date - first_date < 7 or mod(last_date - first_date, 7) <> 0) then
    raise exception 'Choose an end date 7 days or a multiple of 7 days after the start date.' using errcode = '23514';
  end if;
  if repeat_frequency = 'monthly' and (last_date - first_date < 30 or mod(last_date - first_date, 30) <> 0) then
    raise exception 'Choose an end date 30 days or a multiple of 30 days after the start date.' using errcode = '23514';
  end if;
  if coalesce(cardinality(times), 0) = 0$sql$),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb)'::regprocedure,
      'extract(day from first_date + i) = extract(day from first_date)',
      'mod(i, 30) = 0'),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb)'::regprocedure,
      'set duration_minutes = work_minutes, ends_on = last_date',
      $sql$set duration_minutes = work_minutes, ends_on = last_date,
    fixed_monthly_interval = (repeat_frequency = 'monthly')$sql$),
    ('uni360_private.preventive_schedule_warnings(jsonb,uuid[],uuid,text,date,date)'::regprocedure,
      'extract(day from first_date + days.offset_days) = extract(day from first_date)',
      'mod(days.offset_days, 30) = 0'),
    ('uni360_private.preventive_schedule_warnings(jsonb,uuid[],uuid,text,date,date)'::regprocedure,
      'extract(day from d.work_date) = extract(day from s.starts_on)',
      $sql$case when s.fixed_monthly_interval then mod(d.work_date - s.starts_on, 30) = 0
          else extract(day from d.work_date) = extract(day from s.starts_on) end$sql$),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'extract(day from work_date) = extract(day from s.starts_on)',
      $sql$case when s.fixed_monthly_interval then mod(work_date - s.starts_on, 30) = 0
            else extract(day from work_date) = extract(day from s.starts_on) end$sql$),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::regprocedure,
      'insert into public.preventive_schedule (plan_id, frequency, starts_on, ends_on, local_time, duration_minutes)',
      'insert into public.preventive_schedule (plan_id, frequency, starts_on, ends_on, local_time, duration_minutes, fixed_monthly_interval)'),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::regprocedure,
      'slot.value, previous.duration_minutes from unnest(times)',
      $sql$slot.value, previous.duration_minutes,
    repeat_frequency = 'monthly' and coalesce(previous.fixed_monthly_interval, false) from unnest(times)$sql$),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::regprocedure,
      'duration_minutes = coalesce(excluded.duration_minutes, preventive_schedule.duration_minutes)',
      $sql$duration_minutes = coalesce(excluded.duration_minutes, preventive_schedule.duration_minutes),
        fixed_monthly_interval = case when replaced_schedule is null
          then preventive_schedule.fixed_monthly_interval else excluded.fixed_monthly_interval end$sql$)
  loop
    definition := pg_catalog.pg_get_functiondef(target);
    if length(definition) - length(replace(definition, original, '')) <> length(original) then
      raise exception 'Expected one matching scheduling rule in %.', target;
    end if;
    execute replace(definition, original, updated);
  end loop;
end;
$migration$;

commit;
