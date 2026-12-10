-- Run after the consolidation with a database administrator connection.
-- All test users and maintenance records are rolled back.
begin;

set local plpgsql.check_asserts = on;

do $$
declare
  facility uuid := gen_random_uuid();
  manager uuid := gen_random_uuid();
  technician uuid := gen_random_uuid();
  reporter uuid := gen_random_uuid();
  incident uuid := gen_random_uuid();
  template uuid;
  assignment uuid;
  required_skill uuid;
  task maintenance_api.preventive_work_order%rowtype;
  draft jsonb;
  work_date date := (now() at time zone 'Asia/Kuala_Lumpur')::date + 1;
  original_start timestamptz;
  release_at timestamptz;
  picture text;
  discarded_picture text;
  video text;
  replacement_photo text;
  replacement_video text;
  notification bigint;
  read_at timestamptz;
  location_checks jsonb;
  score_month date := date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur')::date;
  score_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  monthly_score jsonb;
  attendance_overview jsonb;
  second_facility uuid := gen_random_uuid();
  asset_facility uuid := gen_random_uuid();
  work_qr text;
  second_qr text;
  qr_checks jsonb;
  qr_order uuid;
  gps_fix jsonb := jsonb_build_object('latitude', 3.2162, 'longitude', 101.7298, 'accuracy', 12, 'fix_at', now());
