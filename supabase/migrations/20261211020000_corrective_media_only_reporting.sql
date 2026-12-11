begin;

alter table public.corrective_incident
  drop constraint corrective_incident_title_check,
  drop constraint corrective_incident_description_check,
  drop constraint corrective_incident_location_detail_check,
  add constraint corrective_incident_title_check check (char_length(title) between 1 and 100),
  add constraint corrective_incident_description_check check (char_length(description) <= 2000),
  add constraint corrective_incident_location_detail_check check (char_length(location_detail) <= 160);

CREATE OR REPLACE FUNCTION uni360_private.corrective_report(payload jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target uuid := (payload->>'id')::uuid;
  facility uuid := (payload->>'facility_id')::uuid;
  photo text := nullif(payload->>'photo', '');
  item_category text := coalesce(payload->>'category', 'Other');
  item_urgency text := coalesce(payload->>'urgency', 'Medium');
  site_token text := nullif(btrim(payload->>'qr'), '');
  account_row public.account%rowtype;
  location_label text;
begin
  select * into account_row from public.account where user_id = auth.uid() and is_active;
  if not found then raise exception 'Sign in with an active Uni360 account.' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if exists (select 1 from public.corrective_incident where id = target and reporter_id = auth.uid()) then
    return target;
  end if;
  if site_token is not null and not exists (select 1 from maintenance_api.corrective_site s
      where s.facility_id = facility and 'uni360:' || s.qr_token::text = site_token) then
    raise exception 'This location QR is no longer valid. Scan again or select the facility manually.';
  end if;
  if not exists (select 1 from maintenance_api.corrective_category c where c.name = item_category and c.active) then
    raise exception 'Select an active report category.';
  end if;
  with recursive ancestors(id, parent_id, label) as (
    select f.id, f.parent_id, f.name from public.preventive_facility f where f.id = facility
    union all
    select p.id, p.parent_id, p.name || ' / ' || a.label
    from public.preventive_facility p join ancestors a on a.parent_id = p.id
  )
  select label into location_label from ancestors where parent_id is null;
  if location_label is null then raise exception 'Select an existing campus facility.'; end if;
  if not uni360_private.preventive_facility_active(facility) then
    raise exception 'This campus location is inactive. Select another facility.';
  end if;
  if photo is null then
    raise exception 'Attach at least one photo or video.';
  end if;
  if photo is not null and not uni360_private.corrective_owned_photo(photo, target, 'report') then
    raise exception 'The report photo or video could not be verified.';
  end if;
  insert into public.corrective_incident (
    id, facility_id, facility_name, category, title, description, location_detail, urgency,
    required_role, reporter_id, reporter_name, checklist, report_photo, location_method, triage
  ) select target, f.id, location_label, item_category, coalesce(nullif(btrim(payload->>'title'), ''), 'Facility issue'),
    btrim(coalesce(payload->>'description', '')), btrim(coalesce(payload->>'location_detail', '')), item_urgency,
    (select worker_role from maintenance_api.corrective_category c where c.name = item_category),
    account_row.user_id, account_row.full_name,
    array['Assess the fault and secure the affected area',
          'Perform or document the corrective work',
          'Verify the outcome and record any remaining issue'], photo,
    case when site_token is null then 'manual' else 'qr' end,
    uni360_private.corrective_predict(concat_ws(' ', payload->>'title', payload->>'description'),
      item_category, item_urgency, photo is not null)
    || uni360_private.corrective_photo_diagnostics(payload->'photo_diagnostics', photo is not null)
  from public.preventive_facility f where f.id = facility;
  perform uni360_private.corrective_log(target, 'Reported');
  return target;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_reporter(target uuid, command text, payload jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  item public.corrective_incident%rowtype;
  note text := btrim(coalesce(payload->>'note', ''));
  rating integer := (payload->>'rating')::integer;
  replacement text := nullif(payload->>'photo', '');
  selected_category text := nullif(payload->>'category', '');
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident
    where id = target and reporter_id = auth.uid() and uni360_private.corrective_active() for update;
  if not found then raise exception 'This report is unavailable.' using errcode = '42501'; end if;
  if char_length(note) > 2000 then raise exception 'Keep the message within 2000 characters.'; end if;
  if command in ('edit','withdraw') then
    if item.status not in ('reported','needs_info') or item.approved_at is not null then
      raise exception 'Only reports awaiting review can be edited or withdrawn.';
    end if;
    if command = 'withdraw' then
      update public.corrective_incident set status = 'dismissed', withdrawn_at = now(), updated_at = now()
      where id = target;
      perform uni360_private.corrective_log(target, 'Report withdrawn', note);
      return;
    end if;
    if replacement is null and not exists (
      select 1 from unnest(array_prepend(item.report_photo, item.report_attachments)) as media(path)
      where path ~ '\.(jpg|png|webp|mp4|mov)$'
    ) then
      raise exception 'Attach at least one photo or video.';
    end if;
    if replacement is not null and not uni360_private.corrective_owned_photo(replacement, target, 'report') then
      raise exception 'The replacement photograph could not be verified.';
    end if;
    if not exists (select 1 from maintenance_api.corrective_category c
      where c.name = selected_category and (c.active or c.name = item.category)) then
      raise exception 'Select an active report category.';
    end if;
    update public.corrective_incident set
      title = coalesce(nullif(btrim(payload->>'title'), ''), 'Facility issue'), description = btrim(coalesce(payload->>'description', '')),
      location_detail = btrim(coalesce(payload->>'location_detail', '')), category = selected_category,
      required_role = (select c.worker_role from maintenance_api.corrective_category c where c.name = selected_category),
      urgency = coalesce(payload->>'urgency', item.urgency),
      report_photo = coalesce(replacement, item.report_photo),
      prior_report_photos = case when replacement is distinct from item.report_photo and replacement is not null
        and item.report_photo is not null then array_append(prior_report_photos, item.report_photo) else prior_report_photos end,
      triage = uni360_private.corrective_predict(
        concat_ws(' ',payload->>'title',payload->>'description'), selected_category,
        coalesce(payload->>'urgency',item.urgency), coalesce(replacement,item.report_photo) is not null)
        || case when replacement is null then jsonb_strip_nulls(jsonb_build_object(
          'evidence_quality',item.triage->>'evidence_quality','photo_fingerprint',item.triage->>'photo_fingerprint'))
          else uni360_private.corrective_photo_diagnostics(payload->'photo_diagnostics', true) end,
      status = 'reported', updated_at = now()
    where id = target;
    perform uni360_private.corrective_log(target, 'Pending report updated');
  elsif command = 'reply' and item.status = 'needs_info' then
    if char_length(note) < 3 then raise exception 'Enter the requested information.'; end if;
    update public.corrective_incident set status = 'reported', updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Additional information provided', note);
  elsif command = 'feedback' and (item.status = 'resolved' or (item.status = 'merged' and item.linked_status = 'resolved'))
      and item.feedback_rating is null then
    if rating is null or rating not between 1 and 5 then raise exception 'Select a rating from 1 to 5.'; end if;
    update public.corrective_incident set feedback_rating = rating, feedback_comment = nullif(note,''),
      updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Reporter feedback received', concat_ws(' � ', rating || '/5', nullif(note,'')));
    if coalesce((payload->>'unresolved')::boolean, false) then
      update public.corrective_incident set status = 'reported', worker_id = null, worker_name = null,
        attempt = attempt + 1, approved_at = null, resolved_at = null, due_at = null,
        target_at = null, archived_at = null, updated_at = now()
        where id = coalesce(item.merged_into, target) and status = 'resolved';
      if found then
        perform uni360_private.corrective_log(coalesce(item.merged_into, target), 'Issue reopened',
          case when item.merged_into is null then note else 'A linked reporter indicated that the fault persists.' end);
      end if;
    end if;
  else
    raise exception 'The current report status does not allow this action.';
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_matching_reports(facility uuid, title text, description text)
 RETURNS SETOF corrective_incident
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select i.* from public.corrective_incident i
  where i.facility_id = $1
    and i.withdrawn_at is null and i.archived_at is null and i.fake_report_at is null
    and i.repeat_of is null and i.triage->>'demo_seed' is null and i.title !~* '^\[demo\]'
    and coalesce(i.linked_status, i.status) in (
      'reported','needs_info','inspection','approved','assigned','acknowledged',
      'checked_in','in_progress','submitted','rework','escalated','external')
    and (
      coalesce(uni360_private.corrective_issue_text($2), '') not in ('', 'facility issue')
      or coalesce(uni360_private.corrective_issue_text($3), '') <> ''
    )
    and uni360_private.corrective_issue_text(i.title) =
      uni360_private.corrective_issue_text(coalesce(nullif(btrim($2), ''), 'Facility issue'))
    and uni360_private.corrective_issue_text(i.description) =
      uni360_private.corrective_issue_text(coalesce($3, ''));
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_report_with_attachments(payload jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target uuid := (payload->>'id')::uuid;
  saved uuid;
  candidate uuid;
begin
  if auth.uid() is null or not uni360_private.corrective_active() then
    raise exception 'Sign in with an active account.' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select coalesce(i.repeat_of, i.id) into saved from public.corrective_incident i
    where i.id = target and i.reporter_id = auth.uid();
  if found then return saved; end if;

  candidate := uni360_private.corrective_repeat_candidate(payload);
  if candidate is not null and candidate::text is distinct from payload->>'repeat_of' then
    raise exception 'Confirm that you want to update your existing report.' using errcode = 'P0360';
  end if;
  if candidate is null and payload->>'repeat_of' is not null then
    raise exception 'Your previous report has changed. Review and submit again.';
  end if;

  if nullif(payload->>'photo', '') is null and jsonb_typeof(payload->'attachments') = 'array' then
    payload := payload || jsonb_build_object('photo', payload->'attachments'->>0);
  end if;
  target := uni360_private.corrective_smart_report(payload);
  if payload ? 'attachments' then
    perform uni360_private.set_corrective_attachments(target, payload->'attachments');
  end if;
  perform uni360_private.save_corrective_voice(target, payload);
  if candidate is not null then
    if candidate is distinct from uni360_private.corrective_repeat_candidate(payload) then
      raise exception 'Your previous report has changed. Review and submit again.';
    end if;
    perform uni360_private.corrective_record_repeat(candidate, target);
    return candidate;
  end if;
  return target;
end;
$function$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_public_report(payload jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target uuid := (payload->>'id')::uuid;
  facility uuid := (payload->>'facility_id')::uuid;
  location_label text := uni360_private.corrective_public_location(facility);
  summary text := coalesce(nullif(btrim(payload->>'title'), ''), 'Facility issue');
  report_description text := btrim(coalesce(payload->>'description', ''));
  place text := btrim(coalesce(payload->>'location_detail', ''));
  prediction jsonb;
  category_name text;
  priority_name text;
  receipt bigint;
begin
  if location_label is null then raise exception 'Scan an active Uni360 facility QR code.'; end if;
  if target is null or char_length(summary) > 100
    or char_length(report_description) > 2000 or char_length(place) > 160 then
    raise exception 'Check the lengths of the optional report details.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if (select count(*) from public.corrective_incident
       where reporter_id is null and created_at >= now() - interval '1 minute') >= 30
     or (select count(*) from public.corrective_incident where facility_id = facility
       and reporter_id is null and created_at >= now() - interval '1 minute') >= 10 then
    raise exception 'Public reporting is busy. Try again in a minute.';
  end if;
  prediction := uni360_private.corrective_predict(
    uni360_private.corrective_normalize(summary || ' ' || report_description), 'Other', 'Medium', false);
  select name into category_name from maintenance_api.corrective_category
    where active order by (name = prediction->>'category') desc, (name = 'Other') desc, name limit 1;
  priority_name := case
    when uni360_private.corrective_normalize(summary || ' ' || report_description) ~* 'exposed.{0,18}(wire|wiring)|sparks?|smoke|fire|trapped' then 'Critical'
    when uni360_private.corrective_normalize(summary || ' ' || report_description) ~* 'flood|burst pipe|power outage|broken glass|blocked exit' then 'High'
    when category_name = 'Cleaning' then 'Low'
    else coalesce(prediction->>'priority', 'Medium') end;
  insert into public.corrective_incident(id, facility_id, facility_name, category, title, description,
    location_detail, urgency, reporter_id, reporter_name, location_method, required_role, checklist, triage)
  select target, facility, location_label, category_name, summary, report_description, place,
    priority_name, null, 'Public reporter', 'qr', worker_role,
    array['Assess the fault', 'Complete the repair', 'Verify the outcome'],
    prediction || jsonb_build_object('priority', priority_name, 'review_required', true,
      'routing_mode', 'manual_review', 'routing_reason', 'Public report awaits administrator review.')
  from maintenance_api.corrective_category where name = category_name
  on conflict (id) do nothing returning reference into receipt;
  if receipt is null then
    select reference into receipt from public.corrective_incident where id = target and facility_id = facility
      and reporter_id is null and title = summary and public.corrective_incident.description = report_description
      and location_detail = place;
    if receipt is null then raise exception 'This report could not be saved.'; end if;
    return receipt;
  end if;
  perform uni360_private.save_corrective_report_position(target, payload->'position');
  perform uni360_private.group_corrective_report(target);
  perform uni360_private.corrective_log(target, 'Reported');
  return receipt;
end;
$function$;

-- Public submissions must go through the ticketed endpoint, which verifies media.
revoke execute on function public.corrective_public_report(jsonb),
  public.corrective_submit_public_report(jsonb) from public, anon, authenticated;

commit;
