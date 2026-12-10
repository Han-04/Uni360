-- Link Security Patrol checkpoints 1-to-1 with individual campus facilities and their
-- Facility QR (maintenance_api.corrective_site) + enforce GPS radius on checkpoint scan.
begin;

-- 1. Admin helper RPC: list active top-level campus facilities with their Facility QR & radius.
create or replace function public.patrol_checkpoint_facilities()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id,
      'name', f.name,
      'qr_code', case when s.qr_token is not null then 'uni360:' || s.qr_token::text else null end,
      'radius_m', s.radius_m,
      'has_qr', (s.qr_token is not null)
    ) order by f.name, f.id)
    from public.preventive_facility f
    left join maintenance_api.corrective_site s on s.facility_id = f.id
    where f.parent_id is null
      and f.is_active
      and not (f.metadata @> '{"arena_replaced": true}'::jsonb or f.metadata @> '{"catalog_removed": true}'::jsonb)
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.patrol_checkpoint_facilities() from public, anon, authenticated;
grant execute on function public.patrol_checkpoint_facilities() to authenticated;

-- 2. Replace combined patrol checkpoints on active Security Patrol templates with
--    1-to-1 individual campus facilities linked via facility_id (and live Facility QR when set up).
with desired(sort_order, key_slug, facility_name, map_x, map_y) as (
  values
    (1,  'cp-arena',            'TARUMT Arena',               0.375, 0.520),
    (2,  'cp-block-a',          'Block A',                    0.205, 0.595),
    (3,  'cp-block-b',          'Block B',                    0.225, 0.655),
    (4,  'cp-red-bricks',       'Red Bricks Cafeteria',       0.095, 0.515),
    (5,  'cp-block-d',          'Block D',                    0.195, 0.365),
    (6,  'cp-block-p',          'Block P',                    0.195, 0.305),
    (7,  'cp-block-q',          'Block Q',                    0.265, 0.220),
    (8,  'cp-library',          'Library',                    0.295, 0.340),
    (9,  'cp-sports-complex',   'Block UA (Sports Complex)',  0.495, 0.285),
    (10, 'cp-hostel-courtyard', 'Hostel Courtyard',           0.745, 0.195),
    (11, 'cp-block-sa',         'Block SA',                   0.840, 0.460),
    (12, 'cp-tan-siew-sin',     'Bangunan Tan Siew Sin',      0.465, 0.440)
), resolved as (
  select
    row_number() over (order by d.sort_order) as ord,
    d.key_slug,
    f.id as facility_id,
    f.name as label,
    d.map_x,
    d.map_y,
    coalesce('uni360:' || s.qr_token::text, 'uni360:patrol-checkpoint:' || d.key_slug) as qr_code
  from desired d
  join public.preventive_facility f
    on lower(btrim(f.name)) = lower(d.facility_name)
   and f.parent_id is null
   and f.is_active
   and not (f.metadata @> '{"arena_replaced": true}'::jsonb or f.metadata @> '{"catalog_removed": true}'::jsonb)
  left join maintenance_api.corrective_site s on s.facility_id = f.id
), payload as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.key_slug,
    'order', r.ord,
    'label', r.label,
    'x', r.map_x,
    'y', r.map_y,
    'facility_id', r.facility_id,
    'qr_code', r.qr_code
  ) order by r.ord), '[]'::jsonb) as checkpoints
  from resolved r
)
update uni360_data.maintenance_template t
set patrol_checkpoints = p.checkpoints
from payload p
where t.record_kind = 'preventive_task_definition'
  and t.is_active
  and lower(btrim(t.title)) like '%patrol%'
  and jsonb_array_length(p.checkpoints) > 0;

-- 3. Snapshot work-order checkpoints using the linked facility's live Facility QR when available.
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
      coalesce(f.name, nullif(btrim(cp->>'label'), ''), 'Checkpoint ' || ord::text),
      greatest(0::double precision, least(1::double precision, coalesce((cp->>'x')::double precision, 0.5))),
      greatest(0::double precision, least(1::double precision, coalesce((cp->>'y')::double precision, 0.5))),
      linked.fid,
      coalesce(
        case when s.qr_token is not null then 'uni360:' || s.qr_token::text else null end,
        nullif(btrim(cp->>'qr_code'), ''),
        'uni360:patrol-checkpoint:' || coalesce(nullif(btrim(cp->>'id'), ''), 'cp-' || ord::text)
      )
    from jsonb_array_elements(checkpoints) with ordinality as elem(cp, ord)
    cross join lateral (
      select case
        when nullif(btrim(cp->>'facility_id'), '') ~* '^[0-9a-f-]{36}$'
        then (cp->>'facility_id')::uuid
        else null
      end as fid
    ) linked
    left join public.preventive_facility f on f.id = linked.fid
    left join maintenance_api.corrective_site s on s.facility_id = linked.fid
    on conflict (work_order_id, checkpoint_key) do nothing;
  end if;
  return new;
end;
$$;

-- 4. Return live Facility QR & radius when reading a work order's patrol checkpoints.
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
      'qr_code', coalesce(case when s.qr_token is not null then 'uni360:' || s.qr_token::text else null end, c.qr_code),
      'radius_m', s.radius_m,
      'has_facility_qr', (s.qr_token is not null),
      'scanned_at', c.scanned_at,
      'scan_order', c.scan_order,
      'out_of_order', c.out_of_order
    ) order by c.sort_order, c.id)
    from public.preventive_work_order_checkpoint c
    left join maintenance_api.corrective_site s on s.facility_id = c.facility_id
    where c.work_order_id = target_order
  ), '[]'::jsonb);
end;
$$;

-- 5. Verify both the Facility QR token AND the facility's configured GPS check-in radius.
drop function if exists public.scan_patrol_checkpoint_qr(uuid, text);

create or replace function public.scan_patrol_checkpoint_qr(
  target_order uuid,
  scanned_code text,
  latitude double precision default null,
  longitude double precision default null,
  accuracy double precision default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  clean_code text := btrim(coalesce(scanned_code, ''));
  matched public.preventive_work_order_checkpoint%rowtype;
  site_facility uuid;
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
  left join maintenance_api.corrective_site s on s.facility_id = c.facility_id
  where c.work_order_id = target_order
    and (
      (s.qr_token is not null and lower('uni360:' || s.qr_token::text) = lower(clean_code))
      or (s.qr_token is null and lower(btrim(c.qr_code)) = lower(clean_code))
      or (s.qr_token is null and lower(c.checkpoint_key) = lower(clean_code))
    )
  order by c.sort_order
  limit 1
  for update of c;

  if not found then
    raise exception 'This QR code does not match any checkpoint on this patrol route.' using errcode = '23514';
  end if;

  if matched.facility_id is not null then
    select s.facility_id into site_facility
    from maintenance_api.corrective_site s
    where s.facility_id = matched.facility_id;
  end if;

  -- Enforce the linked Facility QR's configured GPS radius when a site is configured.
  if site_facility is not null then
    if latitude is null or longitude is null then
      raise exception 'Enable location services to verify you are within the facility check-in radius.' using errcode = '23514';
    end if;
    perform uni360_private.corrective_geofence(
      site_facility,
      latitude,
      longitude,
      coalesce(accuracy, 20)
    );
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

revoke all on function public.scan_patrol_checkpoint_qr(uuid, text, double precision, double precision, double precision)
  from public, anon, authenticated;
grant execute on function public.scan_patrol_checkpoint_qr(uuid, text, double precision, double precision, double precision)
  to authenticated;

notify pgrst, 'reload schema';
commit;
