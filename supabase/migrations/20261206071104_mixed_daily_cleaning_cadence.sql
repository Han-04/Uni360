begin;

create function public.save_daily_cleaning_schedules(
  starts_on date, schedule_templates jsonb, alternating_floor_schedule jsonb
)
returns integer language plpgsql security invoker set search_path = '' as $$
declare
  floor_settings record;
  saved integer;
begin
  if alternating_floor_schedule is null then
    return public.save_daily_cleaning_schedules(starts_on,schedule_templates);
  end if;
  if jsonb_typeof(schedule_templates) is distinct from 'array'
    or jsonb_typeof(alternating_floor_schedule) is distinct from 'object' then
    raise exception 'Choose valid daily and alternating cleaning schedules.' using errcode = '23514';
  end if;

  select * into floor_settings from jsonb_to_record(alternating_floor_schedule)
    floor_schedule(facility_ids uuid[],sweep_template uuid,mop_template uuid,earliest_start time);
  if exists (
    select 1 from jsonb_to_recordset(schedule_templates) daily(template_id uuid)
    where daily.template_id in (floor_settings.sweep_template,floor_settings.mop_template)
  ) then
    raise exception 'The alternating floor templates are already included in this schedule.'
      using errcode = '23514';
  end if;

  saved := public.save_alternating_floor_cleaning(starts_on,floor_settings.facility_ids,
    floor_settings.sweep_template,floor_settings.mop_template,floor_settings.earliest_start);
  if jsonb_array_length(schedule_templates)>0 then
    saved := saved + public.save_daily_cleaning_schedules(starts_on,schedule_templates);
  end if;
  return saved;
end;
$$;

revoke all on function public.save_daily_cleaning_schedules(date,jsonb,jsonb)
  from public, anon, authenticated;
grant execute on function public.save_daily_cleaning_schedules(date,jsonb,jsonb) to authenticated;

notify pgrst, 'reload schema';

commit;
