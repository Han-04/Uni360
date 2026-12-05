begin;

create table uni360_private.staff_attendance (
  staff_id uuid not null references public.account(user_id),
  work_day date not null,
  clock_in timestamptz not null default now(),
  clock_out timestamptz,
  primary key (staff_id, work_day),
  check (clock_out >= clock_in)
);
alter table uni360_private.staff_attendance enable row level security;
revoke all on uni360_private.staff_attendance from public, anon, authenticated;

create function uni360_private.staff_on_duty(staff uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from uni360_private.staff_attendance
    where staff_id = staff and work_day = (now() at time zone 'Asia/Kuala_Lumpur')::date
      and clock_out is null);
$$;
revoke all on function uni360_private.staff_on_duty(uuid) from public, anon, authenticated;

create function uni360_private.staff_clock(action text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  entry uni360_private.staff_attendance%rowtype;
begin
  if not exists (select 1 from public.account where user_id = actor and is_active
    and role in ('worker','administrator','super_administrator')) then
    raise exception 'Only active staff can use attendance.' using errcode = '42501';
  end if;
  if action = 'in' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    insert into uni360_private.staff_attendance(staff_id, work_day)
      values (actor, today) on conflict do nothing;
  elsif action = 'out' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    update uni360_private.staff_attendance set clock_out = now()
      where staff_id = actor and work_day = today and clock_out is null;
  elsif action is distinct from 'status' then
    raise exception 'Choose clock in or clock out.';
  end if;
  select * into entry from uni360_private.staff_attendance
    where staff_id = actor and work_day = today;
  return jsonb_build_object('clock_in', entry.clock_in, 'clock_out', entry.clock_out);
end;
$$;

create function public.staff_clock(action text default 'status') returns jsonb
language sql security invoker set search_path = '' as $$
  select uni360_private.staff_clock(action);
$$;
revoke all on function public.staff_clock(text), uni360_private.staff_clock(text) from public, anon;
grant execute on function public.staff_clock(text), uni360_private.staff_clock(text) to authenticated;

alter table public.corrective_incident alter column reporter_id drop not null,
  add column fake_report_at timestamptz;

create function uni360_private.corrective_normalize(value text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(
    lower(value),
    U&'kebakaran|terbakar|\706b\707e|\7740\706b|\5192\70df', ' fire ', 'g'),
    U&'banjir|paip pecah|\6f0f\6c34|\7206\7ba1', ' burst pipe ', 'g'),
    U&'lampu|\706f', ' light ', 'g'),
    U&'sampah|\5783\573e', ' rubbish ', 'g');
