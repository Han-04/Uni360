begin;

create function uni360_private.preventive_overlaps_lunch(
  starts_at timestamptz, ends_at timestamptz
) returns boolean
language sql immutable strict security invoker set search_path = '' as $$
  with local_slot as (
    select starts_at at time zone 'Asia/Kuala_Lumpur' as starts,
      ends_at at time zone 'Asia/Kuala_Lumpur' as ends
  ), bounds as (
    select starts, ends, date_trunc('day', starts) + interval '12 hours' as noon
    from local_slot
  )
  select (starts < noon + interval '1 hour' and ends > noon)
      or ends > noon + interval '1 day'
  from bounds;
$$;

revoke all on function uni360_private.preventive_overlaps_lunch(timestamptz, timestamptz)
  from public, anon;
grant execute on function uni360_private.preventive_overlaps_lunch(timestamptz, timestamptz)
  to authenticated, service_role;

-- Preserve the current scheduler and add the first possible start after lunch.
do $migration$
declare
  target regprocedure;
  original text;
  updated text;
  definition text;
begin
  for target, original, updated in values
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'select greatest(v.shift_start, item.occurrence) as start_time',
      $sql$select greatest(v.shift_start, item.occurrence) as start_time
          union
          select opens + interval '13 hours'
          where opens + interval '13 hours' >= greatest(v.shift_start, item.occurrence)$sql$),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure,
      'and start_time + make_interval(mins => item.duration_minutes) <= least(v.shift_end, item.cutoff)',
      $sql$and start_time + make_interval(mins => item.duration_minutes) <= least(v.shift_end, item.cutoff)
          and not uni360_private.preventive_overlaps_lunch(
            start_time, start_time + make_interval(mins => item.duration_minutes))$sql$),
    ('uni360_private.leave_replacement(uuid,uuid)'::regprocedure,
      'where o.id = target_order and o.scheduled_for >= now()',
      $sql$where o.id = target_order and o.scheduled_for >= now()
    and not uni360_private.preventive_overlaps_lunch(o.scheduled_for, o.due_at)$sql$)
  loop
    definition := pg_catalog.pg_get_functiondef(target);
    if length(definition) - length(replace(definition, original, '')) <> length(original) then
      raise exception 'Expected one matching scheduling rule in %.', target;
    end if;
    execute replace(definition, original, updated);
  end loop;
end;
$migration$;

create function uni360_private.protect_preventive_lunch() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if (new.worker_id, new.scheduled_for, new.due_at, new.cancelled_at)
        is not distinct from (old.worker_id, old.scheduled_for, old.due_at, old.cancelled_at) then
      return new;
    end if;
  end if;
  if new.worker_id is not null and new.cancelled_at is null
      and uni360_private.preventive_overlaps_lunch(new.scheduled_for, new.due_at) then
    raise exception 'Preventive assignments must fit outside lunch (12:00 PM to 1:00 PM Malaysia time).'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke all on function uni360_private.protect_preventive_lunch() from public, anon, authenticated;

create trigger protect_preventive_lunch
before insert or update of worker_id, scheduled_for, due_at, cancelled_at
on public.preventive_work_order
for each row execute function uni360_private.protect_preventive_lunch();

commit;
