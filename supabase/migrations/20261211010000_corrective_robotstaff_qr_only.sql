begin;

create function uni360_private.corrective_demo_qr_only()
returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (
    select 1 from public.account a
    join public.worker_profile w on w.worker_id = a.user_id
    where a.user_id = auth.uid() and a.role = 'worker'
      and lower(btrim(w.employment_status)) = 'demo'
      and a.employee_id in (
        'ROBOTSTAFF-01', 'ROBOTSTAFF-02', 'ROBOTSTAFF-03',
        'ROBOTSTAFF-04', 'ROBOTSTAFF-05'
      )
  );
$$;

revoke all on function uni360_private.corrective_demo_qr_only() from public, anon, authenticated;

-- QR-only visits have no GPS measurements. Require the pair together.
alter table uni360_data.maintenance_execution
  drop constraint shape_corrective_visit,
  add constraint shape_corrective_visit check (
    record_kind <> 'corrective_visit' or (
      incident_id is not null and attempt is not null and worker_id is not null
      and check_in_at is not null and checklist_checked is not null
      and (accuracy_m is null) = (distance_m is null)
      and actual_minutes is null and completed_at is null
      and latitude is null and longitude is null and photo_path is null
      and position_attempt is null and position_incident_id is null
      and work_order_id is null
    )
  );