$$;
CREATE OR REPLACE FUNCTION uni360_private.corrective_catalog()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with recursive locations(id, parent_id, label, facility_type) as (
    select f.id, f.parent_id, f.name::text label, f.facility_type
    from public.preventive_facility f where f.parent_id is null and f.is_active
      and (f.facility_type <> 'asset' or (select public.can_manage_workforce()))
    union all
    select f.id, f.parent_id, l.label || ' / ' || f.name, f.facility_type
    from public.preventive_facility f join locations l on l.id = f.parent_id
    where f.is_active and (f.facility_type <> 'asset' or (select public.can_manage_workforce()))
  )
  select jsonb_build_object(
    'categories', coalesce((select jsonb_agg(to_jsonb(c) order by c.name) from maintenance_api.corrective_category c
      where c.active and uni360_private.corrective_active()), '[]'::jsonb),
    'facilities', coalesce((select jsonb_agg(jsonb_build_object(
      'id', l.id, 'label', l.label, 'zone', 'Campus', 'can_manage', (select public.can_manage_workforce()),
      'type', l.facility_type
    ) order by l.label, l.id) from locations l
      where uni360_private.corrective_active()), '[]'::jsonb),
    'skills', coalesce((select jsonb_agg(jsonb_build_object('id', s.skill_id, 'label', s.skill_name) order by s.skill_name)
      from public.skill s where public.can_manage_workforce()), '[]'::jsonb),
    'roles', coalesce((select jsonb_agg(r.job_role order by r.job_role) from
      (select distinct lower(btrim(job_role)) job_role from public.worker_profile where job_role is not null) r
      where public.can_manage_workforce()), '[]'::jsonb)
  );
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_candidates(target uuid, ignore_scheduled_preventive boolean DEFAULT false)
 RETURNS TABLE(worker_id uuid, worker_name text, job_role text, same_zone boolean, standby boolean, workload integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select w.worker_id, a.full_name, w.job_role,
    false, w.standby_status,
    w.current_workload + (
      select count(*)::integer from public.preventive_work_order o where o.worker_id = w.worker_id
        and o.cancelled_at is null and o.status in ('assigned','in_progress')
        and o.scheduled_for < now() + interval '1 day' and o.due_at > now()
    )
  from public.corrective_incident i
  cross join public.worker_profile w join public.account a on a.user_id = w.worker_id
  where i.id = target and a.is_active and a.role = 'worker'
    and lower(btrim(w.employment_status)) = 'active'
    and (i.required_role is null or lower(btrim(w.job_role)) = lower(i.required_role))
    and (i.required_skill_id is null or exists (
      select 1 from maintenance_api.worker_skill ws join public.skill s using (skill_id)
      where ws.worker_id = w.worker_id and s.skill_id = i.required_skill_id
        and (not s.certification_required
          or (ws.verified and ws.certification_no is not null
            and (ws.expiry_date is null or ws.expiry_date >= (now() at time zone 'Asia/Kuala_Lumpur')::date))
          or exists (select 1 from maintenance_api.worker_certification certificate
            where certificate.worker_id = w.worker_id and certificate.verified
              and lower(btrim(certificate.certification_name)) = lower(btrim(s.skill_name))))
    ))
    and uni360_private.staff_on_duty(w.worker_id)
    and not exists (select 1 from maintenance_api.worker_leave_request r
      where r.worker_id = w.worker_id and r.status = 'approved'
        and (now() at time zone 'Asia/Kuala_Lumpur')::date between r.starts_on and r.ends_on)
    and not exists (
      select 1 from maintenance_api.worker_availability v where v.worker_id = w.worker_id
        and (lower(btrim(v.availability_status)) = 'unavailable' or lower(btrim(v.leave_status)) = 'approved')
        and v.shift_start < now() + interval '1 hour' and v.shift_end > now()
    )
    and not exists (
      select 1 from public.corrective_incident other where other.worker_id = w.worker_id and other.id <> i.id
        and other.status in ('assigned','acknowledged','checked_in','in_progress','rework')
    )
    and not exists (
      select 1 from public.preventive_work_order o where o.worker_id = w.worker_id and o.cancelled_at is null
        and (o.status = 'in_progress' or (not ignore_scheduled_preventive and o.status = 'assigned'
          and o.scheduled_for < now() + interval '1 hour' and o.due_at > now()))
    )
  order by case when i.urgency in ('High','Critical') then not w.standby_status else w.standby_status end, 6, w.worker_id;
$function$;

-- Visual suggestions need corroborating report text for routine automatic dispatch.
create or replace function uni360_private.corrective_apply_smart_triage(target uuid, allow_dispatch boolean)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  incident public.corrective_incident%rowtype;
  category maintenance_api.corrective_category%rowtype;
  raw_text text;
  text_result jsonb;
  media jsonb;
  chosen_category text;
  chosen_priority text;
  severity integer;
  photo_clear boolean;
  text_reliable boolean;
  requires_text boolean;
  duplicate_found boolean;
  review_reason text;
  priorities constant text[] := array['Low','Medium','High','Critical'];
begin
  select * into incident from public.corrective_incident i
  where i.id = target and i.reporter_id = auth.uid() and i.status = 'reported' for update;
  if not found then return; end if;

  raw_text := concat_ws(' ', incident.title, incident.description);
  raw_text := uni360_private.corrective_normalize(raw_text);
  text_result := uni360_private.corrective_predict(raw_text, 'Other', 'Medium', incident.report_photo is not null);
  media := coalesce(uni360_private.corrective_media_result(incident.report_photo, incident.reporter_id), '{}'::jsonb);
  photo_clear := coalesce(media->>'vision_status' in ('clear','device_fault','gemini_fault','vision_fault') and media->>'category' <> 'Other', false);
  requires_text := coalesce(media->>'vision_status' in ('device_fault','gemini_fault','vision_fault'), false);

  text_reliable := case text_result->>'category'
    when 'Cleaning' then raw_text ~* '\m(spill|spilled|garbage|rubbish|litter|waste bin|dirty floor)\M'
    when 'Plumbing' then raw_text ~* '\m(leak|leaks|leaking|leakage|drip|dripping)\M'
                           and raw_text ~* '\m(sink|tap|faucet|basin)\M'
    when 'Furniture' then raw_text ~* '\m(chair|desk|table|drawer)\M'
    else false end;
  chosen_category := case
    when photo_clear and (not requires_text or not text_reliable or media->>'category' = text_result->>'category')
      then media->>'category'
    else text_result->>'category'
  end;

  -- Conservative severity uses whichever evidence indicates the greater impact.
  severity := greatest(
    array_position(priorities, case
      when raw_text ~* 'exposed.{0,18}(wire|wiring)|sparks?|smoke|fire|trapped|live wir' then 'Critical'
      when raw_text ~* 'flood|burst pipe|overflowing water|water.{0,24}(socket|outlet|wiring)|power outage|out of service|broken glass|chemical spill|blocked exit' then 'High'
      when raw_text ~* 'minor|cosmetic|scratch|litter|rubbish|garbage' then 'Low'
      when text_reliable and text_result->>'category' = 'Cleaning' then 'Low'
      when photo_clear and not text_reliable then 'Low'
      else text_result->>'priority' end),
    case when photo_clear or media->>'priority' in ('High','Critical') then array_position(priorities, media->>'priority') end,
    1
  );
  chosen_priority := priorities[severity];
  select * into category from maintenance_api.corrective_category c
  where c.active and c.name = chosen_category;
  if not found then
    select * into category from maintenance_api.corrective_category c
    where c.active order by (c.name = 'Other') desc, c.name limit 1;
    chosen_category := 'Other';
  end if;
  if category.name is null then raise exception 'Enable a corrective category before submitting.'; end if;

  select exists (
    select 1 from public.corrective_incident other
    where other.id <> target and other.facility_id = incident.facility_id
      and other.created_at > now() - interval '72 hours'
      and other.status not in ('resolved','dismissed','rejected','merged')
      and (lower(btrim(other.title)) = lower(btrim(incident.title))
        or (other.category = category.name
          and lower(btrim(other.location_detail)) = lower(btrim(incident.location_detail)))
        or (incident.triage->>'photo_fingerprint' is not null
          and other.triage->>'photo_fingerprint' = incident.triage->>'photo_fingerprint'))
  ) into duplicate_found;

  review_reason := case
    when not allow_dispatch then 'AI estimate. Administrator approval is required.'
    when severity >= 3 then 'High or critical priority requires immediate administrator review.'
    when duplicate_found then 'A similar open report exists at this facility.'
    when not allow_dispatch then 'Updated report awaits administrator review.'
    when photo_clear and text_reliable and media->>'category' <> text_result->>'category'
      then 'The image assessment and report text suggest different categories.'
    when media->>'vision_status' in ('device_normal','normal')
      then 'The photo shows no obvious fault. Review the description before assigning.'
    when requires_text and not text_reliable
      then 'The photo suggests a possible fault. Confirm it before assigning.'
    when media->>'vision_status' in ('unclear','device_unclear') or incident.triage->>'evidence_quality' in ('dark','bright','low_contrast')
      then 'The photograph needs a human check.'
    when chosen_category not in ('Cleaning','Furniture','Plumbing') or category.worker_role is null
      then 'The fault needs administrator verification before assignment.'
    when incident.report_photo is null or (not photo_clear and not text_reliable)
      then 'The available evidence needs administrator verification.'
    when media->>'kind' is null then 'The attachment could not be checked automatically.'
    when not exists (select 1 from maintenance_api.corrective_site s where s.facility_id = incident.facility_id)
      then 'Set up the facility QR and check-in location before dispatch.'
  end;

  update public.corrective_incident i set
    category = category.name, urgency = chosen_priority,
    required_role = category.worker_role,
    required_skill_id = case when i.category = category.name then i.required_skill_id end,
    triage = (i.triage - array['confidence','vision_status','observation','photo_category','photo_priority','media_kind','routing_reason']) || jsonb_strip_nulls(jsonb_build_object(
      'category', category.name, 'priority', chosen_priority,
      'confidence', case when media->>'kind' is null or not photo_clear then text_result->'confidence' end,
      'model', case when photo_clear then media->>'model' else text_result->>'model' end,
      'vision_status', media->>'vision_status', 'observation', media->>'observation',
      'photo_category', case when photo_clear then media->>'category' end,
      'photo_priority', case when photo_clear then media->>'priority' end,
      'media_kind', media->>'kind', 'routing_reason', review_reason,
      'review_required', review_reason is not null,
      'routing_mode', case when review_reason is null then 'automatic' else 'manual_review' end
    )),
    target_at = now() + case chosen_priority when 'Critical' then interval '1 hour'
      when 'High' then interval '4 hours' when 'Medium' then interval '1 day' else interval '3 days' end,
    updated_at = now()
  where i.id = target;

  if review_reason is not null then
    perform uni360_private.corrective_log(target, 'Smart triage', concat_ws(' - ', category.name, chosen_priority, review_reason));
    return;
  end if;

  update public.corrective_incident set status = 'approved', approved_at = now() where id = target;
  perform uni360_private.corrective_log(target, 'Report approved', 'Automatically cleared for routine maintenance.');
  perform uni360_private.corrective_dispatch(target, null, 'Automatically routed using role, availability and workload.');
end;
$$;



create function uni360_private.group_corrective_report(target uuid) returns void
language plpgsql set search_path = '' as $$
declare
  report public.corrective_incident%rowtype;
  main_case public.corrective_incident%rowtype;
begin
  select * into strict report from public.corrective_incident where id = target;
  if report.category = 'Other' then return; end if;
  select i.* into main_case
  from public.corrective_incident i
  where i.id <> target and i.facility_id = report.facility_id
    and i.created_at >= now() - interval '72 hours'
    and i.category = report.category
    and i.status in ('reported','needs_info','inspection','approved','assigned','acknowledged','checked_in','in_progress','rework','escalated')
    and i.archived_at is null and i.withdrawn_at is null and i.fake_report_at is null
    and i.triage->>'demo_seed' is null and i.title !~* '^\[demo\]'
    and lower(btrim(i.location_detail)) = lower(btrim(report.location_detail))
    and (
      lower(uni360_private.corrective_normalize(i.title)) =
        lower(uni360_private.corrective_normalize(report.title))
      or uni360_private.corrective_similarity(
        uni360_private.corrective_terms(uni360_private.corrective_normalize(i.title || ' ' || i.description)),
        uni360_private.corrective_terms(uni360_private.corrective_normalize(report.title || ' ' || report.description))) >= 0.65
    )
  order by i.created_at, i.reference limit 1 for update;
  if not found then return; end if;
  update public.corrective_incident
    set status = 'merged', merged_into = main_case.id, linked_reference = main_case.reference,
      linked_status = main_case.status, updated_at = now()
    where id = target;
  update public.corrective_incident set updated_at = now() where id = main_case.id;
  perform uni360_private.corrective_log(target, 'Report merged', 'Matched an open case at the same location.');
end;
$$;
revoke all on function uni360_private.group_corrective_report(uuid) from public, anon, authenticated;

create table uni360_private.corrective_report_position (
  incident_id uuid primary key references public.corrective_incident(id) on delete cascade,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy double precision not null check (accuracy between 0 and 10000),
  fix_at timestamptz not null
);
alter table uni360_private.corrective_report_position enable row level security;
revoke all on uni360_private.corrective_report_position from public, anon, authenticated;

create function uni360_private.save_corrective_report_position(target uuid, gps jsonb) returns void
language sql set search_path = '' as $$
  insert into uni360_private.corrective_report_position
  select target, (gps->>'latitude')::float8, (gps->>'longitude')::float8,
    (gps->>'accuracy')::float8, (gps->>'fix_at')::timestamptz
  where (gps->>'latitude')::float8 between -90 and 90
    and (gps->>'longitude')::float8 between -180 and 180
    and (gps->>'accuracy')::float8 between 0 and 10000
    and (gps->>'fix_at')::timestamptz between now() - interval '15 minutes' and now() + interval '1 minute'
  on conflict do nothing;
$$;
revoke all on function uni360_private.save_corrective_report_position(uuid,jsonb) from public, anon, authenticated;

create or replace function uni360_private.corrective_smart_report(payload jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  starting_category text;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if exists (select 1 from public.corrective_incident where id = target and reporter_id = auth.uid()) then
    return target;
  end if;
  select name into starting_category from maintenance_api.corrective_category
    where active order by (name = 'Other') desc, name limit 1;
  target := uni360_private.corrective_report(
    payload || jsonb_build_object('category', starting_category, 'urgency', 'Medium'));
  perform uni360_private.corrective_apply_smart_triage(target, false);
  perform uni360_private.save_corrective_report_position(target, payload->'position');
  perform uni360_private.group_corrective_report(target);
  return target;
end;
$$;

create function uni360_private.corrective_public_location(facility uuid) returns text
language sql stable security definer set search_path = '' as $$
  select uni360_private.preventive_facility_path(f.id)
  from public.preventive_facility f where f.id = facility
    and f.facility_type in ('building','floor','room','outdoor_area')
    and uni360_private.preventive_facility_active(f.id);
$$;

create function public.corrective_public_location(facility uuid) returns text
language sql stable security definer set search_path = '' as $$
  select uni360_private.corrective_public_location(facility);
$$;

create function uni360_private.corrective_public_report(payload jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  facility uuid := (payload->>'facility_id')::uuid;
  location_label text := uni360_private.corrective_public_location(facility);
  summary text := btrim(payload->>'title');
  description text := btrim(payload->>'description');
  place text := btrim(payload->>'location_detail');
  prediction jsonb;
  category_name text;
  priority_name text;
  receipt bigint;
begin
  if location_label is null then raise exception 'Scan an active Uni360 facility QR code.'; end if;
  if target is null or summary is null or description is null or place is null
    or char_length(summary) not between 5 and 100
    or char_length(description) not between 10 and 2000
    or char_length(place) not between 3 and 160 then
    raise exception 'Enter a title, description and exact location.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if (select count(*) from public.corrective_incident
       where reporter_id is null and created_at >= now() - interval '1 minute') >= 30
     or (select count(*) from public.corrective_incident where facility_id = facility
       and reporter_id is null and created_at >= now() - interval '1 minute') >= 10 then
    raise exception 'Public reporting is busy. Try again in a minute.';
  end if;
  prediction := uni360_private.corrective_predict(
    uni360_private.corrective_normalize(summary || ' ' || description), 'Other', 'Medium', false);
  select name into category_name from maintenance_api.corrective_category
    where active order by (name = prediction->>'category') desc, (name = 'Other') desc, name limit 1;
  priority_name := case
    when uni360_private.corrective_normalize(summary || ' ' || description) ~* 'exposed.{0,18}(wire|wiring)|sparks?|smoke|fire|trapped' then 'Critical'
    when uni360_private.corrective_normalize(summary || ' ' || description) ~* 'flood|burst pipe|power outage|broken glass|blocked exit' then 'High'
    when category_name = 'Cleaning' then 'Low'
    else coalesce(prediction->>'priority', 'Medium') end;
  insert into public.corrective_incident(id, facility_id, facility_name, category, title, description,
    location_detail, urgency, reporter_id, reporter_name, location_method, required_role, checklist, triage)
  select target, facility, location_label, category_name, summary, description, place,
    priority_name, null, 'Public reporter', 'qr', worker_role,
    array['Assess the fault', 'Complete the repair', 'Verify the outcome'],
    prediction || jsonb_build_object('priority', priority_name, 'review_required', true,
      'routing_mode', 'manual_review', 'routing_reason', 'Public report awaits administrator review.')
  from maintenance_api.corrective_category where name = category_name
  on conflict (id) do nothing returning reference into receipt;
  if receipt is null then
    select reference into receipt from public.corrective_incident where id = target and facility_id = facility
      and reporter_id is null and title = summary and public.corrective_incident.description = btrim(payload->>'description')
      and location_detail = place;
    if receipt is null then raise exception 'This report could not be saved.'; end if;
    return receipt;
  end if;
  perform uni360_private.save_corrective_report_position(target, payload->'position');
  perform uni360_private.group_corrective_report(target);
  perform uni360_private.corrective_log(target, 'Reported');
  return receipt;
end;
$$;

create function public.corrective_public_report(payload jsonb) returns bigint
language sql security definer set search_path = '' as $$
  select uni360_private.corrective_public_report(payload);
$$;
revoke all on function public.corrective_public_report(jsonb), public.corrective_public_location(uuid),
  uni360_private.corrective_public_report(jsonb), uni360_private.corrective_public_location(uuid) from public;
grant execute on function public.corrective_public_report(jsonb), public.corrective_public_location(uuid)
  to anon, authenticated;

create function uni360_private.corrective_review_action(target uuid, command text, payload jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare result text;
begin
  if not public.can_manage_workforce() then raise exception 'Administrator access required.' using errcode = '42501'; end if;
  if command = 'fake' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    if not exists (select 1 from public.corrective_incident where id = target
      and status in ('reported','needs_info','inspection') for update) then
      raise exception 'Only a report awaiting review can be marked fake.';
    end if;
    result := uni360_private.corrective_admin(target, 'dismiss', payload);
    update public.corrective_incident set fake_report_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Marked fake by administrator', payload->>'note');
    return result;
  end if;
  return uni360_private.corrective_admin(target, command, payload);
end;
$$;
create or replace function public.corrective_admin(target uuid, command text, payload jsonb) returns text
language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_review_action(target, command, payload);
$$;
revoke all on function uni360_private.corrective_review_action(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_review_action(uuid,text,jsonb) to authenticated;

create function uni360_private.corrective_report_map(target uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(p) from uni360_private.corrective_report_position p
  where p.incident_id = target and public.can_manage_workforce();
$$;
create function public.corrective_report_map(target uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.corrective_report_map(target);
$$;
revoke all on function public.corrective_report_map(uuid), uni360_private.corrective_report_map(uuid) from public, anon;
grant execute on function public.corrective_report_map(uuid), uni360_private.corrective_report_map(uuid) to authenticated;

CREATE OR REPLACE FUNCTION uni360_private.assign_preventive_day(work_date date, target_zone uuid, requested jsonb, earlier jsonb, prior_load jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  opens timestamptz := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  closes timestamptz := (work_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  occupied jsonb;
  draft jsonb := '[]'::jsonb;
  item record;
  choice record;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if work_date is null or not isfinite(work_date) then
    raise exception 'Choose a valid date.' using errcode = '23514';
  end if;

  -- Existing orders count towards worker capacity.
  select coalesce(jsonb_agg(jsonb_build_object(
    'worker', o.worker_id, 'starts', o.scheduled_for, 'ends', o.due_at,
    'minutes', coalesce(c.actual_minutes, ceil(extract(epoch from
      (least(o.due_at, closes) - greatest(o.scheduled_for, opens))) / 60)::integer),
    'completed', c.work_order_id is not null, 'proposed', false
  )), '[]'::jsonb) into occupied
  from public.preventive_work_order o
  left join maintenance_api.preventive_work_completion c on c.work_order_id = o.id
  where o.worker_id is not null and o.cancelled_at is null and o.scheduled_for < closes and o.due_at > opens;

  -- Hold the same reservation window checked by the work-order write guard.
  -- Corrective reservations affect start times, while booked/worked minutes
  -- remain the Preventive report totals.
  occupied := occupied || (
    select coalesce(jsonb_agg(jsonb_build_object(
      'worker', i.worker_id, 'starts', i.due_at - interval '1 hour', 'ends', i.due_at,
      'minutes', 0, 'completed', false, 'proposed', false
    )), '[]'::jsonb)
    from public.corrective_incident i
    where i.worker_id is not null and i.status in ('assigned','acknowledged','checked_in','in_progress')
      and i.due_at > greatest(now(), opens) and i.due_at - interval '1 hour' < closes
  );

  for item in
    with occurrences as (
      select distinct on (p.id, s.local_time) p.id as plan_id, s.id as schedule_id,
        d.title, d.required_job_role, d.required_skill_id, coalesce(s.duration_minutes, d.duration_minutes) as duration_minutes, d.id as template_id,
        f.name as facility, f.id as facility_id,
        ((work_date + s.local_time) at time zone 'Asia/Kuala_Lumpur') as occurrence
      from public.preventive_schedule s
      join public.preventive_task_plan p on p.id = s.plan_id
      join maintenance_api.preventive_task_definition d on d.id = p.task_definition_id
      join public.preventive_facility f on f.id = p.facility_id
      where requested is null and p.is_active and s.is_active and d.is_active
        and uni360_private.preventive_facility_active(f.id)
        and work_date >= s.starts_on and (s.ends_on is null or work_date <= s.ends_on)
        and (s.frequency = 'daily'
          or (s.frequency = 'weekly' and extract(isodow from work_date) = extract(isodow from s.starts_on))
          or (s.frequency = 'monthly' and case when s.fixed_monthly_interval then mod(work_date - s.starts_on, 30) = 0
            else extract(day from work_date) = extract(day from s.starts_on) end))
        and (not (d.category = 'Toilet Cleaning' or (d.category = 'Cleaning' and d.title = 'Toilet Cleaning'))
          or (f.facility_type = 'room' and f.metadata->>'room_type' = 'toilet'))
      order by p.id, s.local_time, s.starts_on desc, s.id
    ), windows as (
      select o.*, least(o.fixed_end, lead(o.occurrence, 1, closes) over (
        partition by o.facility_id, o.template_id order by o.occurrence)) as cutoff
      from (
        select occurrences.*, null::timestamptz as fixed_end from occurrences
        union all
        select r.* from jsonb_to_recordset(coalesce(requested, '[]'::jsonb)) as r(
          plan_id uuid, schedule_id uuid, title text, required_job_role text, required_skill_id uuid,
          duration_minutes integer, template_id uuid, facility text, facility_id uuid, occurrence timestamptz, fixed_end timestamptz
        )
      ) o
    )
    select w.*, existing.id as existing_id
    from windows w left join public.preventive_work_order existing
      on existing.plan_id = w.plan_id and existing.occurrence_at = w.occurrence
    where existing.id is null or (existing.worker_id is null and existing.cancelled_at is null)
    order by w.occurrence, w.cutoff, w.duration_minutes desc, w.facility, w.facility_id, w.schedule_id
  loop
    with busy as (
      select * from jsonb_to_recordset(occupied)
        as b(worker uuid, starts timestamptz, ends timestamptz, minutes integer, completed boolean, proposed boolean)
    ), earlier_totals as (
      select worker_id, sum(duration_minutes) as minutes
      from jsonb_to_recordset(earlier) as e(worker_id uuid, duration_minutes integer)
      group by worker_id
    ), candidates as (
      select w.worker_id, a.full_name, a.employee_id, w.current_workload, w.daily_work_limit_minutes,
        coalesce(t.minutes, 0) as booked, coalesce(t.worked, 0) as worked,
        coalesce((prior_load->>w.worker_id::text)::bigint, 0) + coalesce(e.minutes, 0)
          + coalesce(t.added, 0) as range_load,
        slot.starts, slot.starts + make_interval(mins => item.duration_minutes) as ends
      from public.worker_profile w join public.account a on a.user_id = w.worker_id
      left join earlier_totals e on e.worker_id = w.worker_id
      cross join lateral (
        select sum(b.minutes) as minutes, sum(b.minutes) filter (where b.completed) as worked, sum(b.minutes) filter (where b.proposed) as added
        from busy b where b.worker = w.worker_id
      ) t
      cross join lateral (
        select min(start_time) as starts
        from maintenance_api.worker_availability v
        cross join lateral (
          select greatest(v.shift_start, item.occurrence) as start_time
          union
          select opens + interval '13 hours'
          where opens + interval '13 hours' >= greatest(v.shift_start, item.occurrence)
          union
          select b.ends from busy b where b.worker = w.worker_id and b.ends >= greatest(v.shift_start, item.occurrence)
          union
          select u.shift_end from maintenance_api.worker_availability u
            where u.worker_id = w.worker_id and lower(btrim(u.availability_status)) = 'unavailable'
              and u.shift_end >= greatest(v.shift_start, item.occurrence) and u.shift_end < v.shift_end
        ) options
        where v.worker_id = w.worker_id and lower(btrim(v.availability_status)) = 'available'
          and lower(btrim(v.leave_status)) in ('none', 'rejected')
          and start_time + make_interval(mins => item.duration_minutes) <= least(v.shift_end, item.cutoff)
          and not uni360_private.preventive_overlaps_lunch(
            start_time, start_time + make_interval(mins => item.duration_minutes))
          and not exists (
            select 1 from busy b where b.worker = w.worker_id and b.starts < start_time + make_interval(mins => item.duration_minutes)
              and b.ends > start_time
          )
          and not exists (
            select 1 from maintenance_api.worker_availability u
            where u.worker_id = w.worker_id and lower(btrim(u.availability_status)) = 'unavailable'
              and u.shift_start < start_time + make_interval(mins => item.duration_minutes) and u.shift_end > start_time
          )
      ) slot
      where a.is_active and a.role = 'worker' and lower(btrim(w.employment_status)) = 'active'
        and (work_date <> (now() at time zone 'Asia/Kuala_Lumpur')::date
          or uni360_private.staff_on_duty(w.worker_id))
        and (item.required_job_role is null or lower(btrim(w.job_role)) = lower(btrim(item.required_job_role)))
        and (item.required_skill_id is null or exists (
          select 1 from maintenance_api.worker_skill ws where ws.worker_id = w.worker_id and ws.skill_id = item.required_skill_id
        ))
        and slot.starts is not null
        and coalesce(t.minutes, 0) + item.duration_minutes <= w.daily_work_limit_minutes
        and not exists (
          select 1 from maintenance_api.worker_availability leave_record
          where leave_record.worker_id = w.worker_id and lower(btrim(leave_record.leave_status)) = 'approved'
            and leave_record.shift_start < closes and leave_record.shift_end > opens
        )
    )
    select * into choice from candidates
    order by case when requested is null then booked else range_load end, booked,
      current_workload, starts, employee_id, worker_id limit 1;

    draft := draft || jsonb_build_array(jsonb_build_object(
      'schedule_id', item.schedule_id, 'plan_id', item.plan_id, 'existing_id', item.existing_id,
      'title', item.title, 'facility', item.facility, 'facility_id', item.facility_id, 'occurrence', item.occurrence, 'duration_minutes', item.duration_minutes,
      'worker_id', choice.worker_id, 'worker_name', choice.full_name, 'employee_id', choice.employee_id,
      'starts', choice.starts, 'ends', choice.ends, 'worked_minutes', choice.worked,
      'booked_before', choice.booked, 'work_limit', choice.daily_work_limit_minutes
    ));
    if choice.worker_id is not null then
      occupied := occupied || jsonb_build_array(jsonb_build_object(
        'worker', choice.worker_id, 'starts', choice.starts, 'ends', choice.ends,
        'minutes', item.duration_minutes, 'completed', false, 'proposed', true
      ));
    end if;
  end loop;
  return draft;
end;
$function$;

create function uni360_private.check_preventive_assignment_attendance() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if (old.worker_id, old.scheduled_for) is not distinct from (new.worker_id, new.scheduled_for) then
      return new;
    end if;
  end if;
  if new.worker_id is not null and new.cancelled_at is null and new.status = 'assigned'
    and (new.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date =
      (now() at time zone 'Asia/Kuala_Lumpur')::date then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    if not uni360_private.staff_on_duty(new.worker_id) then
      raise exception 'The worker must be clocked in before receiving a same-day assignment.' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.check_preventive_assignment_attendance() from public, anon, authenticated;
create trigger preventive_assignment_attendance before insert or update of worker_id, scheduled_for
  on public.preventive_work_order for each row
  execute function uni360_private.check_preventive_assignment_attendance();

create function uni360_private.staff_performance() returns jsonb
language sql stable security definer set search_path = '' as $$
  with bounds as (
    select date '2026-12-04' as starts, (now() at time zone 'Asia/Kuala_Lumpur')::date as today
  ), staff as (
    select a.user_id, a.full_name from public.account a where a.is_active
      and a.role in ('worker','administrator','super_administrator')
      and (a.user_id = auth.uid() or public.can_manage_workforce())
  ), scheduled_days as (
    select distinct s.user_id, (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date work_day
    from staff s join maintenance_api.worker_availability v on v.worker_id = s.user_id
    cross join bounds b
    where lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none','rejected')
      and (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date between b.starts and b.today - 1
  ), absences as (
    select d.user_id, count(*) days from scheduled_days d
    where not exists (select 1 from uni360_private.staff_attendance a
      where a.staff_id = d.user_id and a.work_day = d.work_day)
      and not exists (select 1 from maintenance_api.worker_leave_request r
      where r.worker_id = d.user_id and r.status = 'approved' and d.work_day between r.starts_on and r.ends_on)
      and not exists (select 1 from maintenance_api.worker_availability v
      where v.worker_id = d.user_id and lower(btrim(v.leave_status)) = 'approved'
        and (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date <= d.work_day
        and (v.shift_end at time zone 'Asia/Kuala_Lumpur')::date >= d.work_day)
    group by d.user_id
  ), jobs as (
    select o.worker_id, o.due_at deadline,
      case when o.status = 'completed' then o.submitted_at end successful_at,
      case when o.status = 'submitted' then o.submitted_at end reviewing_at
    from public.preventive_work_order o join staff s on s.user_id = o.worker_id
    where o.cancelled_at is null
    union all
    select i.worker_id, i.target_at,
      case when i.status = 'resolved' then coalesce(proof.last_submission, i.resolved_at) end,
      case when i.status = 'submitted' then proof.last_submission end
    from public.corrective_incident i join staff s on s.user_id = i.worker_id
    left join lateral (
      select max(e.occurred_at) last_submission from maintenance_api.corrective_event e
      where e.incident_id = i.id and e.actor_id = i.worker_id and e.event = 'Evidence submitted'
    ) proof on true
    where i.approved_at is not null and i.status not in ('dismissed','merged')
      and i.triage->>'demo_seed' is null and left(lower(i.title),6) <> '[demo]'
  ), results as (
    select j.worker_id,
      count(*) filter (where successful_at <= deadline) merits,
      count(*) filter (where deadline < now() and (successful_at is null or successful_at > deadline)
        and (reviewing_at is null or reviewing_at > deadline)) late
    from jobs j cross join bounds b
    where j.deadline >= b.starts::timestamp at time zone 'Asia/Kuala_Lumpur'
    group by j.worker_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'name', s.full_name, 'absences', coalesce(a.days,0), 'late', coalesce(r.late,0),
    'merits', coalesce(r.merits,0), 'on_duty', uni360_private.staff_on_duty(s.user_id),
    'score', greatest(0, least(100, 100 - 5 * coalesce(a.days,0) - 10 * coalesce(r.late,0) + 2 * coalesce(r.merits,0)))
  ) order by s.full_name, s.user_id), '[]'::jsonb)
  from staff s left join absences a on a.user_id = s.user_id
    left join results r on r.worker_id = s.user_id;
$$;
create function public.staff_performance() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.staff_performance();
$$;
revoke all on function public.staff_performance(), uni360_private.staff_performance() from public, anon;
grant execute on function public.staff_performance(), uni360_private.staff_performance() to authenticated;

create function uni360_private.corrective_worker_action(target uuid, command text, payload jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare item public.corrective_incident%rowtype;
begin
  if command <> 'escalate_repair' then
    return uni360_private.corrective_worker(target, command, payload);
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target and worker_id = auth.uid() for update;
  if not found or item.status <> 'in_progress' or not uni360_private.corrective_active() then
    raise exception 'Only the assigned worker can escalate a repair in progress.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(payload->>'notes',''))) not between 3 and 2000 then
    raise exception 'Explain the blocker and what the administrator should arrange.';
  end if;
  if payload->>'photo' is not null then
    perform uni360_private.corrective_worker(target, 'photo', payload);
  end if;
  if not exists (select 1 from maintenance_api.corrective_photo
    where incident_id = target and attempt = item.attempt) then
    raise exception 'Capture evidence before escalating this repair.';
  end if;
  update public.corrective_incident set status = 'escalated', updated_at = now()
    where id = target;
  perform uni360_private.corrective_log(target, 'Escalated', btrim(payload->>'notes'));
  return 'escalated';
end;
$$;
create or replace function public.corrective_worker(target uuid, command text, payload jsonb) returns text
language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_worker_action(target, command, payload);
$$;
revoke all on function uni360_private.corrective_worker_action(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_worker_action(uuid,text,jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;

