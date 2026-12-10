begin;

create function public.list_reporter_accounts(
  search_text text, page_number integer, active_filter boolean, sort_order text
) returns jsonb
language sql stable security definer set search_path = '' as $$
  with page as (
    select a.user_id, a.employee_id, a.full_name, a.phone, a.is_active, a.created_at, u.email
    from public.account a join auth.users u on u.id = a.user_id
    where a.role = 'reporter'
      and (active_filter is null or a.is_active = active_filter)
      and (coalesce(search_text, '') = '' or
        strpos(lower(a.full_name), lower(search_text)) > 0 or
        strpos(lower(a.employee_id), lower(search_text)) > 0 or
        strpos(lower(u.email), lower(search_text)) > 0)
    order by
      case when sort_order = 'name_desc' then lower(a.full_name) end desc,
      case when sort_order = 'oldest' then a.created_at end,
      case when sort_order = 'newest' then a.created_at end desc,
      lower(a.full_name), a.user_id
    limit 21 offset (greatest(0, least(page_number, 10000)) * 20)
  ), numbered as (
    select page.*, row_number() over (
      order by
        case when sort_order = 'name_desc' then lower(full_name) end desc,
        case when sort_order = 'oldest' then created_at end,
        case when sort_order = 'newest' then created_at end desc,
        lower(full_name), user_id
    ) as position
    from page
  )
  select jsonb_build_object(
    'rows', coalesce(jsonb_agg(to_jsonb(n) - 'position' order by position)
      filter (where position <= 20), '[]'::jsonb),
    'hasNext', count(*) > 20
  ) from numbered n;
$$;

create function public.delete_reporter_account(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.account where user_id = target and role = 'reporter' for update;
  if not found then raise exception 'Reporter account not found.'; end if;
  update public.corrective_incident
  set reporter_id = null, reporter_name = 'Deleted reporter', updated_at = now()
  where reporter_id = target;
  delete from uni360_data.maintenance_activity
  where recipient_id = target and record_kind in ('corrective_notification', 'preventive_notification');
  update uni360_data.maintenance_activity
  set actor_id = null, actor_name = 'Deleted reporter'
  where actor_id = target and record_kind = 'corrective_event';
  delete from public.account where user_id = target and role = 'reporter';
  delete from auth.users where id = target;
end;
$$;

revoke all on function public.list_reporter_accounts(text,integer,boolean,text),
  public.delete_reporter_account(uuid) from public, anon, authenticated;
grant execute on function public.list_reporter_accounts(text,integer,boolean,text),
  public.delete_reporter_account(uuid) to service_role;

alter table public.corrective_incident
  add column repeat_of uuid references public.corrective_incident(id),
  add column report_revisions jsonb not null default '[]'::jsonb;

create function uni360_private.corrective_issue_text(value text) returns text
language sql immutable strict set search_path = '' as $$
  select btrim(regexp_replace(lower(value), '[[:space:][:punct:]]+', ' ', 'g'));
$$;

create index corrective_issue_match_idx on public.corrective_incident (
  facility_id, uni360_private.corrective_issue_text(title),
  created_at, reference
) where withdrawn_at is null and archived_at is null and fake_report_at is null
  and repeat_of is null;

create function uni360_private.corrective_matching_reports(
  facility uuid, title text, description text
) returns setof public.corrective_incident
language sql stable set search_path = '' as $$
  select i.* from public.corrective_incident i
  where i.facility_id = $1
    and i.withdrawn_at is null and i.archived_at is null and i.fake_report_at is null
    and i.repeat_of is null and i.triage->>'demo_seed' is null and i.title !~* '^\[demo\]'
    and coalesce(i.linked_status, i.status) in (
      'reported','needs_info','inspection','approved','assigned','acknowledged',
      'checked_in','in_progress','submitted','rework','escalated','external')
    and uni360_private.corrective_issue_text(i.title) = uni360_private.corrective_issue_text($2)
    and uni360_private.corrective_issue_text(i.description) = uni360_private.corrective_issue_text($3);
$$;

create function uni360_private.corrective_repeat_candidate(payload jsonb) returns uuid
language sql stable security definer set search_path = '' as $$
  select i.id from uni360_private.corrective_matching_reports(
      (payload->>'facility_id')::uuid, payload->>'title', payload->>'description'
    ) i
  where i.reporter_id = auth.uid() and uni360_private.corrective_active()
  order by i.created_at, i.reference limit 1;
$$;

create function public.corrective_repeat_candidate(payload jsonb) returns uuid
language sql stable security invoker set search_path = '' as $$
  select uni360_private.corrective_repeat_candidate(payload);
$$;

revoke all on function public.corrective_repeat_candidate(jsonb),
  uni360_private.corrective_repeat_candidate(jsonb) from public, anon;
grant execute on function public.corrective_repeat_candidate(jsonb),
  uni360_private.corrective_repeat_candidate(jsonb) to authenticated;

create function uni360_private.corrective_report_snapshot(i public.corrective_incident) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', i.id, 'created_at', i.created_at, 'title', i.title, 'description', i.description,
    'location', i.location_detail,
    'attachments', to_jsonb(array_remove(
      i.report_attachments || array[i.report_photo, i.voice_path], null))
  );