CREATE OR REPLACE FUNCTION uni360_private.corrective_location(target uuid, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  facility uuid;
  accuracy double precision := (payload->>'accuracy')::double precision;
begin
  select facility_id into facility from public.corrective_incident where id = target and worker_id = auth.uid()
    and status = 'acknowledged' and public.can_read_own_workforce(worker_id);
  if not found then raise exception 'This assignment is unavailable for check-in.' using errcode = '42501'; end if;
  if uni360_private.corrective_demo_qr_only() then
    return jsonb_build_object('qr_only', true);
  end if;
  if payload->'check_mode' = 'true'::jsonb then
    return jsonb_build_object('qr_only', false);
  end if;
  return jsonb_build_object('distance_m', uni360_private.corrective_geofence(facility,
    (payload->>'latitude')::double precision, (payload->>'longitude')::double precision, accuracy),
    'accuracy_m', accuracy);
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_worker(target uuid, command text, payload jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  item public.corrective_incident%rowtype;
  token uuid;
  qr_only boolean;
  lat double precision := (payload->>'latitude')::double precision;
  lon double precision := (payload->>'longitude')::double precision;
  accuracy double precision := (payload->>'accuracy')::double precision;
  distance double precision;
  photo text := payload->>'photo';
  checked integer[];
  note text := btrim(coalesce(payload->>'notes', ''));
  result text;
begin
  if command in ('check_in','start') then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;
  select * into item from public.corrective_incident where id = target and worker_id = auth.uid()
    and public.can_read_own_workforce(worker_id) for update;
  if not found then raise exception 'This assignment is unavailable to your account.' using errcode = '42501'; end if;
  if command = 'acknowledge' and item.status in ('assigned','rework','acknowledged') then
    if item.status = 'acknowledged' then return item.status; end if;
    result := 'acknowledged';
    perform uni360_private.corrective_log(target, case when item.status = 'rework' then 'Rework acknowledged'
      else 'Assignment acknowledged' end, left(note, 2000));
  elsif command = 'check_in' and item.status in ('acknowledged','checked_in','in_progress') then
    if item.status <> 'acknowledged' then return item.status; end if;
    if not exists (select 1 from uni360_private.corrective_candidates(target) c where c.worker_id = auth.uid()) then
      raise exception 'Your shift, qualifications or current work conflicts with this visit. Contact dispatch.';
    end if;
    qr_only := uni360_private.corrective_demo_qr_only();
    if not qr_only then
      distance := uni360_private.corrective_geofence(item.facility_id, lat, lon, accuracy);
    end if;
    select qr_token into token from maintenance_api.corrective_site where facility_id = item.facility_id;
    if token is null or payload->>'qr' is distinct from 'uni360:' || token::text then
      raise exception 'This QR code does not match the assigned facility.';
    end if;
    insert into maintenance_api.corrective_visit (incident_id, attempt, worker_id, accuracy_m, distance_m)
      values (target, item.attempt, auth.uid(), case when not qr_only then accuracy end, distance);
    if not qr_only then
      insert into maintenance_api.corrective_position (incident_id, attempt, latitude, longitude)
        values (target, item.attempt, lat, lon);
    end if;
    result := 'checked_in';
    perform uni360_private.corrective_log(target, case when qr_only
      then 'Facility QR verified (RobotStaff demo)' else 'Geofence and QR verified' end);
  elsif command = 'start' and item.status in ('checked_in','in_progress') then
    if item.status = 'in_progress' then return item.status; end if;
    if not exists (select 1 from uni360_private.corrective_candidates(target) c where c.worker_id = auth.uid()) then
      raise exception 'Your shift or current work conflicts with this visit. Contact dispatch.';
    end if;
    update maintenance_api.corrective_visit set started_at = now() where incident_id = target and attempt = item.attempt;
    if not found then raise exception 'Verify the facility check-in before starting work.'; end if;
    result := 'in_progress';
    perform uni360_private.corrective_log(target, 'Work started');
  elsif command = 'request_help' and item.status in ('assigned','acknowledged','checked_in','in_progress','submitted','rework') then
    if char_length(note) not between 3 and 2000 then raise exception 'Enter a message of 3 to 2000 characters.'; end if;
    perform uni360_private.corrective_log(target, 'Worker requested assistance', note);
    update public.corrective_incident set updated_at = now() where id = target;
    return item.status;
  elsif command = 'photo' and item.status = 'in_progress' then
    if exists (select 1 from maintenance_api.corrective_photo where path = photo and incident_id = target and attempt = item.attempt) then
      return item.status;
    end if;
    if not uni360_private.corrective_owned_photo(photo, target, 'work') then raise exception 'The photograph could not be verified.'; end if;
    if (select count(*) from maintenance_api.corrective_photo where incident_id = target and attempt = item.attempt) >= 5 then
      raise exception 'This visit already has five photographs.';
    end if;
    insert into maintenance_api.corrective_photo (path, incident_id, attempt) values (photo, target, item.attempt);
    return item.status;
  elsif command = 'checklist' and item.status = 'in_progress' then
    select array(select distinct value::integer from jsonb_array_elements_text(payload->'checked') order by value::integer) into checked;
    if exists (select 1 from unnest(checked) n where n < 0 or n >= cardinality(item.checklist)) then
      raise exception 'The checklist contains an invalid item.';
    end if;
    update maintenance_api.corrective_visit set checklist_checked = checked where incident_id = target and attempt = item.attempt;
    return item.status;
  elsif command = 'draft' and item.status = 'in_progress' then
    if char_length(note) > 2000 then raise exception 'Keep draft notes within 2000 characters.'; end if;
    update maintenance_api.corrective_visit set notes = nullif(note, '') where incident_id = target and attempt = item.attempt;
    return item.status;
  elsif command = 'submit' and item.status in ('in_progress','submitted') then
    if item.status = 'submitted' then return item.status; end if;
    if not exists (select 1 from maintenance_api.corrective_visit v where v.incident_id = target and v.attempt = item.attempt
      and cardinality(v.checklist_checked) = cardinality(item.checklist)) then raise exception 'Complete every checklist item.'; end if;
    if not exists (select 1 from maintenance_api.corrective_photo where incident_id = target and attempt = item.attempt) then
      raise exception 'Capture at least one completion photograph.';
    end if;
    if payload->>'confirmed' is distinct from 'true' then
      raise exception 'Confirm that the checklist was completed correctly.';
    end if;
    if char_length(note) not between 3 and 2000 then
      raise exception 'Enter completion notes of 3 to 2000 characters.';
    end if;
    update maintenance_api.corrective_visit set notes = note, submitted_at = now()
      where incident_id = target and attempt = item.attempt;
    result := 'submitted';
    perform uni360_private.corrective_log(target, 'Evidence submitted');
  else
    raise exception 'Refresh the assignment before trying this action.';
  end if;
  update public.corrective_incident set status = result, updated_at = now(),
    due_at = case when command in ('check_in','start') then now() + interval '1 hour' else due_at end where id = target;
  return result;
end;
$function$;

commit;
