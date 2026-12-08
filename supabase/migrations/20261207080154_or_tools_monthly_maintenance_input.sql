-- Use the same worker, availability, bookings and equipment snapshot as
-- cleaning. Only the recurrence and role defaults differ for routine service.
do $migration$
declare
  source text := pg_get_functiondef('uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])'::regprocedure);
  patch record;
begin
  for patch in select * from (values
    ('FUNCTION uni360_private.cleaning_optimizer_input(work_date date, building_ids uuid[], rule_ids uuid[])',
      'FUNCTION uni360_private.maintenance_optimizer_input(work_date date, building_ids uuid[], rule_ids uuid[])'),
    ('and (rule_ids is null or s.id=any(rule_ids))','and s.id=any(rule_ids) and p.cleaning_event_id is null'),
    ('      and uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(d.cleaning_space_types)',
      '      and (d.cleaning_space_types=''{}''::text[] or uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(d.cleaning_space_types))'),
    ('      and work_date>=s.starts_on and (s.ends_on is null or work_date<=s.ends_on)',
      '      and work_date>=case when s.frequency=''monthly''
        then uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on) else s.starts_on end
      and (s.ends_on is null or work_date<=s.ends_on)'),
    ('or (s.frequency=''monthly'' and case when s.fixed_monthly_interval then mod(work_date-s.starts_on,30)=0
          else extract(day from work_date)=extract(day from s.starts_on) end)',
      'or (s.frequency=''monthly'' and work_date=uni360_private.monthly_maintenance_service_date(work_date,s.starts_on))'),
    ('where s.role=coalesce(nullif(lower(btrim(w.required_job_role)),''''),''cleaner'')',
      'where (nullif(btrim(w.required_job_role),'''') is null or s.role=lower(btrim(w.required_job_role)))')
  ) as changes(old_text,new_text)
  loop
    if strpos(source,patch.old_text)=0 then raise exception 'Unexpected optimizer definition: %',patch.old_text; end if;
    source := replace(source,patch.old_text,patch.new_text);
  end loop;
  execute source;
end;
$migration$;

create function public.maintenance_optimizer_inputs(schedule_kind text, first_date date, last_date date)
returns setof jsonb language plpgsql stable security invoker set search_path='' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  if schedule_kind is null or schedule_kind not in ('monthly','weekly')
    or first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or first_date<(now() at time zone 'Asia/Kuala_Lumpur')::date
    or last_date-first_date not between 0 and 30 then
    raise exception 'Choose a valid schedule type and date range of up to 31 days.' using errcode='23514';
  end if;

  return query
  with days as (
    select first_date+n as work_date from generate_series(0,last_date-first_date) n
  ), due as (
    select days.work_date, array_agg(s.id order by s.id) as rules
    from days
    join public.preventive_schedule s on s.frequency=schedule_kind and s.is_active
      and (s.ends_on is null or days.work_date<=s.ends_on)
    join public.preventive_task_plan p on p.id=s.plan_id and p.is_active
      and p.facility_id is not null and p.cleaning_event_id is null
    left join uni360_private.monthly_maintenance_rule monthly on monthly.schedule_id=s.id
    where case when schedule_kind='monthly' then
      monthly.schedule_id is not null
      and days.work_date>=uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on)
      and days.work_date=uni360_private.monthly_maintenance_service_date(days.work_date,s.starts_on)
    else days.work_date>=s.starts_on and extract(isodow from days.work_date)=extract(isodow from s.starts_on)
    end
    group by days.work_date
  )
  select uni360_private.maintenance_optimizer_input(due.work_date,uni360_private.cleaning_draft_buildings(),due.rules)
  from due order by due.work_date;
end;
$$;

revoke all on function uni360_private.maintenance_optimizer_input(date,uuid[],uuid[]),
  public.maintenance_optimizer_inputs(text,date,date) from public,anon,authenticated;
grant execute on function uni360_private.maintenance_optimizer_input(date,uuid[],uuid[]),
  public.maintenance_optimizer_inputs(text,date,date) to authenticated;
