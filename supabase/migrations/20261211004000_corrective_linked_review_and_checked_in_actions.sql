begin;

create function uni360_private.corrective_separate_comparison(primary_id uuid, incoming_id uuid, note text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access is required.' using errcode = '42501';
  end if;
  if coalesce(btrim(note), '') = '' then
    raise exception 'Enter a reason for separating this report.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  perform 1 from public.corrective_incident where id = primary_id for update;
  update public.corrective_incident
  set status = 'reported', merged_into = null, linked_reference = null,
    linked_status = null, updated_at = now()
  where id = incoming_id and merged_into = primary_id and status = 'merged'
    and repeat_of is null and withdrawn_at is null and archived_at is null;
  if not found then
    raise exception 'This report is no longer linked to this case. Refresh and try again.';
  end if;
  update public.corrective_incident set updated_at = now() where id = primary_id;
  perform uni360_private.corrective_log(incoming_id, 'Report separated', left(note, 2000));
  perform uni360_private.corrective_log(primary_id, 'Linked report separated', left(note, 2000));
end;
$$;

create function public.corrective_separate_comparison(primary_id uuid, incoming_id uuid, note text)
returns void language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_separate_comparison(primary_id, incoming_id, note);
$$;
revoke all on function public.corrective_separate_comparison(uuid,uuid,text),
  uni360_private.corrective_separate_comparison(uuid,uuid,text) from public, anon;
grant execute on function public.corrective_separate_comparison(uuid,uuid,text),
  uni360_private.corrective_separate_comparison(uuid,uuid,text) to authenticated;

create function uni360_private.corrective_notify_linked_approval()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into maintenance_api.corrective_notification (recipient_id, incident_id, title, incident_title)
  select i.reporter_id, i.id, 'Report approved', i.title
  from public.corrective_incident i
  join public.account a on a.user_id = i.reporter_id and a.is_active
  where i.merged_into = new.id and i.repeat_of is null and i.withdrawn_at is null
    and i.archived_at is null;
  return new;
end;
$$;
revoke all on function uni360_private.corrective_notify_linked_approval() from public, anon, authenticated;
create trigger corrective_notify_linked_approval
after update of status on public.corrective_incident
for each row when (new.status = 'approved' and old.status is distinct from new.status and new.merged_into is null)
execute function uni360_private.corrective_notify_linked_approval();

create or replace function public.corrective_admin_options(target uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.corrective_admin_options(target)
    || jsonb_build_object(
      'gps_tracked', uni360_private.corrective_report_map(target) is not null,
      'site_configured', exists (
        select 1 from public.corrective_incident i
        join maintenance_api.corrective_site s on s.facility_id = i.facility_id
        where i.id = target
      ));
$$;

create policy corrective_assigned_report_voice on storage.objects for select to authenticated
using (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and exists (
    select 1 from public.corrective_incident i
    where i.voice_path = objects.name
      and (i.worker_id = (select auth.uid()) or (select auth.uid()) = any(i.helper_ids))
  )
);

create or replace function uni360_private.corrective_assistance(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  item public.corrective_incident%rowtype;
  selected uuid[];
  names text[];
  result text;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or item.worker_id is null or item.archived_at is not null
      or item.withdrawn_at is not null
      or item.status not in ('assigned','acknowledged','checked_in','in_progress','rework') then
    raise exception 'This incident has no active worker assignment.';
  end if;

  if command = 'request_help' then
    if item.worker_id is distinct from auth.uid() or not uni360_private.corrective_active() then
      raise exception 'Only the assigned worker can request helpers.' using errcode = '42501';
    end if;
    if not exists (
      select 1 from maintenance_api.corrective_visit v
      where v.incident_id = target and v.attempt = item.attempt
        and v.worker_id = auth.uid() and v.check_in_at is not null
    ) then
      raise exception 'Scan the facility QR and check in before requesting assistance.';
    end if;
    if item.assistance_requested_at is not null then
      raise exception 'An assistance request is already pending.';
    end if;
    if cardinality(item.helper_ids) >= 5 then
      raise exception 'This incident already has five helpers.';
    end if;
    result := uni360_private.corrective_worker(target, command, payload);
    update public.corrective_incident set assistance_requested_at = now() where id = target;
    return result;
  end if;
  if command <> 'assign_helpers' or not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if item.assistance_requested_at is null
      or item.assistance_requested_at is distinct from (payload->>'requested_at')::timestamptz then
    raise exception 'Refresh the incident to view the current assistance request.';
  end if;
  if jsonb_typeof(payload->'worker_ids') is distinct from 'array' then
    raise exception 'Select workers to assist.';
  end if;
  select array_agg(value::uuid order by ordinal) into selected
    from jsonb_array_elements_text(payload->'worker_ids') with ordinality as entry(value, ordinal);
  if coalesce(cardinality(selected), 0) not between 1 and 5 - cardinality(item.helper_ids)
      or cardinality(selected) <> (select count(distinct id) from unnest(selected) id)
      or item.worker_id = any(selected) or item.helper_ids && selected then
    raise exception 'Select distinct workers who are not already assigned to this incident.';
  end if;
  select array_agg(c.worker_name order by chosen.ordinal) into names
    from unnest(selected) with ordinality chosen(id, ordinal)
    join uni360_private.corrective_candidates(target) c on c.worker_id = chosen.id;
  if coalesce(cardinality(names), 0) <> cardinality(selected) then
    raise exception 'A selected worker is no longer available. Refresh and choose again.';
  end if;

  update public.corrective_incident
    set helper_ids = item.helper_ids || selected, helper_names = item.helper_names || names,
        assistance_requested_at = null, updated_at = now()
    where id = target;
  perform uni360_private.corrective_log(target, 'Helpers assigned', array_to_string(names, ', '));
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
    select worker_id, target, 'Assigned to assist', item.title
    from unnest(array_append(selected, item.worker_id)) worker_id;
  return item.status;
end;
$$;
notify pgrst, 'reload schema';
commit;
