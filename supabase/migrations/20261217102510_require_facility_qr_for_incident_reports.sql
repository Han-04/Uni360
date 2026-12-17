begin;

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
  reporting_facility text := nullif(lower(btrim(payload->>'reporting_qr_facility')), '');
  account_row public.account%rowtype;
  location_label text;
begin
  select * into account_row from public.account where user_id = auth.uid() and is_active;
  if not found then raise exception 'Sign in with an active Uni360 account.' using errcode = '42501'; end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  if exists (select 1 from public.corrective_incident where id = target and reporter_id = auth.uid()) then
    return target;
  end if;
  if site_token is not null then
    if not exists (select 1 from maintenance_api.corrective_site s
        where s.facility_id = facility and 'uni360:' || s.qr_token::text = site_token) then
      raise exception 'This location QR is no longer valid. Scan the facility QR again.';
    end if;
  elsif reporting_facility is not null then
    if reporting_facility is distinct from facility::text
        or public.corrective_reporting_qr_location(facility) is null then
      raise exception 'This location QR is no longer valid. Scan the facility QR again.';
    end if;
  elsif account_row.role in ('worker', 'reporter') then
    raise exception 'Scan a facility QR to set Campus location before submitting.';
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
    case when site_token is null and reporting_facility is null then 'manual' else 'qr' end,
    uni360_private.corrective_predict(concat_ws(' ', payload->>'title', payload->>'description'),
      item_category, item_urgency, photo is not null)
    || uni360_private.corrective_photo_diagnostics(payload->'photo_diagnostics', photo is not null)
  from public.preventive_facility f where f.id = facility;
  perform uni360_private.corrective_log(target, 'Reported');
  return target;
end;
$function$;

commit;
