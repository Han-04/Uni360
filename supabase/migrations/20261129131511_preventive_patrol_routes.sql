begin;

alter table public.preventive_work_order
  add column requires_patrol_route boolean not null default false;

update public.preventive_work_order o
set requires_patrol_route = true
from public.preventive_task_plan p
join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
where p.id = o.plan_id
  and o.cancelled_at is null
  and o.status in ('assigned', 'in_progress')
  and (lower(btrim(d.category)) = 'security patrol' or lower(btrim(d.title)) = 'security patrol');

create function uni360_private.snapshot_patrol_requirement()
returns trigger language plpgsql set search_path = '' as $$
begin
  select lower(btrim(d.category)) = 'security patrol' or lower(btrim(d.title)) = 'security patrol'
  into strict new.requires_patrol_route
  from public.preventive_task_plan p
  join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
  where p.id = new.plan_id;
  return new;
end;
$$;

-- Runs after preventive_order_instructions has populated the plan ID.
create trigger preventive_order_patrol_requirement
before insert on public.preventive_work_order
for each row execute function uni360_private.snapshot_patrol_requirement();
revoke all on function uni360_private.snapshot_patrol_requirement() from public, anon, authenticated;

create or replace view maintenance_api.preventive_work_order with (security_invoker = true) as
  select * from public.preventive_work_order;
grant select (requires_patrol_route) on public.preventive_work_order,
  maintenance_api.preventive_work_order to authenticated;

-- Points use [UTC epoch milliseconds, latitude, longitude, accuracy in metres].
create function uni360_private.valid_patrol_points(points jsonb, started timestamptz, finished timestamptz)
returns boolean language plpgsql immutable set search_path = '' as $$
declare
  fix jsonb;
  fix_ms numeric;
  previous_ms numeric;
  start_ms numeric := floor(extract(epoch from started) * 1000);
  finish_ms numeric := floor(extract(epoch from finished) * 1000);
begin
  if jsonb_typeof(points) <> 'array' then return false; end if;
  if jsonb_array_length(points) not between 2 and 3600 then return false; end if;
  for fix in select value from jsonb_array_elements(points) loop
    if jsonb_typeof(fix) <> 'array' then return false; end if;
    if jsonb_array_length(fix) <> 4
      or jsonb_typeof(fix->0) <> 'number'
      or jsonb_typeof(fix->1) <> 'number'
      or jsonb_typeof(fix->2) <> 'number'
      or jsonb_typeof(fix->3) <> 'number'
    then return false; end if;
    fix_ms := (fix->>0)::numeric;
    if fix_ms <> trunc(fix_ms) or fix_ms not between start_ms and finish_ms
      or (previous_ms is not null and fix_ms - previous_ms < 5000)
      or (fix->>1)::numeric not between -90 and 90
      or (fix->>2)::numeric not between -180 and 180
      or (fix->>3)::numeric not between 0.01 and 50
    then return false; end if;
    previous_ms := fix_ms;
  end loop;
  return true;
end;
$$;
revoke all on function uni360_private.valid_patrol_points(jsonb,timestamptz,timestamptz)
  from public, anon, authenticated;
grant execute on function uni360_private.valid_patrol_points(jsonb,timestamptz,timestamptz)
  to authenticated;

create table maintenance_api.preventive_patrol_route (
  work_order_id uuid not null references public.preventive_work_order(id) on delete cascade,
  worker_id uuid not null,
  started_at timestamptz not null,
  finished_at timestamptz not null,
  points jsonb not null,
  primary key (work_order_id, worker_id),
  constraint patrol_route_time check (isfinite(started_at) and isfinite(finished_at) and finished_at > started_at),
  constraint patrol_route_points check (uni360_private.valid_patrol_points(points, started_at, finished_at))
);

alter table maintenance_api.preventive_patrol_route enable row level security;
revoke all on maintenance_api.preventive_patrol_route from public, anon, authenticated;
grant select, insert on maintenance_api.preventive_patrol_route to authenticated;

create policy patrol_route_read on maintenance_api.preventive_patrol_route
for select to authenticated
using (
  exists (
    select 1 from public.preventive_work_order o
    where o.id = work_order_id and o.worker_id = preventive_patrol_route.worker_id
      and o.cancelled_at is null and o.requires_patrol_route
      and (
        o.worker_id = (select auth.uid())
        or ((select public.can_manage_workforce()) and o.status in ('submitted', 'completed'))
      )
  )
);

create policy patrol_route_record on maintenance_api.preventive_patrol_route
for insert to authenticated
with check (
  worker_id = (select auth.uid())
  and exists (
    select 1 from public.preventive_work_order o
    where o.id = work_order_id and o.worker_id = (select auth.uid())
      and o.cancelled_at is null and o.requires_patrol_route and o.status = 'in_progress'
      and public.can_read_own_workforce(o.worker_id)
      and preventive_patrol_route.started_at >= o.started_at - interval '30 seconds'
      and preventive_patrol_route.finished_at <= now() + interval '30 seconds'
  )
);

create function uni360_private.require_patrol_submission_route()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'submitted' and old.status is distinct from new.status
    and new.requires_patrol_route
    and not exists (
      select 1 from maintenance_api.preventive_patrol_route r
      where r.work_order_id = new.id and r.worker_id = new.worker_id
    )
  then
    raise exception 'Finish and sync the GPS route before submitting this patrol.' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.require_patrol_submission_route() from public, anon, authenticated;
create trigger require_patrol_submission_route before update of status
on public.preventive_work_order
for each row execute function uni360_private.require_patrol_submission_route();

notify pgrst, 'reload schema';
commit;
