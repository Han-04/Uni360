begin;

create function uni360_private.save_daily_cleaning_schedules(
  starts_on date, earliest_start time, schedule_templates jsonb
) returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  item record;
  total integer := 0;
  duration integer;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if starts_on is null or not isfinite(starts_on) or earliest_start is null
      or jsonb_typeof(schedule_templates) is distinct from 'array'
      or coalesce(jsonb_array_length(schedule_templates), 0) = 0 then
    raise exception 'Choose at least one template, its locations, and a start date and time.' using errcode = '23514';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(schedule_templates) s(template_id uuid)
    group by s.template_id having count(*) > 1
  ) then
    raise exception 'Choose each template only once.' using errcode = '23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  for item in
    select * from jsonb_to_recordset(schedule_templates) s(template_id uuid, facility_ids uuid[])
    order by template_id
  loop
    select d.duration_minutes into duration
    from maintenance_api.preventive_task_definition d where d.id = item.template_id and d.is_active;
    total := total + uni360_private.save_cleaning_schedule(
      item.template_id, item.facility_ids, starts_on, null, 'daily', array[earliest_start], duration, null
    );
  end loop;
  return total;
end;
$$;

create function public.save_daily_cleaning_schedules(starts_on date, earliest_start time, schedule_templates jsonb)
returns integer language sql set search_path = ''
as $$
  select uni360_private.save_daily_cleaning_schedules(starts_on, earliest_start, schedule_templates);
$$;

revoke all on function public.save_daily_cleaning_schedules(date,time,jsonb),
  uni360_private.save_daily_cleaning_schedules(date,time,jsonb) from public, anon, authenticated;
grant execute on function public.save_daily_cleaning_schedules(date,time,jsonb),
  uni360_private.save_daily_cleaning_schedules(date,time,jsonb) to authenticated;

-- Include the template in the draft snapshot so the service can filter the run.
do $$
declare
  definition text := pg_get_functiondef('uni360_private.cleaning_optimizer_input(date,uuid[])'::regprocedure);
  occurrence_marker constant text := 'd.title,d.required_job_role,d.required_skill_id,d.cleaning_certification,';
  payload_marker constant text := '''id'',t.schedule_id,''existing_id'',t.existing_id,';
begin
  if length(definition) - length(replace(definition, occurrence_marker, '')) <> length(occurrence_marker)
    or length(definition) - length(replace(definition, payload_marker, '')) <> length(payload_marker) then
    raise exception 'Expected one template ID insertion point in the optimizer snapshot.';
  end if;
  definition := replace(definition, occurrence_marker, 'd.id as template_id,' || occurrence_marker);
  definition := replace(definition, payload_marker, payload_marker || '''template_id'',t.template_id,');
  execute definition;
end;
$$;

notify pgrst, 'reload schema';
commit;
