begin;

create function uni360_private.valid_facility_schedule_checklist(items text[])
returns boolean language sql immutable strict security invoker set search_path = '' as $$
  select coalesce(array_ndims(items), 1) = 1
    and not exists (select 1 from unnest(items) as item(value)
      where value is null or btrim(value) = '');
$$;

revoke all on function uni360_private.valid_facility_schedule_checklist(text[])
  from public, anon, authenticated;
grant execute on function uni360_private.valid_facility_schedule_checklist(text[])
  to authenticated, service_role;

alter table public.preventive_schedule add column checklist_override text[],
  add constraint preventive_schedule_checklist_override_valid
    check (uni360_private.valid_facility_schedule_checklist(checklist_override));
grant update (checklist_override) on public.preventive_schedule to authenticated;

-- Extend the existing assignment routine without changing its timing, eligibility,
-- recurrence, or duplicate checks. Existing clients keep their signatures.
do $migration$
declare
  target text;
  original text;
  updated text;
  definition text;
begin
  for target, original, updated in values
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb)'::text,
      'work_minutes integer, reviewed jsonb)',
      'work_minutes integer, reviewed jsonb, facility_checklist text[])'),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb,text[])'::text,
      '  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;',
      $sql$  if facility_checklist is not null and
    (cardinality(target_facilities) <> 1 or not uni360_private.valid_facility_schedule_checklist(facility_checklist)) then
    raise exception 'A custom checklist requires one facility and nonblank tasks.' using errcode = '23514';
  end if;
  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;$sql$),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb,text[])'::text,
      'fixed_monthly_interval = (repeat_frequency = ''monthly'')',
      $sql$fixed_monthly_interval = (repeat_frequency = 'monthly'),
    checklist_override = coalesce(facility_checklist, s.checklist_override)$sql$),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb,text[])'::text,
      'scheduled_for = item.starts, due_at = item.ends',
      $sql$scheduled_for = item.starts, due_at = item.ends,
        checklist = case when facility_checklist is not null and status = 'assigned' and started_at is null
          then facility_checklist else checklist end,
        checked_items = case when facility_checklist is not null and status = 'assigned' and started_at is null
          then '{}'::integer[] else checked_items end$sql$),
    ('uni360_private.preventive_order_instructions()'::text,
      'd.instructions, d.checklist',
      'd.instructions, coalesce(s.checklist_override, d.checklist)'),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::text,
      'local_time, duration_minutes, fixed_monthly_interval)',
      'local_time, duration_minutes, fixed_monthly_interval, checklist_override)'),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::text,
      'coalesce(previous.fixed_monthly_interval, false) from unnest(times)',
      'coalesce(previous.fixed_monthly_interval, false), previous.checklist_override from unnest(times)'),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)'::text,
      'then preventive_schedule.fixed_monthly_interval else excluded.fixed_monthly_interval end',
      $sql$then preventive_schedule.fixed_monthly_interval else excluded.fixed_monthly_interval end,
        checklist_override = case when replaced_schedule is null
          then preventive_schedule.checklist_override else previous.checklist_override end$sql$)
  loop
    definition := pg_catalog.pg_get_functiondef(target::regprocedure);
    if length(definition) - length(replace(definition, original, '')) <> length(original) then
      raise exception 'Expected one matching checklist rule in %.', target;
    end if;
    execute replace(definition, original, updated);
  end loop;
end;
$migration$;

create or replace function uni360_private.auto_schedule_range(
  target_facilities uuid[], target_template uuid, repeat_frequency text, first_date date,
  last_date date, times time[], work_minutes integer, reviewed jsonb
) returns jsonb language sql security definer set search_path = '' as $$
  select uni360_private.auto_schedule_range(target_facilities, target_template, repeat_frequency,
    first_date, last_date, times, work_minutes, reviewed, null);
$$;

create function uni360_private.review_preventive_range(
  target_facilities uuid[], target_template uuid, repeat_frequency text, first_date date,
  last_date date, times time[], work_minutes integer, reviewed jsonb, verified jsonb,
  facility_checklist text[]
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  rows jsonb;
  warnings jsonb;
  reviewed_draft jsonb;
begin
  if reviewed is not null then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;
  rows := uni360_private.auto_schedule_range(target_facilities, target_template, repeat_frequency,
    first_date, last_date, times, work_minutes, null, facility_checklist);
  warnings := uni360_private.preventive_schedule_warnings(rows, target_facilities, target_template,
    repeat_frequency, first_date, last_date);
  reviewed_draft := case when facility_checklist is null then rows
    else jsonb_build_object('rows', rows, 'checklist', facility_checklist) end;
  if reviewed is null then
    return jsonb_build_object('rows', rows, 'warnings', warnings) ||
      case when facility_checklist is null then '{}'::jsonb
        else jsonb_build_object('checklist', facility_checklist) end;
  end if;
  perform uni360_private.require_schedule_verification(warnings, verified);
  if reviewed is distinct from reviewed_draft then
    raise exception 'The draft changed. Run Auto Schedule again and review the updated assignments.' using errcode = '23514';
  end if;
  return uni360_private.auto_schedule_range(target_facilities, target_template, repeat_frequency,
    first_date, last_date, times, work_minutes, rows, facility_checklist);
end;
$$;

create or replace function uni360_private.review_preventive_range(
  target_facilities uuid[], target_template uuid, repeat_frequency text, first_date date,
  last_date date, times time[], work_minutes integer, reviewed jsonb, verified jsonb
) returns jsonb language sql security definer set search_path = '' as $$
  select uni360_private.review_preventive_range(target_facilities, target_template, repeat_frequency,
    first_date, last_date, times, work_minutes, reviewed, verified, null);
$$;

create function public.review_preventive_range_with_checklist(
  target_facilities uuid[], target_template uuid, repeat_frequency text, first_date date, last_date date,
  times time[], work_minutes integer, checklist_override text[],
  reviewed jsonb default null, verified jsonb default null
) returns jsonb language sql security invoker set search_path = '' as $$
  select uni360_private.review_preventive_range(target_facilities, target_template, repeat_frequency,
    first_date, last_date, times, work_minutes, reviewed, verified, checklist_override);
$$;

revoke all on function uni360_private.auto_schedule_range(uuid[], uuid, text, date, date, time[], integer, jsonb, text[]),
  uni360_private.review_preventive_range(uuid[], uuid, text, date, date, time[], integer, jsonb, jsonb, text[]),
  public.review_preventive_range_with_checklist(uuid[], uuid, text, date, date, time[], integer, text[], jsonb, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function
  uni360_private.review_preventive_range(uuid[], uuid, text, date, date, time[], integer, jsonb, jsonb, text[]),
  public.review_preventive_range_with_checklist(uuid[], uuid, text, date, date, time[], integer, text[], jsonb, jsonb)
  to authenticated;

notify pgrst, 'reload schema';

commit;