$$;

create function uni360_private.corrective_record_repeat(original uuid, incoming uuid) returns void
language plpgsql set search_path = '' as $$
declare
  first_report public.corrective_incident%rowtype;
  new_report public.corrective_incident%rowtype;
  canonical uuid;
begin
  select * into strict first_report from public.corrective_incident where id = original for update;
  select * into strict new_report from public.corrective_incident where id = incoming for update;
  if first_report.reporter_id is null or first_report.reporter_id is distinct from new_report.reporter_id
      or first_report.id = new_report.id or new_report.repeat_of is not null then
    raise exception 'This report update is unavailable.';
  end if;
  canonical := coalesce(first_report.merged_into, first_report.id);
  if canonical = incoming then
    raise exception 'This report is already the primary case.';
  end if;
  -- Keep the validated media in the snapshot and release the unique primary photo path.
  update public.corrective_incident
  set report_photo = null, report_attachments = '{}', voice_path = null
  where id = incoming;
  update public.corrective_incident
  set title = new_report.title, description = new_report.description,
    location_detail = new_report.location_detail,
    report_photo = coalesce(new_report.report_photo, report_photo),
    report_attachments = case when cardinality(new_report.report_attachments) > 0
      then new_report.report_attachments else report_attachments end,
    voice_path = coalesce(new_report.voice_path, voice_path),
    report_revisions = case when report_revisions = '[]'::jsonb
        then jsonb_build_array(uni360_private.corrective_report_snapshot(first_report))
        else report_revisions end || jsonb_build_array(uni360_private.corrective_report_snapshot(new_report)),
    updated_at = now()
  where id = original;
  update public.corrective_incident child
  set merged_into = canonical, linked_reference = root.reference, linked_status = root.status,
    updated_at = now()
  from public.corrective_incident root
  where root.id = canonical and child.merged_into = incoming;
  update public.corrective_incident
  set status = 'merged', merged_into = null, linked_reference = null,
    linked_status = null, repeat_of = original, updated_at = now()
  where id = incoming;
  update maintenance_api.corrective_notification
  set incident_id = original, incident_title = new_report.title,
    title = case when title in ('Reported', 'Report merged') then 'Report updated' else title end
  where incident_id = incoming;
  if canonical <> original then
    update public.corrective_incident set updated_at = now() where id = canonical;
  end if;
end;
$$;

create or replace function uni360_private.group_corrective_report(target uuid) returns void
language plpgsql set search_path = '' as $$
declare
  incoming public.corrective_incident%rowtype;
  main_case public.corrective_incident%rowtype;
begin
  select * into strict incoming from public.corrective_incident where id = target;
  if incoming.status <> 'reported' or incoming.withdrawn_at is not null
      or incoming.archived_at is not null or incoming.fake_report_at is not null
      or incoming.triage->>'demo_seed' is not null or incoming.title ~* '^\[demo\]' then return; end if;
  select i.* into main_case
  from uni360_private.corrective_matching_reports(incoming.facility_id, incoming.title, incoming.description) i
  where i.merged_into is null and (i.created_at, i.reference) < (incoming.created_at, incoming.reference)
  order by i.created_at, i.reference limit 1;
  if not found then return; end if;
  perform 1 from public.corrective_incident i where i.id = main_case.id
    and i.status = main_case.status and i.merged_into is null and i.withdrawn_at is null
    and i.archived_at is null and i.fake_report_at is null for update;
  if not found then return; end if;
  update public.corrective_incident i set merged_into = main_case.id,
    linked_reference = main_case.reference, linked_status = main_case.status, updated_at = now()
    where i.merged_into = incoming.id;
  update public.corrective_incident set status = 'merged', merged_into = main_case.id,
    linked_reference = main_case.reference, linked_status = main_case.status, updated_at = now()
    where id = incoming.id and status = 'reported';
  update public.corrective_incident set updated_at = now() where id = main_case.id;