begin
  assert to_regclass('uni360_data.maintenance_template') is not null
    and to_regclass('uni360_data.maintenance_scope') is not null
    and to_regclass('uni360_data.maintenance_execution') is not null
    and to_regclass('uni360_data.maintenance_activity') is not null,
    'Expected the shared maintenance tables.';
  assert not has_schema_privilege('anon', 'maintenance_api', 'USAGE');
  assert not has_schema_privilege('anon', 'uni360_data', 'USAGE');
  assert not has_table_privilege('anon', 'maintenance_api.preventive_work_evidence', 'SELECT');
  assert not has_table_privilege('authenticated', 'uni360_private.preventive_location_check', 'SELECT');
  assert not has_function_privilege('anon', 'public.admin_work_order_location_checks(uuid)', 'EXECUTE');
  assert not has_table_privilege('anon', 'maintenance_api.corrective_notification', 'SELECT');
  assert not has_column_privilege('authenticated', 'maintenance_api.corrective_notification', 'recipient_id', 'UPDATE');
  assert not has_column_privilege('authenticated', 'maintenance_api.preventive_work_completion', 'notes', 'UPDATE');
  assert not exists (select 1 from information_schema.columns
    where table_schema = 'maintenance_api' and table_name = 'worker_certification' and column_name = 'expiry_date');
  assert (select count(*) = 2 from storage.buckets
    where id in ('preventive-work-evidence', 'corrective-evidence') and not public);
  assert exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime'
    and schemaname = 'uni360_data' and tablename = 'maintenance_activity');

  if extract(isodow from work_date) = 7 then work_date := work_date + 1; end if;
  original_start := (work_date + time '10:00') at time zone 'Asia/Kuala_Lumpur';
  release_at := original_start + interval '30 minutes';

  insert into auth.users(id, aud, role, email)
  select id, 'authenticated', 'authenticated', id || '@maintenance-test.invalid'
  from unnest(array[manager, technician, reporter]) as fixture(id);
  insert into public.account(user_id, employee_id, full_name, role) values
    (manager, upper(manager::text), 'Maintenance Test Manager', 'administrator'),
    (technician, upper(technician::text), 'Maintenance Test Technician', 'worker'),
    (reporter, upper(reporter::text), 'Maintenance Test Reporter', 'reporter');
  insert into public.preventive_facility(id, name, facility_type)
  values (facility, 'Shared test facility', 'building');
  insert into public.preventive_facility(id, name, facility_type)
  values (second_facility, 'Second test checkpoint', 'building');
  insert into public.preventive_facility(id, parent_id, name, facility_type)
  values (asset_facility, facility, 'Test light', 'asset');
  update public.worker_profile set job_role = 'Plumber',
    employment_status = 'active' where worker_id = technician;
  insert into public.corrective_incident(id, facility_id, facility_name, category,
    title, description, location_detail, urgency, reporter_id, reporter_name, worker_id, worker_name,
    status, due_at, checklist)
  values (incident, facility, 'Shared test facility', 'Plumbing', 'Test corrective reservation',
    'Plumbing repair for the shared scheduling test.', 'Ground floor', 'High', reporter,
    'Maintenance Test Reporter', technician, 'Maintenance Test Technician', 'assigned', release_at, '{}');
  insert into maintenance_api.corrective_notification(incident_id, recipient_id, title, incident_title)
  values (incident, technician, 'Test assignment', 'Shared maintenance test') returning id into notification;

  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claim.sub', manager::text, true);
  perform public.corrective_configure_site(facility, '{"latitude":3.2162,"longitude":101.7298,"radius_m":60}');
  perform public.corrective_configure_site(second_facility, '{"latitude":3.2162,"longitude":101.7298,"radius_m":60}');
  work_qr := public.admin_facility_work_qr(facility);
  second_qr := public.admin_facility_work_qr(second_facility);
  assert work_qr like 'uni360:%' and work_qr <> second_qr;
  assert public.admin_facility_work_qr(asset_facility) is null;
  assignment := public.add_worker_skill(technician, 'Maintenance test ' || facility);
  assert public.add_worker_skill(technician, 'Maintenance test ' || facility) = assignment,
    'Adding the same worker skill should be idempotent.';
  select s.skill_id into strict required_skill from maintenance_api.worker_skill s where s.worker_skill_id = assignment;
  insert into maintenance_api.worker_certification(worker_id, certification_name, verified)
    values (technician, 'Test certificate', true);
  update maintenance_api.worker_certification set certification_no = 'CERT-TEST'
    where worker_id = technician and certification_name = 'Test certificate';
  assert found, 'An administrator must be able to edit a certificate.';
  insert into maintenance_api.worker_availability(worker_id, availability, shift_start, shift_end, availability_status, leave_status)
    values (technician, 'Scheduled', original_start - interval '2 hours', release_at + interval '3 hours', 'Available', 'None');
  insert into maintenance_api.preventive_task_definition(title, instructions, category, required_job_role, required_skill_id, checklist)
    values ('Inspect valves', 'Inspect the isolation valves.', 'Plumbing', 'Plumber', required_skill,
      array['Check valve', 'Check for leaks'])
    returning id into template;

  draft := public.review_preventive_range(array[facility], template, 'daily', work_date, work_date, array[time '10:00'], 30);
  assert (draft->'rows'->0->>'worker_id')::uuid = technician, 'Scheduler did not use the shared worker, skill and shift.';
  assert (draft->'rows'->0->>'starts')::timestamptz = release_at, 'Scheduler draft overlaps a Corrective reservation.';
  assert public.review_preventive_range(array[facility], template, 'daily', work_date, work_date,
    array[time '10:00'], 30, draft->'rows', draft->'warnings') = '1'::jsonb, 'Schedule approval did not create one work order.';

  select o.* into strict task from maintenance_api.preventive_work_order o
    join maintenance_api.preventive_task_plan p on p.id = o.plan_id where p.task_definition_id = template;
  assert task.scheduled_for = release_at;
  assert (select d.id = template from maintenance_api.preventive_task_plan p
    cross join lateral maintenance_api.preventive_task_definition(p) d where p.id = task.plan_id);
  assert (select t.facility_id = facility from maintenance_api.preventive_work_order_target(task) t);
  assert (select maintenance_api.preventive_facility_is_active(f)
    from maintenance_api.preventive_facility f where f.id = facility);
  perform set_config('role', 'none', true);
  begin
    update public.preventive_work_order set scheduled_for = original_start, due_at = release_at where id = task.id;
    raise exception 'Preventive work was allowed to overlap a Corrective reservation.';
  exception when raise_exception then
    if sqlerrm <> 'This preventive work conflicts with an active corrective assignment. Choose a later slot or another worker.' then
      raise;
    end if;
  end;

  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claim.sub', reporter::text, true);
  assert public.mark_corrective_notification_read(notification) is null, 'A reporter can mark another user''s alert.';
  assert not exists (select 1 from public.preventive_work_order where id = task.id);
  assert not exists (select 1 from maintenance_api.preventive_work_order_target(task));

  perform set_config('request.jwt.claim.sub', technician::text, true);
  assert (select count(*) = 1 from maintenance_api.worker_profile w
    cross join lateral maintenance_api.worker_skill(w) ws cross join lateral maintenance_api.skill(ws) s
    where w.worker_id = technician and s.skill_id = required_skill);
  assert (select count(*) = 1 from maintenance_api.worker_profile w
    cross join lateral maintenance_api.worker_certification(w) c
    where w.worker_id = technician and c.verified and c.certification_no = 'CERT-TEST');
  assert (select count(*) = 1 from maintenance_api.worker_profile w
    cross join lateral maintenance_api.worker_availability(w) a where w.worker_id = technician);
  read_at := public.mark_corrective_notification_read(notification);
  assert read_at is not null and public.mark_corrective_notification_read(notification) = read_at;
  begin
    perform public.worker_work_order_action(task.id, 'start');
    raise exception 'The legacy start action bypassed location verification.';
  exception when check_violation then
    if sqlerrm <> 'Verify your campus location to start the task.' then raise; end if;
  end;
  begin
    perform public.preventive_campus_action(task.id, 'start', 3.13, 101.65, 12, now());
    raise exception 'An outside-campus start was accepted.';
  exception when check_violation then
    if sqlerrm not like '%outside the TAR UMT%' then raise; end if;
  end;
  assert (select status = 'assigned' and started_at is null from public.preventive_work_order where id = task.id);
  begin
    perform public.admin_work_order_location_checks(task.id);
    raise exception 'A worker could read administrator GPS evidence.';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claim.sub', manager::text, true);
  assert public.admin_work_order_location_checks(task.id) = '[]'::jsonb;
  perform set_config('request.jwt.claim.sub', technician::text, true);
  assert public.preventive_campus_action(task.id, 'start', 3.2162, 101.7298, 12, now()) = 'in_progress';
  assert (select started_at is not null and location_verified_at is not null from public.preventive_work_order where id = task.id);
  begin
    perform public.scan_work_order_qr(task.id, work_qr, gps_fix);
    raise exception 'A scan before the task window was accepted.';
  exception when check_violation then
    if sqlerrm <> 'Scan the facility QR during the scheduled task time.' then raise; end if;
  end;
  begin
    perform public.admin_facility_work_qr(facility);
    raise exception 'A worker could retrieve the printable QR code.';
  exception when insufficient_privilege then null;
  end;
  begin
    perform set_config('role', 'none', true);
    update public.corrective_incident set due_at = now() - interval '1 minute' where id = incident;
    insert into public.preventive_work_order(schedule_id, worker_id, occurrence_at, scheduled_for, due_at, status, started_at, location_verified_at)
    values (task.schedule_id, technician, now() - interval '10 minutes', now() - interval '10 minutes',
      now() + interval '10 minutes', 'in_progress', now(), now()) returning id into qr_order;
    perform set_config('role', 'authenticated', true);
    begin
      perform public.scan_work_order_qr(qr_order, second_qr, gps_fix);
      raise exception 'A scan of a different facility was accepted.';
    exception when check_violation then
      if sqlerrm not like 'This QR code is for a different facility.%' then raise; end if;
    end;
    perform set_config('role', 'none', true);
    update public.preventive_work_order set requires_patrol_route = true where id = qr_order;
    insert into maintenance_api.preventive_work_order_target(work_order_id, facility_id, facility_name, facility_path)
    values (qr_order, second_facility, 'Second test checkpoint', 'Second test checkpoint');
    insert into uni360_private.work_order_checkpoint_order(work_order_id, facilities)
    values (qr_order, array[facility, second_facility]);
    perform set_config('role', 'authenticated', true);
    begin
      perform public.scan_work_order_qr(qr_order, second_qr, gps_fix);
      raise exception 'A scan out of sequence was accepted.';
    exception when check_violation then
      if sqlerrm not like 'Scan the next checkpoint:%' then raise; end if;
    end;
    begin
      perform public.scan_work_order_qr(qr_order, work_qr, gps_fix || '{"latitude":3.225}');
      raise exception 'A valid QR was accepted outside the saved facility radius.';
    exception when raise_exception then
      if sqlerrm <> 'You are outside the facility geofence.' then raise; end if;
    end;
    qr_checks := public.scan_work_order_qr(qr_order, work_qr, gps_fix);
    assert qr_checks->0 @> '{"sequence":1,"checkpoint_position":1,"facility_path":"Shared test facility"}';
    assert public.scan_work_order_qr(qr_order, work_qr, gps_fix) = qr_checks;
    perform set_config('role', 'none', true);
    begin
      update public.preventive_work_order set status = 'submitted' where id = qr_order;
      raise exception 'A partial patrol was accepted.';
    exception when check_violation then
      if sqlerrm <> 'Scan every patrol checkpoint QR before submitting.' then raise; end if;
    end;
    perform set_config('role', 'authenticated', true);
    qr_checks := public.scan_work_order_qr(qr_order, second_qr, gps_fix);
    assert qr_checks->1 @> '{"sequence":2,"checkpoint_position":2,"facility_path":"Second test checkpoint"}';
    assert (qr_checks->0->>'scanned_at')::timestamptz <= (qr_checks->1->>'scanned_at')::timestamptz;
    perform set_config('request.jwt.claim.sub', manager::text, true);
    assert public.work_order_qr_checks(qr_order) = qr_checks;
    perform set_config('role', 'none', true);
    raise exception 'Roll back the isolated QR fixture.' using errcode = 'ZX001';
  exception when sqlstate 'ZX001' then null;
  end;
  begin
    perform public.worker_work_order_action(task.id, 'check', 0, true);
    raise exception 'A checklist item was checked without evidence.';
  exception when check_violation then
    if sqlerrm <> 'Please provide the evidence.' then raise; end if;
  end;

  picture := technician || '/' || task.id || '/camera-' || replace(gen_random_uuid()::text, '-', '') || '.jpg';
  insert into storage.objects(bucket_id, name, owner_id) values ('preventive-work-evidence', picture, technician::text);
  assert public.worker_work_order_action(task.id, 'attach', item_index => 0, evidence_path => picture) = 'in_progress';
  assert public.worker_work_order_action(task.id, 'attach', item_index => 0, evidence_path => picture) = 'in_progress';
  assert (select count(*) = 1 from maintenance_api.preventive_work_evidence(task) e
    where e.path = picture and e.checklist_item_index = 0);
  assert public.worker_work_order_action(task.id, 'check', 0, true) = 'in_progress';
  discarded_picture := technician || '/' || task.id || '/camera-' || replace(gen_random_uuid()::text, '-', '') || '.jpg';
  insert into storage.objects(bucket_id, name, owner_id)
    values ('preventive-work-evidence', discarded_picture, technician::text);
  begin
    perform public.worker_work_order_action(task.id, 'attach', item_index => 2, evidence_path => discarded_picture);
    raise exception 'Evidence was attached to a nonexistent checklist item.';
  exception when check_violation then
    if sqlerrm <> 'Choose a valid checklist item for the attachment.' then raise; end if;
  end;
  assert public.worker_work_order_action(task.id, 'attach', item_index => 1, evidence_path => discarded_picture) = 'in_progress';
  assert (select count(*) = 1 from maintenance_api.preventive_work_evidence(task) e
    where e.path = discarded_picture and e.checklist_item_index = 1);
  assert public.worker_work_order_action(task.id, 'remove_photo', evidence_path => discarded_picture) = 'in_progress';
  assert public.worker_work_order_action(task.id, 'remove_photo', evidence_path => discarded_picture) = 'in_progress';
  assert (select array_agg(e.path) = array[picture] from maintenance_api.preventive_work_evidence(task) e);

  replacement_photo := technician || '/' || task.id || '/camera-' || replace(gen_random_uuid()::text, '-', '') || '.jpg';
  video := technician || '/' || task.id || '/camera-' || replace(gen_random_uuid()::text, '-', '') || '.mp4';
  replacement_video := technician || '/' || task.id || '/camera-' || replace(gen_random_uuid()::text, '-', '') || '.mp4';
  insert into storage.objects(bucket_id, name, owner_id)
    select 'preventive-work-evidence', path, technician::text
    from unnest(array[replacement_photo, video, replacement_video]) as files(path);
  assert public.worker_work_order_action(task.id, 'attach', item_index => 1, evidence_path => video) = 'in_progress';
  assert public.worker_work_order_action(task.id, 'check', 1, true) = 'in_progress';
  begin
    perform public.worker_work_order_action(task.id, 'replace_evidence', item_index => 0,
      evidence_path => replacement_video, notes => video);
    raise exception 'A replacement was allowed for the wrong checklist item.';
  exception when check_violation then
    if sqlerrm <> 'This attachment has changed. Refresh the work order and try again.' then raise; end if;
  end;
  assert (select count(*) = 1 from maintenance_api.preventive_work_evidence(task) e
    where e.path = video and e.checklist_item_index = 1);
  assert public.worker_work_order_action(task.id, 'replace_evidence', item_index => 0,
    evidence_path => replacement_photo, notes => picture) = 'in_progress';
  assert public.worker_work_order_action(task.id, 'replace_evidence', item_index => 1,
    evidence_path => replacement_video, notes => video) = 'in_progress';
  assert (select count(*) = 2 from maintenance_api.preventive_work_evidence(task) e
    where (e.path, e.checklist_item_index) in ((replacement_photo, 0), (replacement_video, 1)));
  assert not exists (select 1 from maintenance_api.preventive_work_evidence(task) e where e.path in (picture, video));
  assert public.worker_work_order_action(task.id, 'remove_evidence', evidence_path => replacement_video) = 'in_progress';
  assert (select array_agg(e.path) = array[replacement_photo] from maintenance_api.preventive_work_evidence(task) e);
  assert (select checked_items = array[0] from public.preventive_work_order where id = task.id);
  assert public.worker_work_order_action(task.id, 'attach', item_index => 1, evidence_path => replacement_video) = 'in_progress';
  assert public.worker_work_order_action(task.id, 'check', 1, true) = 'in_progress';
  begin
    perform public.preventive_campus_action(task.id, 'submit', 3.2162, 101.7298, 12, now(),
      notes => 'Valves inspected');
    raise exception 'A task was submitted without its facility QR scan.';
  exception when check_violation then
    if sqlerrm <> 'Scan the required facility QR before submitting.' then raise; end if;
  end;
  perform set_config('role', 'none', true);
  -- The fixture is scheduled for a future shift. Its scanner was exercised in the isolated test above.
  insert into uni360_private.work_order_qr_scan(work_order_id, worker_id, facility_id, facility_path, sequence)
  values (task.id, technician, facility, 'Shared test facility', 1);
  perform set_config('role', 'authenticated', true);
  assert public.preventive_campus_action(task.id, 'submit', 3.2162, 101.7298, 12, now(),
    notes => 'Valves inspected') = 'submitted';
  begin
    perform public.worker_work_order_action(task.id, 'remove_evidence', evidence_path => replacement_photo);
    raise exception 'Submitted evidence was editable.';
  exception when check_violation then
    if sqlerrm <> 'This work order is currently read-only.' then raise; end if;
  end;
  begin
    perform public.worker_work_order_action(task.id, 'replace_evidence', item_index => 0,
      evidence_path => picture, notes => replacement_photo);
    raise exception 'Submitted evidence could be replaced.';
  exception when check_violation then
    if sqlerrm <> 'This work order is currently read-only.' then raise; end if;
  end;

  perform set_config('request.jwt.claim.sub', manager::text, true);
  assert public.review_work_submission(task.id, false, 'Check the isolation valve again.') = 'in_progress';
  perform set_config('request.jwt.claim.sub', technician::text, true);
  assert public.preventive_campus_action(task.id, 'submit', 3.2163, 101.7298, 12, now(),
    notes => 'Valves inspected again') = 'submitted';
  perform set_config('request.jwt.claim.sub', manager::text, true);
  location_checks := public.admin_work_order_location_checks(task.id);
  assert jsonb_array_length(location_checks) = 2;
  assert location_checks @> '[{"event":"start","latitude":3.2162,"longitude":101.7298,"accuracy":12},
    {"event":"submit","latitude":3.2163,"longitude":101.7298,"accuracy":12}]';
  assert (location_checks->1->>'verified_at')::timestamptz = now();
  begin
    perform public.admin_penalize_work_submission(task.id, '  ');
    raise exception 'An empty penalty reason was accepted.';
  exception when check_violation then null;
  end;
  perform public.admin_penalize_work_submission(task.id, 'Evidence shows a different room.');
  begin
    perform public.admin_penalize_work_submission(task.id, 'Duplicate penalty');
    raise exception 'A duplicate penalty was accepted.';
  exception when check_violation then null;
  end;
  monthly_score := public.admin_worker_monthly_performance(technician, score_month);
  assert monthly_score @> '{"score":98,"late":0,"absences":0,"late_clock_ins":0,"attitude_penalties":1}';
  assert monthly_score->'penalties' @> '[{"reason":"Evidence shows a different room."}]';
  assert public.admin_worker_monthly_performance(technician, (score_month - interval '1 month')::date)
    @> '{"score":100,"attitude_penalties":0}';
  assert public.review_work_submission(task.id, true) = 'completed';
  assert public.review_work_submission(task.id, true) = 'completed';
  update maintenance_api.preventive_work_completion set actual_minutes = 26 where work_order_id = task.id;
  assert (select o.status = 'completed' from maintenance_api.preventive_work_order o where o.id = task.id);
  assert (select c.actual_minutes = 26 and c.photo_path in (replacement_photo, replacement_video) and c.notes = 'Valves inspected again'
    from maintenance_api.preventive_work_completion(task) c);
  if (now() at time zone 'Asia/Kuala_Lumpur')::time > time '03:00' then
    insert into maintenance_api.worker_availability(
      worker_id, availability, shift_start, shift_end, availability_status, leave_status
    ) values (technician, 'Attendance test', now() - interval '3 hours', now() + interval '1 hour', 'Available', 'None');
    assert public.admin_worker_monthly_performance(technician, score_month) @> '{"score":93,"absences":1}';
    perform set_config('request.jwt.claim.sub', technician::text, true);
    begin
      perform public.staff_campus_clock('in', 3.2162, 101.7298, 12, now());
      raise exception 'Clock-in was accepted more than two hours after the shift start.';
    exception when check_violation then
      if sqlerrm <> 'Clock-in closed two hours after your scheduled shift started.' then raise; end if;
    end;
    begin
      perform public.admin_worker_monthly_performance(technician, score_month);
      raise exception 'A worker could access the administrator performance endpoint.';
    exception when insufficient_privilege then null;
    end;
    attendance_overview := public.staff_attendance_overview(score_month);
    assert attendance_overview @> '{"scheduled_days":1,"attended_days":0,"days":[{"status":"absent"}]}';

    perform set_config('role', 'none', true);
    insert into uni360_private.staff_attendance(staff_id, work_day, clock_in)
    values (technician, score_today, now() - interval '2 hours 30 minutes');
    perform set_config('role', 'authenticated', true);
    perform set_config('request.jwt.claim.sub', manager::text, true);
    assert public.admin_worker_monthly_performance(technician, score_month) @> '{"score":96,"absences":0,"late_clock_ins":1}';
    insert into maintenance_api.worker_availability(
      worker_id, availability, shift_start, shift_end, availability_status, leave_status
    ) values (technician, 'Approved leave', now() - interval '3 hours', now() + interval '1 hour', 'Unavailable', 'Approved');
    assert public.admin_worker_monthly_performance(technician, score_month) @> '{"score":98,"absences":0,"late_clock_ins":0}';
    perform set_config('request.jwt.claim.sub', technician::text, true);
    attendance_overview := public.staff_attendance_overview(score_month);
    assert attendance_overview @> '{"scheduled_days":1,"attended_days":1,"days":[{"status":"leave"}]}';

    perform set_config('role', 'none', true);
    update public.corrective_incident set target_at = now() - interval '1 hour',
      approved_at = now() - interval '2 hours'
    where id = incident;
    perform set_config('role', 'authenticated', true);
    perform set_config('request.jwt.claim.sub', manager::text, true);
    assert public.admin_worker_monthly_performance(technician, score_month) @> '{"score":93,"late":1}';
  end if;
  perform set_config('role', 'none', true);
end;
$$;

rollback;

select count(*) filter (where table_schema = 'public')::int as public_table_editor_entries,
  count(*)::int as core_maintenance_tables, true as shared_workflow_verified
from information_schema.tables
where table_schema in ('public', 'uni360_data') and table_type = 'BASE TABLE';
