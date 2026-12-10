begin;

create or replace function uni360_private.admin_facility_work_qr(target_facility uuid)
returns text language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return (select 'uni360:' || qr_token::text from maintenance_api.corrective_site
    where facility_id = target_facility);
end;
$$;

create function uni360_private.scan_work_order_qr(target_order uuid, scanned_code text, gps_fix jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  order_row public.preventive_work_order%rowtype;
  scanned_facility uuid;
  checkpoint record;
  scan_time timestamptz;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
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
  if scanned_code is null or scanned_code !~ '^uni360:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    raise exception 'Scan the Uni360 work verification QR displayed at the facility.' using errcode = '23514';
  end if;
  select q.facility_id into scanned_facility from maintenance_api.corrective_site q
  where q.qr_token = substring(scanned_code from 8)::uuid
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
  if (gps_fix->>'fix_at')::timestamptz is null
      or (gps_fix->>'fix_at')::timestamptz not between
        scan_time - interval '2 minutes' and scan_time + interval '15 seconds' then
    raise exception 'Get a fresh GPS reading and scan again.' using errcode = '23514';
  end if;
  perform uni360_private.corrective_geofence(
    scanned_facility, (gps_fix->>'latitude')::double precision,
    (gps_fix->>'longitude')::double precision, (gps_fix->>'accuracy')::double precision
  );
  insert into uni360_private.work_order_qr_scan(work_order_id, worker_id, facility_id, facility_path, sequence, scanned_at)
  select target_order, actor, scanned_facility, checkpoint.facility_path,
    coalesce(max(s.sequence), 0) + 1, scan_time
  from uni360_private.work_order_qr_scan s where s.work_order_id = target_order and s.worker_id = actor;
  return uni360_private.work_order_qr_checks(target_order);
end;
$$;

create function public.scan_work_order_qr(target_order uuid, scanned_code text, gps_fix jsonb)
returns jsonb language sql security invoker set search_path = ''
as $$ select uni360_private.scan_work_order_qr(target_order, scanned_code, gps_fix); $$;

revoke execute on function public.scan_work_order_qr(uuid,text),
  uni360_private.scan_work_order_qr(uuid,text) from public, anon, authenticated;
revoke all on function public.scan_work_order_qr(uuid,text,jsonb),
  uni360_private.scan_work_order_qr(uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.scan_work_order_qr(uuid,text,jsonb),
  uni360_private.scan_work_order_qr(uuid,text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
