begin;

-- 1. Add patrol_checkpoints jsonb column to Task Templates (uni360_data.maintenance_template).
alter table uni360_data.maintenance_template
  add column if not exists patrol_checkpoints jsonb not null default '[]'::jsonb
    check (jsonb_typeof(patrol_checkpoints) = 'array');

-- Seed the default recommended 12-checkpoint TAR UMT Kuala Lumpur Main Campus loop
-- on any active Security Patrol task template that does not yet have checkpoints.
update uni360_data.maintenance_template
set patrol_checkpoints = '[
  {"id":"cp-gate-1","order":1,"label":"Main Entrance (Gate 1)","x":0.365,"y":0.640,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-gate-1"},
  {"id":"cp-block-a-b","order":2,"label":"Block A & Block B (Khaw Kai Boh)","x":0.205,"y":0.595,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-block-a-b"},
  {"id":"cp-citc-gate-2","order":3,"label":"CITC & Gate 2","x":0.185,"y":0.805,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-citc-gate-2"},
  {"id":"cp-red-bricks-gate-3","order":4,"label":"Red Bricks Cafeteria & Gate 3","x":0.095,"y":0.515,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-red-bricks-gate-3"},
  {"id":"cp-block-d-p","order":5,"label":"Block D & Block P","x":0.195,"y":0.335,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-block-d-p"},
  {"id":"cp-block-q-r","order":6,"label":"Block Q & Block R (FSSH & FCCI)","x":0.265,"y":0.220,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-block-q-r"},
  {"id":"cp-library","order":7,"label":"Library & Block M / N","x":0.295,"y":0.340,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-library"},
  {"id":"cp-sports-complex","order":8,"label":"Sports Complex & Club House","x":0.495,"y":0.285,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-sports-complex"},
  {"id":"cp-hostel-gate-5","order":9,"label":"TAR UMT Hostel (Gate 5)","x":0.745,"y":0.195,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-hostel-gate-5"},
  {"id":"cp-east-campus","order":10,"label":"East Campus (Block SA-SE & Gate 7)","x":0.840,"y":0.460,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-east-campus"},
  {"id":"cp-dtar","order":11,"label":"Dewan Tunku Abdul Rahman (DTAR)","x":0.465,"y":0.440,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-dtar"},
  {"id":"cp-arena","order":12,"label":"TAR UMT Arena","x":0.375,"y":0.520,"facility_id":null,"qr_code":"uni360:patrol-checkpoint:cp-arena"}
]'::jsonb
where record_kind = 'preventive_task_definition'
  and is_active
  and lower(btrim(title)) like '%patrol%'
  and jsonb_array_length(patrol_checkpoints) = 0;

create or replace view maintenance_api.preventive_task_definition
with (security_invoker = true) as
select id, title, instructions, category, required_job_role, required_skill_id, checklist, is_active,
  duration_minutes, record_kind, cleaning_space_types, cleaning_certification, cleaning_equipment,
  schedule_frequency, patrol_checkpoints
from uni360_data.maintenance_template
where record_kind = 'preventive_task_definition';

grant select (patrol_checkpoints), insert (patrol_checkpoints), update (patrol_checkpoints)
on maintenance_api.preventive_task_definition, uni360_data.maintenance_template to authenticated;

-- 2. Include patrol_checkpoints in templates_by_frequency.
drop function if exists public.templates_by_frequency(text);

create or replace function public.templates_by_frequency(target_frequency text)
returns table(
  id uuid,
  title text,
  category text,
  duration_minutes integer,
  required_job_role text,
  schedule_frequency text,
  cleaning_space_types text[],
  patrol_checkpoints jsonb
) language plpgsql stable security invoker set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if target_frequency is null or target_frequency not in ('temporary', 'daily', 'weekly', 'monthly') then
    raise exception 'Choose a valid schedule frequency.' using errcode = '23514';
  end if;
  return query
    select d.id, d.title, d.category, d.duration_minutes, d.required_job_role,
      d.schedule_frequency, d.cleaning_space_types, d.patrol_checkpoints
    from maintenance_api.preventive_task_definition d
    where d.is_active and d.schedule_frequency = target_frequency
    order by d.title, d.id;
end;
$$;
revoke all on function public.templates_by_frequency(text) from public, anon, authenticated;
grant execute on function public.templates_by_frequency(text) to authenticated;

-- 3. Work order patrol checkpoints table + automatic snapshot trigger on work order insert.
create table if not exists public.preventive_work_order_checkpoint (
  id uuid primary key default gen_random_uuid(),
  work_order_id uuid not null references public.preventive_work_order(id) on delete cascade,
  checkpoint_key text not null,
  sort_order integer not null check (sort_order >= 1),
  label text not null,
  map_x double precision not null check (map_x between 0 and 1),
  map_y double precision not null check (map_y between 0 and 1),
  facility_id uuid references public.preventive_facility(id),
  qr_code text not null,
  scanned_at timestamptz,
  scanned_by uuid references public.worker_profile(worker_id),
  scan_order integer,
  out_of_order boolean not null default false,
  unique (work_order_id, checkpoint_key)
);
create index if not exists preventive_work_order_checkpoint_order_idx
  on public.preventive_work_order_checkpoint(work_order_id, sort_order);

alter table public.preventive_work_order_checkpoint enable row level security;
drop policy if exists pwo_checkpoint_read on public.preventive_work_order_checkpoint;
create policy pwo_checkpoint_read on public.preventive_work_order_checkpoint
  for select to authenticated using (
    (select public.can_manage_workforce())
    or exists (
      select 1 from public.preventive_work_order o
      where o.id = work_order_id and o.worker_id = (select auth.uid())
    )
  );
revoke all on public.preventive_work_order_checkpoint from public, anon, authenticated;
grant select on public.preventive_work_order_checkpoint to authenticated;

create or replace function uni360_private.snapshot_work_order_patrol_checkpoints()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  checkpoints jsonb;
begin
  select d.patrol_checkpoints into checkpoints
  from public.preventive_task_plan p
  join uni360_data.maintenance_template d on d.id = p.task_definition_id
  where p.id = new.plan_id;

  if checkpoints is not null and jsonb_typeof(checkpoints) = 'array' and jsonb_array_length(checkpoints) > 0 then
    insert into public.preventive_work_order_checkpoint (
      work_order_id, checkpoint_key, sort_order, label, map_x, map_y, facility_id, qr_code
    )
    select
      new.id,
      coalesce(nullif(btrim(cp->>'id'), ''), 'cp-' || ord::text),
      coalesce((cp->>'order')::integer, ord::integer),
      coalesce(nullif(btrim(cp->>'label'), ''), 'Checkpoint ' || ord::text),
      greatest(0::double precision, least(1::double precision, coalesce((cp->>'x')::double precision, 0.5))),
      greatest(0::double precision, least(1::double precision, coalesce((cp->>'y')::double precision, 0.5))),
      case when nullif(btrim(cp->>'facility_id'), '') is not null then (cp->>'facility_id')::uuid else null end,
      coalesce(
        nullif(btrim(cp->>'qr_code'), ''),
        'uni360:patrol-checkpoint:' || coalesce(nullif(btrim(cp->>'id'), ''), 'cp-' || ord::text)
      )
    from jsonb_array_elements(checkpoints) with ordinality as elem(cp, ord)
    on conflict (work_order_id, checkpoint_key) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists snapshot_work_order_patrol_checkpoints on public.preventive_work_order;
create trigger snapshot_work_order_patrol_checkpoints
after insert on public.preventive_work_order
for each row execute function uni360_private.snapshot_work_order_patrol_checkpoints();

-- 4. RPCs to read and scan patrol checkpoints on a work order.
create or replace function public.work_order_patrol_checkpoints(target_order uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() and not exists (
    select 1 from public.preventive_work_order o
    where o.id = target_order and o.worker_id = (select auth.uid())
  ) then
    raise exception 'Access denied.' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id,
      'checkpoint_key', c.checkpoint_key,
      'sort_order', c.sort_order,
      'label', c.label,
      'map_x', c.map_x,
      'map_y', c.map_y,
      'facility_id', c.facility_id,
      'qr_code', c.qr_code,
      'scanned_at', c.scanned_at,
      'scan_order', c.scan_order,
      'out_of_order', c.out_of_order
    ) order by c.sort_order, c.id)
    from public.preventive_work_order_checkpoint c
    where c.work_order_id = target_order
  ), '[]'::jsonb);
end;
$$;

create or replace function public.scan_patrol_checkpoint_qr(
  target_order uuid,
  scanned_code text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  clean_code text := btrim(coalesce(scanned_code, ''));
  matched public.preventive_work_order_checkpoint%rowtype;
  next_order integer;
begin
  if clean_code = '' then
    raise exception 'Scan a valid checkpoint QR code.' using errcode = '23514';
  end if;
  if not exists (
    select 1 from public.preventive_work_order o
    where o.id = target_order
      and o.worker_id = (select auth.uid())
      and o.cancelled_at is null
      and o.status = 'in_progress'
  ) then
    raise exception 'Start this patrol work order before scanning checkpoints.' using errcode = '23514';
  end if;

  select c.* into matched
  from public.preventive_work_order_checkpoint c
  where c.work_order_id = target_order
    and (
      lower(btrim(c.qr_code)) = lower(clean_code)
      or lower(c.checkpoint_key) = lower(clean_code)
      or (c.facility_id is not null and lower(c.facility_id::text) = lower(clean_code))
    )
  order by c.sort_order
  limit 1
  for update;

  if not found then
    raise exception 'This QR code does not match any checkpoint on this patrol route.' using errcode = '23514';
  end if;

  if matched.scanned_at is null then
    select coalesce(max(c.scan_order), 0) + 1 into next_order
    from public.preventive_work_order_checkpoint c
    where c.work_order_id = target_order and c.scanned_at is not null;

    update public.preventive_work_order_checkpoint
    set scanned_at = clock_timestamp(),
      scanned_by = (select auth.uid()),
      scan_order = next_order,
      out_of_order = (matched.sort_order <> next_order)
    where id = matched.id;
  end if;

  return public.work_order_patrol_checkpoints(target_order);
end;
$$;

revoke all on function public.work_order_patrol_checkpoints(uuid),
  public.scan_patrol_checkpoint_qr(uuid, text) from public, anon, authenticated;
grant execute on function public.work_order_patrol_checkpoints(uuid),
  public.scan_patrol_checkpoint_qr(uuid, text) to authenticated;

-- 5. Support patrol round_times in adhoc_routine_optimizer_inputs so patrol templates
--    automatically use their route checkpoints without needing generic building/room selection.
drop function if exists public.adhoc_routine_optimizer_inputs(text, uuid[], uuid[], date, date);

create or replace function public.adhoc_routine_optimizer_inputs(
  schedule_kind text,
  template_ids uuid[],
  location_ids uuid[],
  first_date date,
  last_date date,
  round_times time[] default '{}'::time[]
) returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  target_dates date[];
  work_date date;
  items jsonb;
  anchor_facility uuid;
  has_patrol boolean := false;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if schedule_kind is null or schedule_kind not in ('daily', 'weekly', 'monthly')
    or first_date is null or last_date is null or not isfinite(first_date) or not isfinite(last_date)
    or first_date < today or last_date - first_date not between 0 and 30 then
    raise exception 'Choose Daily, Weekly, or Monthly and a valid date range of up to 31 days.' using errcode = '23514';
  end if;
  if coalesce(cardinality(template_ids), 0) = 0 then
    raise exception 'Select a task template.' using errcode = '23514';
  end if;
  if exists (
    select 1 from unnest(template_ids) t(id)
    left join maintenance_api.preventive_task_definition d on d.id = t.id and d.is_active
    where d.id is null or d.schedule_frequency <> schedule_kind
  ) then
    raise exception 'Select only active task templates matching the chosen schedule type.' using errcode = '23514';
  end if;

  select exists (
    select 1 from maintenance_api.preventive_task_definition d
    where d.id = any(template_ids) and jsonb_array_length(d.patrol_checkpoints) > 0
  ) into has_patrol;

  if not has_patrol and coalesce(cardinality(location_ids), 0) = 0 then
    raise exception 'Select at least one location.' using errcode = '23514';
  end if;

  if schedule_kind = 'daily' then
    select array_agg(first_date + n order by n) into target_dates
    from generate_series(0, last_date - first_date) n;
  elsif schedule_kind = 'weekly' then
    select array_agg(bucket_day order by bucket_day) into target_dates
    from (
      select distinct on ((d - first_date) / 7) d as bucket_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by (d - first_date) / 7, case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) w;
  else
    select array_agg(month_day order by month_day) into target_dates
    from (
      select distinct on (date_trunc('month', d)) d as month_day
      from (select first_date + n as d from generate_series(0, last_date - first_date) n) all_days
      order by date_trunc('month', d), case when extract(isodow from d) = 7 then 1 else 0 end, d
    ) m;
  end if;

  if has_patrol and coalesce(cardinality(location_ids), 0) = 0 then
    select f.id into anchor_facility
    from public.preventive_facility f
    where f.is_active and f.parent_id is null
    order by case when lower(f.name) like '%arena%' then 0 else 1 end, f.name, f.id
    limit 1;

    if anchor_facility is null then
      raise exception 'Add at least one active campus building in Facilities first.' using errcode = '23514';
    end if;

    if coalesce(cardinality(round_times), 0) > 0 then
      select coalesce(jsonb_agg(jsonb_build_object(
        'task_id', d.id::text || '|' || anchor_facility::text || '|' || to_char(rt, 'HH24:MI'),
        'template_id', d.id,
        'facility_id', anchor_facility,
        'earliest', (extract(hour from rt)::integer * 60 + extract(minute from rt)::integer),
        'cutoff', least(1440, (extract(hour from rt)::integer * 60 + extract(minute from rt)::integer) + coalesce(d.duration_minutes, 60)),
        'allow_space_overlap', true
      ) order by rt, d.id), '[]'::jsonb) into items
      from maintenance_api.preventive_task_definition d
      cross join unnest(round_times) rt
      where d.id = any(template_ids);
    else
      select coalesce(jsonb_agg(jsonb_build_object(
        'task_id', d.id::text || '|' || anchor_facility::text,
        'template_id', d.id,
        'facility_id', anchor_facility,
        'earliest', 0,
        'cutoff', 1440,
        'allow_space_overlap', true
      ) order by d.id), '[]'::jsonb) into items
      from maintenance_api.preventive_task_definition d
      where d.id = any(template_ids);
    end if;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
      'task_id', d.id::text || '|' || l.id::text,
      'template_id', d.id,
      'facility_id', l.id,
      'earliest', 0,
      'cutoff', 1440,
      'allow_space_overlap', false
    ) order by d.id, l.id), '[]'::jsonb) into items
    from (select distinct unnest(template_ids) as id) d
    cross join (select distinct unnest(location_ids) as id) l;
  end if;

  foreach work_date in array coalesce(target_dates, '{}'::date[])
  loop
    return next uni360_private.build_day_optimizer_snapshot(work_date, items);
  end loop;
end;
$$;
revoke all on function public.adhoc_routine_optimizer_inputs(text, uuid[], uuid[], date, date, time[]) from public, anon, authenticated;
grant execute on function public.adhoc_routine_optimizer_inputs(text, uuid[], uuid[], date, date, time[]) to authenticated;

notify pgrst, 'reload schema';
commit;
