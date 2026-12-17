-- Automatically sync patrol checkpoint QR scans into uni360_private.work_order_qr_scan
-- so scanning a patrol checkpoint satisfies both patrol verification and the work order's
-- Facility QR check-in requirement in one scan.
begin;

-- 1. Backfill any already-scanned patrol checkpoints into work_order_qr_scan so
--    in-progress patrol orders can be submitted immediately.
insert into uni360_private.work_order_qr_scan (
  work_order_id,
  worker_id,
  facility_id,
  facility_path,
  sequence,
  scanned_at
)
select
  c.work_order_id,
  o.worker_id,
  chk.facility_id,
  chk.facility_path,
  coalesce((
    select max(s.sequence)
    from uni360_private.work_order_qr_scan s
    where s.work_order_id = c.work_order_id
      and s.worker_id = o.worker_id
  ), 0) + row_number() over (
    partition by c.work_order_id, o.worker_id
    order by c.scan_order nulls last, c.sort_order, chk.checkpoint_position
  ),
  c.scanned_at
from public.preventive_work_order_checkpoint c
join public.preventive_work_order o
  on o.id = c.work_order_id
  and o.cancelled_at is null
  and o.worker_id is not null
cross join lateral uni360_private.work_order_qr_checkpoints(c.work_order_id) chk
where c.scanned_at is not null
  and (
    c.facility_id = chk.facility_id
    or lower(btrim(c.label)) = lower(btrim(chk.facility_path))
  )
  and not exists (
    select 1
    from uni360_private.work_order_qr_scan existing
    where existing.work_order_id = c.work_order_id
      and existing.worker_id = o.worker_id
      and existing.facility_id = chk.facility_id
  )
on conflict (work_order_id, worker_id, facility_id) do nothing;

-- 2. Update scan_patrol_checkpoint_qr to automatically record the matching
--    work_order_qr_scan row inside the same transaction.
create or replace function public.scan_patrol_checkpoint_qr(
  target_order uuid,
  scanned_code text,
  latitude double precision default null,
  longitude double precision default null,
  accuracy double precision default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  clean_code text := btrim(coalesce(scanned_code, ''));
  matched public.preventive_work_order_checkpoint%rowtype;
  site_facility uuid;
  resolved_facility uuid;
  next_order integer;
  scan_time timestamptz := clock_timestamp();
  qr_checkpoint record;
begin
  if clean_code = '' then
    raise exception 'Scan a valid checkpoint QR code.' using errcode = '23514';
  end if;
  if not exists (
    select 1 from public.preventive_work_order o
    where o.id = target_order
      and o.worker_id = actor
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

  resolved_facility := coalesce(matched.facility_id, site_facility);

  if matched.scanned_at is null then
    select coalesce(max(c.scan_order), 0) + 1 into next_order
    from public.preventive_work_order_checkpoint c
    where c.work_order_id = target_order and c.scanned_at is not null;

    update public.preventive_work_order_checkpoint
    set scanned_at = scan_time,
      scanned_by = actor,
      scan_order = next_order,
      out_of_order = (matched.sort_order <> next_order),
      facility_id = resolved_facility
    where id = matched.id;
  else
    scan_time := matched.scanned_at;
  end if;

  -- Sync the matching target facility QR check-in in uni360_private.work_order_qr_scan
  -- so the worker never has to scan the same facility twice to unlock submission.
  for qr_checkpoint in
    select chk.facility_id, chk.facility_path
    from uni360_private.work_order_qr_checkpoints(target_order) chk
    where (resolved_facility is not null and chk.facility_id = resolved_facility)
       or lower(btrim(chk.facility_path)) = lower(btrim(matched.label))
  loop
    insert into uni360_private.work_order_qr_scan (
      work_order_id,
      worker_id,
      facility_id,
      facility_path,
      sequence,
      scanned_at
    )
    select
      target_order,
      actor,
      qr_checkpoint.facility_id,
      qr_checkpoint.facility_path,
      coalesce(max(s.sequence), 0) + 1,
      scan_time
    from uni360_private.work_order_qr_scan s
    where s.work_order_id = target_order
      and s.worker_id = actor
    on conflict (work_order_id, worker_id, facility_id) do nothing;
  end loop;

  return public.work_order_patrol_checkpoints(target_order);
end;
$$;

revoke all on function public.scan_patrol_checkpoint_qr(uuid, text, double precision, double precision, double precision)
  from public, anon, authenticated;
grant execute on function public.scan_patrol_checkpoint_qr(uuid, text, double precision, double precision, double precision)
  to authenticated;

notify pgrst, 'reload schema';
commit;
