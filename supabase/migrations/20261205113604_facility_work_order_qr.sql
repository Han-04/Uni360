begin;

create table uni360_private.facility_work_qr (
  facility_id uuid primary key references public.preventive_facility(id) on delete cascade,
  token uuid not null unique default gen_random_uuid()
);
create table uni360_private.work_order_checkpoint_order (
  work_order_id uuid primary key references public.preventive_work_order(id) on delete cascade,
  facilities uuid[] not null
);
create table uni360_private.work_order_qr_scan (
  work_order_id uuid not null references public.preventive_work_order(id) on delete cascade,
  worker_id uuid not null,
  facility_id uuid not null,
  facility_path text not null,
  sequence integer not null check (sequence > 0),
  scanned_at timestamptz not null default clock_timestamp(),
  primary key (work_order_id, worker_id, facility_id),
  unique (work_order_id, worker_id, sequence)
);
alter table uni360_private.facility_work_qr enable row level security;
alter table uni360_private.work_order_checkpoint_order enable row level security;
alter table uni360_private.work_order_qr_scan enable row level security;
revoke all on uni360_private.facility_work_qr, uni360_private.work_order_checkpoint_order,
  uni360_private.work_order_qr_scan from public, anon, authenticated;

create function uni360_private.sync_facility_work_qr() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.facility_type = 'asset' then
    delete from uni360_private.facility_work_qr where facility_id = new.id;
  else
    insert into uni360_private.facility_work_qr(facility_id) values (new.id)
    on conflict (facility_id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.sync_facility_work_qr() from public, anon, authenticated;
create trigger facility_work_qr after insert or update of facility_type on public.preventive_facility
for each row execute function uni360_private.sync_facility_work_qr();
insert into uni360_private.facility_work_qr(facility_id)
select id from public.preventive_facility where facility_type <> 'asset'
on conflict (facility_id) do nothing;

-- Store the published route order on each round. Existing routes use path order.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.review_security_patrol_route(uuid[],uuid,date,date,jsonb,jsonb)'::regprocedure;
  definition text := replace(pg_get_functiondef(target), chr(13) || chr(10), chr(10));
  marker text;
  update_to text;
begin
  for marker, update_to in values
    ('  target_schedule uuid;', '  target_schedule uuid;' || chr(10) || '  checkpoint_order_id uuid;'),
    ('values (target_schedule, item.worker_id, item.occurrence, item.starts, item.ends);',
     'values (target_schedule, item.worker_id, item.occurrence, item.starts, item.ends) returning id into checkpoint_order_id;'),
    ('    published := published + 1;',
     $new$    insert into uni360_private.work_order_checkpoint_order(work_order_id, facilities)
    values (coalesce(item.existing_id, checkpoint_order_id), target_facilities)
    on conflict (work_order_id) do update set facilities = excluded.facilities;
    published := published + 1;$new$)
  loop
    if length(definition) - length(replace(definition, marker, '')) <> length(marker) then
      raise exception 'Expected one checkpoint insertion point in %.', target;
    end if;
    definition := replace(definition, marker, update_to);
  end loop;
  execute definition;
end;
$migration$;

create function uni360_private.work_order_qr_checkpoints(order_id uuid)
returns table (facility_id uuid, facility_path text, checkpoint_position integer)
language sql stable set search_path = ''
as $$
  with recursive targets as (
    select f.id, f.parent_id, f.facility_type, array_position(p.facilities, f.id) as route_position
    from maintenance_api.preventive_work_order_target t
    join public.preventive_facility f on f.id = t.facility_id
    left join uni360_private.work_order_checkpoint_order p on p.work_order_id = t.work_order_id
    where t.work_order_id = order_id
    union all
    select f.id, f.parent_id, f.facility_type, t.route_position
    from targets t join public.preventive_facility f on f.id = t.parent_id
    where t.facility_type = 'asset'
  ), facilities as (
    select t.id, uni360_private.preventive_facility_path(t.id) as path,
      min(t.route_position) as route_position
    from targets t
    where t.facility_type <> 'asset'
    group by t.id
  )
  select id, path, row_number() over (order by route_position nulls last, path, id)::integer
  from facilities;
$$;
revoke all on function uni360_private.work_order_qr_checkpoints(uuid) from public, anon, authenticated;

create function uni360_private.admin_facility_work_qr(target_facility uuid)
returns text language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return (select 'uni360-work:' || q.token::text
    from uni360_private.facility_work_qr q where q.facility_id = target_facility);
end;
$$;

create function uni360_private.work_order_qr_checks(target_order uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  assigned_worker uuid;
begin
  select o.worker_id into assigned_worker from public.preventive_work_order o
  where o.id = target_order and o.cancelled_at is null
    and (public.can_manage_workforce() or (o.worker_id = actor and public.can_read_own_workforce(actor)));
  if not found then
    raise exception 'This work order is unavailable to your account.' using errcode = '42501';
  end if;
  return (
    select coalesce(jsonb_agg(to_jsonb(checkpoint) order by checkpoint.checkpoint_position), '[]'::jsonb)
    from (
      select c.checkpoint_position, coalesce(s.facility_path, c.facility_path) as facility_path, s.scanned_at, s.sequence
      from uni360_private.work_order_qr_checkpoints(target_order) c
      left join uni360_private.work_order_qr_scan s on s.work_order_id = target_order
        and s.worker_id = assigned_worker and s.facility_id = c.facility_id
      union all
      select s.sequence, s.facility_path, s.scanned_at, s.sequence
      from uni360_private.work_order_qr_scan s
      where s.work_order_id = target_order and s.worker_id = assigned_worker
        and not exists (select 1 from uni360_private.work_order_qr_checkpoints(target_order) c
          where c.facility_id = s.facility_id)
    ) checkpoint
  );
end;
$$;

create function uni360_private.scan_work_order_qr(target_order uuid, scanned_code text)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  order_row public.preventive_work_order%rowtype;
  scanned_facility uuid;
  checkpoint record;
  scan_time timestamptz;
begin
  select * into order_row from public.preventive_work_order o
  where o.id = target_order and o.worker_id = actor and o.cancelled_at is null
    and public.can_read_own_workforce(actor)
  for update;
  if not found then
    raise exception 'This work order is unavailable to your account.' using errcode = '42501';
  end if;
  if order_row.status <> 'in_progress' or order_row.started_at is null then
    raise exception 'Start this task before scanning a facility QR.' using errcode = '23514';
  end if;
  if scanned_code is null or scanned_code !~ '^uni360-work:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    raise exception 'Scan the Uni360 work verification QR displayed at the facility.' using errcode = '23514';
  end if;
  select q.facility_id into scanned_facility from uni360_private.facility_work_qr q
  where q.token = substring(scanned_code from 13)::uuid
    and uni360_private.preventive_facility_active(q.facility_id);
  if scanned_facility is null then
    raise exception 'This facility QR code is unavailable.' using errcode = '23514';
  end if;
  if exists (select 1 from uni360_private.work_order_qr_scan s where s.work_order_id = target_order
    and s.worker_id = actor and s.facility_id = scanned_facility) then
    return uni360_private.work_order_qr_checks(target_order);
  end if;
  scan_time := clock_timestamp();
  if scan_time < order_row.scheduled_for or scan_time > order_row.due_at then
    raise exception 'Scan the facility QR during the scheduled task time.' using errcode = '23514';
  end if;
  if order_row.requires_patrol_route then
    select c.* into checkpoint from uni360_private.work_order_qr_checkpoints(target_order) c
    where not exists (select 1 from uni360_private.work_order_qr_scan s
      where s.work_order_id = target_order and s.worker_id = actor and s.facility_id = c.facility_id)
    order by c.checkpoint_position limit 1;
    if not found then
      raise exception 'All checkpoints have already been verified.' using errcode = '23514';
    end if;
    if checkpoint.facility_id <> scanned_facility then
      raise exception 'Scan the next checkpoint: %.', checkpoint.facility_path using errcode = '23514';
    end if;
  else
    select c.* into checkpoint from uni360_private.work_order_qr_checkpoints(target_order) c
    where c.facility_id = scanned_facility;
    if not found then
      raise exception 'This QR code is for a different facility. Scan the location assigned to this task.' using errcode = '23514';
    end if;
  end if;
  insert into uni360_private.work_order_qr_scan(work_order_id, worker_id, facility_id, facility_path, sequence, scanned_at)
  select target_order, actor, scanned_facility, checkpoint.facility_path,
    coalesce(max(s.sequence), 0) + 1, scan_time
  from uni360_private.work_order_qr_scan s where s.work_order_id = target_order and s.worker_id = actor;
  return uni360_private.work_order_qr_checks(target_order);
end;
$$;

create function public.admin_facility_work_qr(target_facility uuid)
returns text language sql stable set search_path = ''
as $$ select uni360_private.admin_facility_work_qr(target_facility); $$;
create function public.work_order_qr_checks(target_order uuid)
returns jsonb language sql stable set search_path = ''
as $$ select uni360_private.work_order_qr_checks(target_order); $$;
create function public.scan_work_order_qr(target_order uuid, scanned_code text)
returns jsonb language sql set search_path = ''
as $$ select uni360_private.scan_work_order_qr(target_order, scanned_code); $$;

revoke all on function public.admin_facility_work_qr(uuid), uni360_private.admin_facility_work_qr(uuid),
  public.work_order_qr_checks(uuid), uni360_private.work_order_qr_checks(uuid),
  public.scan_work_order_qr(uuid,text), uni360_private.scan_work_order_qr(uuid,text) from public, anon, authenticated;
grant execute on function public.admin_facility_work_qr(uuid), uni360_private.admin_facility_work_qr(uuid),
  public.work_order_qr_checks(uuid), uni360_private.work_order_qr_checks(uuid),
  public.scan_work_order_qr(uuid,text), uni360_private.scan_work_order_qr(uuid,text) to authenticated;

notify pgrst, 'reload schema';
commit;