end;
$$;

create or replace function uni360_private.corrective_report_with_attachments(payload jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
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
$$;

create policy corrective_report_revision_media on storage.objects for select to authenticated
using (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active() and exists (
    select 1 from public.corrective_incident i
    cross join lateral jsonb_array_elements(i.report_revisions) as revision(entry)
    where (i.reporter_id = (select auth.uid()) or (select public.can_manage_workforce()))
      and revision.entry->'attachments' ? objects.name
  )
);

revoke all on function uni360_private.corrective_matching_reports(uuid,text,text),
  uni360_private.corrective_report_snapshot(public.corrective_incident),
  uni360_private.corrective_record_repeat(uuid,uuid) from public, anon, authenticated;

create function uni360_private.corrective_merge_comparison(primary_id uuid, incoming_id uuid, note text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  first_report public.corrective_incident%rowtype;
  new_report public.corrective_incident%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access is required.' using errcode = '42501';
  end if;
  if coalesce(btrim(note), '') = '' then raise exception 'Enter a reason for linking these reports.'; end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into first_report from public.corrective_incident where id = primary_id for update;
  select * into new_report from public.corrective_incident where id = incoming_id for update;
  if first_report.id is null or new_report.id is null
      or first_report.facility_id <> new_report.facility_id
      or (first_report.created_at, first_report.reference) >= (new_report.created_at, new_report.reference)
      or first_report.status in ('resolved', 'rejected', 'dismissed', 'merged')
      or first_report.withdrawn_at is not null or first_report.archived_at is not null
      or first_report.fake_report_at is not null or first_report.triage->>'demo_seed' is not null
      or new_report.status not in ('reported', 'needs_info', 'inspection')
      or new_report.withdrawn_at is not null or new_report.archived_at is not null
      or new_report.fake_report_at is not null or new_report.triage->>'demo_seed' is not null then
    raise exception 'The reports have changed. Choose an open earlier case and a newer report awaiting review at the same facility.';
  end if;
  update public.corrective_incident
  set merged_into = first_report.id, linked_reference = first_report.reference,
    linked_status = first_report.status, updated_at = now()
  where merged_into = new_report.id;
  update public.corrective_incident
  set status = 'merged', merged_into = first_report.id, linked_reference = first_report.reference,
    linked_status = first_report.status, updated_at = now()
  where id = new_report.id;
  update public.corrective_incident set updated_at = now() where id = first_report.id;
  perform uni360_private.corrective_log(new_report.id, 'Report merged', left(note, 2000));
  perform uni360_private.corrective_log(first_report.id, 'Duplicate report linked', 'Report CM-' || new_report.reference);
end;
$$;

create function public.corrective_merge_comparison(primary_id uuid, incoming_id uuid, note text)
returns void language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_merge_comparison(primary_id, incoming_id, note);
$$;
revoke all on function public.corrective_merge_comparison(uuid,uuid,text),
  uni360_private.corrective_merge_comparison(uuid,uuid,text) from public, anon;
grant execute on function public.corrective_merge_comparison(uuid,uuid,text),
  uni360_private.corrective_merge_comparison(uuid,uuid,text) to authenticated;

-- Consolidate open reports with identical issue text and facility, including past QR submissions.
do $$
declare
  item public.corrective_incident%rowtype;
  original uuid;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  for item in select * from public.corrective_incident
    where status in ('reported','merged') and repeat_of is null
      and withdrawn_at is null and archived_at is null and fake_report_at is null
      and triage->>'demo_seed' is null and title !~* '^\[demo\]'
    order by created_at, reference
  loop
    if item.reporter_id is not null then
      select i.id into original from uni360_private.corrective_matching_reports(
        item.facility_id, item.title, item.description) i
      where i.reporter_id = item.reporter_id
        and i.merged_into is distinct from item.id
        and (i.created_at, i.reference) < (item.created_at, item.reference)
      order by i.created_at, i.reference limit 1;
      if found then
        perform uni360_private.corrective_record_repeat(original, item.id);
        continue;
      end if;
    end if;
    perform uni360_private.group_corrective_report(item.id);
  end loop;
end;
$$;

notify pgrst, 'reload schema';

commit;
