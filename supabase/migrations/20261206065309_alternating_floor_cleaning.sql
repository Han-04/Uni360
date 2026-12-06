begin;

alter table public.preventive_schedule
  drop constraint preventive_schedule_frequency_check,
  add constraint preventive_schedule_frequency_check
    check (frequency in ('daily','every_two_days','weekly','monthly'));

-- Keep adjacent spaces together, splitting the ordered campus layout only at
-- the midpoint. Each location uses the same phase for both floor checklists.
create function uni360_private.alternating_floor_groups(facility_ids uuid[])
returns table (facility_id uuid, day_offset integer)
language sql stable security invoker set search_path = '' as $$
  select location.id, case
    when row_number() over (order by location.path collate pg_catalog."C",location.id)
      <= (count(*) over () + 1) / 2 then 0 else 1 end
  from uni360_private.active_preventive_locations(false,false) location
  where location.id = any(facility_ids);
$$;

revoke all on function uni360_private.alternating_floor_groups(uuid[]) from public, anon, authenticated;

create function uni360_private.save_alternating_floor_cleaning(
  first_date date, facility_ids uuid[], sweep_template uuid, mop_template uuid, earliest_start time
)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  sweep maintenance_api.preventive_task_definition%rowtype;
  mop maintenance_api.preventive_task_definition%rowtype;
  total integer;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if first_date is null or not isfinite(first_date)
    or first_date < (now() at time zone 'Asia/Kuala_Lumpur')::date
    or coalesce(cardinality(facility_ids),0)=0
    or earliest_start is null or earliest_start >= time '24:00'
    or extract(second from earliest_start) <> 0 then
    raise exception 'Choose a current or future start date, locations, and one earliest start time.'
      using errcode = '23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select * into sweep from maintenance_api.preventive_task_definition
    where id=sweep_template and is_active and lower(btrim(title))='sweep floor';
  select * into mop from maintenance_api.preventive_task_definition
    where id=mop_template and is_active and lower(btrim(title))='mop floor';
  if sweep.id is null or mop.id is null then
    raise exception 'Choose active Sweep floor and Mop floor templates.' using errcode = '23514';
  end if;

  if exists (
    select 1 from unnest(facility_ids) selected(id)
    left join public.preventive_facility f on f.id=selected.id
    left join uni360_private.alternating_floor_groups(facility_ids) g on g.facility_id=selected.id
    where g.facility_id is null or not coalesce(
      uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(sweep.cleaning_space_types)
      and uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(mop.cleaning_space_types),false)
  ) then
    raise exception 'Choose active spaces that support both floor checklists.' using errcode = '23514';
  end if;

  insert into public.preventive_task_plan(task_definition_id,facility_id)
  select template.id,location.id
  from (values (sweep.id),(mop.id)) template(id)
  cross join (select distinct unnest(facility_ids) as id) location
  on conflict (facility_id,task_definition_id) do update set is_active=true;

  insert into public.preventive_schedule(plan_id,frequency,starts_on,local_time,duration_minutes,checklist_override)
  select p.id,'every_two_days',first_date+g.day_offset,earliest_start,
    coalesce(prior.duration_minutes,template.duration),prior.checklist_override
  from uni360_private.alternating_floor_groups(facility_ids) g
  join public.preventive_task_plan p on p.facility_id=g.facility_id
  join (values (sweep.id,sweep.duration_minutes),(mop.id,mop.duration_minutes)) template(id,duration)
    on template.id=p.task_definition_id
  left join lateral (
    select s.duration_minutes,s.checklist_override
    from public.preventive_schedule s
    where s.plan_id=p.id and s.is_active and (s.ends_on is null or s.ends_on>=first_date)
    order by (s.frequency='every_two_days' and s.starts_on=first_date+g.day_offset
      and s.local_time=earliest_start) desc,
      (s.starts_on<=first_date) desc,(s.local_time=earliest_start) desc,s.starts_on desc,s.id
    limit 1
  ) prior on true
  on conflict (plan_id,frequency,starts_on,local_time) do update
    set ends_on=null, duration_minutes=excluded.duration_minutes,
      checklist_override=excluded.checklist_override,is_active=true;
  get diagnostics total = row_count;

  -- End replaced recurrence on the day before the cycle. Keep old schedule
  -- identifiers for work orders and leave other templates and spaces alone.
  update public.preventive_schedule s
  set ends_on=case when s.starts_on < first_date then first_date-1 else s.ends_on end,
      is_active=s.starts_on < first_date
  from public.preventive_task_plan p
  join uni360_private.alternating_floor_groups(facility_ids) g on p.facility_id=g.facility_id
  where p.id=s.plan_id
    and p.task_definition_id in (sweep.id,mop.id)
    and s.is_active and (s.ends_on is null or s.ends_on>=first_date)
    and not (s.frequency='every_two_days' and s.starts_on=first_date+g.day_offset
      and s.local_time=earliest_start);
  return total;
end;
$$;

create function public.save_alternating_floor_cleaning(
  first_date date, facility_ids uuid[], sweep_template uuid, mop_template uuid, earliest_start time
)
returns integer language sql security invoker set search_path = '' as $$
  select uni360_private.save_alternating_floor_cleaning(first_date,facility_ids,sweep_template,mop_template,earliest_start);
$$;

revoke all on function public.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time),
  uni360_private.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time) from public, anon, authenticated;
grant execute on function public.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time),
  uni360_private.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time) to authenticated;

-- Teach each existing recurrence reader to honor the same calendar cadence.
do $migration$
declare
  reader record;
  definition text;
begin
  for reader in select * from (values
    ('uni360_private.cleaning_optimizer_input(date,uuid[])','s.frequency=''daily''','work_date'),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)','s.frequency = ''daily''','work_date'),
    ('uni360_private.preventive_schedule_warnings(jsonb,uuid[],uuid,text,date,date)','s.frequency = ''daily''','d.work_date')
  ) readers(signature, daily_clause, date_expression)
  loop
    definition := pg_get_functiondef(reader.signature::regprocedure);
    if length(definition)-length(replace(definition,reader.daily_clause,''))<>length(reader.daily_clause) then
      raise exception 'Could not find one recurrence predicate in %.', reader.signature;
    end if;
    execute replace(definition,reader.daily_clause,reader.daily_clause || format(
      ' or (s.frequency = ''every_two_days'' and mod(%s - s.starts_on, 2) = 0)',reader.date_expression));
  end loop;
end;
$migration$;

notify pgrst, 'reload schema';

commit;
