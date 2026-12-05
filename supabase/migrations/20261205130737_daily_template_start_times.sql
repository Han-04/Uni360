begin;

create function uni360_private.save_daily_cleaning_schedules(starts_on date, schedule_templates jsonb)
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  item record;
  duration integer;
  total integer := 0;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if starts_on is null or not isfinite(starts_on)
    or jsonb_typeof(schedule_templates) is distinct from 'array'
    or coalesce(jsonb_array_length(schedule_templates), 0) = 0 then
    raise exception 'Choose a start date and at least one template with locations and start times.' using errcode = '23514';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(schedule_templates) s(template_id uuid)
    group by s.template_id having count(*) > 1
  ) then
    raise exception 'Choose each template only once.' using errcode = '23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  for item in
    select * from jsonb_to_recordset(schedule_templates) s(template_id uuid, facility_ids uuid[], start_times time[])
    order by template_id
  loop
    if coalesce(cardinality(item.start_times), 0) = 0
      or exists (select 1 from unnest(item.start_times) t(value)
        where value is null or value >= time '24:00' or extract(second from value) <> 0)
      or (select count(distinct value) from unnest(item.start_times) t(value)) <> cardinality(item.start_times)
    then
      raise exception 'Choose at least one distinct earliest start time for every template.' using errcode = '23514';
    end if;
    select d.duration_minutes into duration
    from maintenance_api.preventive_task_definition d
    where d.id = item.template_id and d.is_active;
    total := total + uni360_private.save_cleaning_schedule(
      item.template_id, item.facility_ids, starts_on, null, 'daily', item.start_times, duration, null
    );
  end loop;
  return total;
end;
$$;

create function public.save_daily_cleaning_schedules(starts_on date, schedule_templates jsonb)
returns integer language sql set search_path = ''
as $$
  select uni360_private.save_daily_cleaning_schedules(starts_on, schedule_templates);
$$;

revoke all on function public.save_daily_cleaning_schedules(date,jsonb),
  uni360_private.save_daily_cleaning_schedules(date,jsonb) from public, anon, authenticated;
grant execute on function public.save_daily_cleaning_schedules(date,jsonb),
  uni360_private.save_daily_cleaning_schedules(date,jsonb) to authenticated;

create or replace function uni360_private.save_daily_cleaning_schedules(
  starts_on date, earliest_start time, schedule_templates jsonb
) returns integer
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if jsonb_typeof(schedule_templates) is distinct from 'array' then
    raise exception 'Choose at least one template with locations and start times.' using errcode = '23514';
  end if;
  return uni360_private.save_daily_cleaning_schedules(starts_on, (
    select jsonb_agg(item || jsonb_build_object('start_times', jsonb_build_array(earliest_start)))
    from jsonb_array_elements(schedule_templates) item
  ));
end;
$$;

notify pgrst, 'reload schema';
commit;
