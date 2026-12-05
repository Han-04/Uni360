begin;

create table uni360_private.preventive_location_check (
  work_order_id uuid not null references public.preventive_work_order(id) on delete cascade,
  worker_id uuid not null,
  event text not null check (event in ('start', 'submit')),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy double precision not null check (accuracy between 0.01 and 50),
  fix_at timestamptz not null,
  verified_at timestamptz not null default now(),
  primary key (work_order_id, event)
);

alter table uni360_private.preventive_location_check enable row level security;
revoke all on table uni360_private.preventive_location_check from public, anon, authenticated;

create function uni360_private.record_preventive_location(
  target_order uuid, target_worker uuid, check_event text, latitude double precision,
  longitude double precision, accuracy double precision, fix_at timestamptz
) returns void
language sql set search_path = ''
as $$
  insert into uni360_private.preventive_location_check as saved (
    work_order_id, worker_id, event, latitude, longitude, accuracy, fix_at
  ) values ($1, $2, $3, $4, $5, $6, $7)
  on conflict (work_order_id, event) do update set
    worker_id = excluded.worker_id,
    latitude = excluded.latitude,
    longitude = excluded.longitude,
    accuracy = excluded.accuracy,
    fix_at = excluded.fix_at,
    verified_at = excluded.verified_at
  where excluded.event = 'submit' or excluded.worker_id <> saved.worker_id;
$$;

revoke all on function uni360_private.record_preventive_location(
  uuid, uuid, text, double precision, double precision, double precision, timestamptz
) from public, anon, authenticated;

create function uni360_private.admin_work_order_location_checks(target_order uuid)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'event', c.event,
      'latitude', c.latitude,
      'longitude', c.longitude,
      'accuracy', c.accuracy,
      'fix_at', c.fix_at,
      'verified_at', c.verified_at
    ) order by c.event), '[]'::jsonb)
    from uni360_private.preventive_location_check c
    join public.preventive_work_order o
      on o.id = c.work_order_id and o.worker_id = c.worker_id
    where c.work_order_id = target_order
  );
end;
$$;

create function public.admin_work_order_location_checks(target_order uuid)
returns jsonb
language sql stable set search_path = ''
as $$
  select uni360_private.admin_work_order_location_checks(target_order);
$$;

revoke all on function uni360_private.admin_work_order_location_checks(uuid)
  from public, anon, authenticated;
revoke all on function public.admin_work_order_location_checks(uuid)
  from public, anon, authenticated;
grant execute on function uni360_private.admin_work_order_location_checks(uuid) to authenticated;
grant execute on function public.admin_work_order_location_checks(uuid) to authenticated;

do $migration$
declare
  action_target constant regprocedure :=
    'uni360_private.preventive_campus_action(uuid,text,double precision,double precision,double precision,timestamptz,text,text)'::regprocedure;
  definition text := replace(pg_get_functiondef(action_target), chr(13) || chr(10), chr(10));
  before_start_return constant text := $start$    where id = target_order;
    return 'in_progress';$start$;
  before_submit_return constant text :=
    $submit$      return uni360_private.worker_work_order_action(target_order, 'submit', null, null, null, notes);$submit$;
begin
  if length(definition) - length(replace(definition, before_start_return, '')) <> length(before_start_return)
    or length(definition) - length(replace(definition, before_submit_return, '')) <> length(before_submit_return)
  then
    raise exception 'Expected one start branch and one submission branch in %.', action_target;
  end if;

  definition := replace(definition, before_start_return, $start$    where id = target_order;
    perform uni360_private.record_preventive_location(
      target_order, order_row.worker_id, 'start', latitude, longitude, accuracy, fix_at);
    return 'in_progress';$start$);
  definition := replace(definition, before_submit_return, $submit$      perform uni360_private.record_preventive_location(
        target_order, order_row.worker_id, 'submit', latitude, longitude, accuracy, fix_at);
      return uni360_private.worker_work_order_action(target_order, 'submit', null, null, null, notes);$submit$);
  execute definition;
end;
$migration$;

notify pgrst, 'reload schema';

commit;
