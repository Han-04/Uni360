-- Backfill missing facility_id on existing patrol templates and work-order checkpoints
-- by matching checkpoint label to active campus facilities, and harden scan_patrol_checkpoint_qr
-- so Facility QR codes always match even if facility_id was not populated at snapshot time.
begin;

-- 1. Backfill facility_id and qr_code on existing work-order checkpoints where facility_id is null.
update public.preventive_work_order_checkpoint c
set
  facility_id = f.id,
  qr_code = coalesce('uni360:' || s.qr_token::text, c.qr_code)
from public.preventive_facility f
left join maintenance_api.corrective_site s on s.facility_id = f.id
where c.facility_id is null
  and f.parent_id is null
  and f.is_active
  and not (f.metadata @> '{"arena_replaced": true}'::jsonb or f.metadata @> '{"catalog_removed": true}'::jsonb)
  and lower(btrim(f.name)) = lower(btrim(c.label));

-- 2. Backfill facility_id and live Facility QR on any active template's patrol_checkpoints JSON.
update uni360_data.maintenance_template t
set patrol_checkpoints = (
  select coalesce(jsonb_agg(
    case
      when matched.id is not null then
        cp || jsonb_build_object(
          'facility_id', matched.id,
          'qr_code', coalesce('uni360:' || matched.qr_token::text, cp->>'qr_code')
        )
      else cp
    end
    order by ord
  ), '[]'::jsonb)
  from jsonb_array_elements(t.patrol_checkpoints) with ordinality as elem(cp, ord)
  left join lateral (
    select f.id, s.qr_token
    from public.preventive_facility f
    left join maintenance_api.corrective_site s on s.facility_id = f.id
    where f.parent_id is null
      and f.is_active
      and not (f.metadata @> '{"arena_replaced": true}'::jsonb or f.metadata @> '{"catalog_removed": true}'::jsonb)
      and (
        (nullif(btrim(cp->>'facility_id'), '') ~* '^[0-9a-f-]{36}$' and f.id = (cp->>'facility_id')::uuid)
        or lower(btrim(f.name)) = lower(btrim(coalesce(cp->>'label', '')))
      )
    order by case when nullif(btrim(cp->>'facility_id'), '') ~* '^[0-9a-f-]{36}$' and f.id = (cp->>'facility_id')::uuid then 0 else 1 end
    limit 1
  ) matched on true
)
where t.record_kind = 'preventive_task_definition'
  and t.is_active
  and jsonb_typeof(t.patrol_checkpoints) = 'array'
  and jsonb_array_length(t.patrol_checkpoints) > 0;

-- 3. Harden scan_patrol_checkpoint_qr to resolve Facility QR by facility_id OR facility name.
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
  left join public.preventive_facility f
    on (
      (c.facility_id is not null and f.id = c.facility_id)
      or (
        c.facility_id is null
        and f.parent_id is null
        and f.is_active
        and lower(btrim(f.name)) = lower(btrim(c.label))
      )
    )
  left join maintenance_api.corrective_site s on s.facility_id = coalesce(c.facility_id, f.id)
  where c.work_order_id = target_order
    and (
      (s.qr_token is not null and lower('uni360:' || s.qr_token::text) = lower(clean_code))
      or lower(btrim(c.qr_code)) = lower(clean_code)
      or (s.qr_token is null and lower(c.checkpoint_key) = lower(clean_code))
    )
  order by c.sort_order
  limit 1
  for update of c;

  if not found then
    raise exception 'This QR code does not match any checkpoint on this patrol route.' using errcode = '23514';
  end if;

  select s.facility_id into site_facility
  from public.preventive_facility f
  join maintenance_api.corrective_site s on s.facility_id = f.id
  where (matched.facility_id is not null and f.id = matched.facility_id)
     or (
       matched.facility_id is null
       and f.parent_id is null
       and f.is_active
       and lower(btrim(f.name)) = lower(btrim(matched.label))
     )
  limit 1;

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
      out_of_order = (matched.sort_order <> next_order),
      facility_id = coalesce(facility_id, site_facility)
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
