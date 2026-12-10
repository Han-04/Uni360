begin;

alter table public.corrective_incident
  add column assistance_voices text[] not null default '{}',
  add column escalation_voices text[] not null default '{}',
  add column resume_voices text[] not null default '{}',
  add column assistance_decline_reason text,
  add column resume_instructions text;

create function uni360_private.corrective_reset_dispatch_reply() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.worker_id is distinct from old.worker_id then
    new.resume_voices := '{}';
    new.resume_instructions := null;
    new.assistance_decline_reason := null;
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.corrective_reset_dispatch_reply() from public, anon, authenticated;
create trigger corrective_reset_dispatch_reply before update of worker_id on public.corrective_incident
for each row execute function uni360_private.corrective_reset_dispatch_reply();

create policy corrective_dispatch_voice_upload on storage.objects for insert to authenticated
with check (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and split_part(name, '/', 1) = auth.uid()::text
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/dispatch_voice/[0-9a-f-]{36}\.(webm|m4a)$'
  and exists (
    select 1 from public.corrective_incident i
    where i.id::text = split_part(name, '/', 2)
      and (i.worker_id = auth.uid() or public.can_manage_workforce())
  )
);

create policy corrective_dispatch_voice_read on storage.objects for select to authenticated
using (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and exists (
    select 1 from public.corrective_incident i
    where i.id::text = split_part(name, '/', 2)
      and (
        public.can_manage_workforce()
        and name = any(i.assistance_voices || i.escalation_voices || i.resume_voices)
        or i.worker_id = auth.uid() and name = any(i.resume_voices)
      )
  )
);

create policy corrective_dispatch_voice_keep on storage.objects as restrictive for delete to authenticated
using (
  bucket_id <> 'corrective-evidence' or split_part(name, '/', 3) <> 'dispatch_voice'
  or not exists (
    select 1 from public.corrective_incident i
    where i.id::text = split_part(name, '/', 2)
      and name = any(i.assistance_voices || i.escalation_voices || i.resume_voices)
  )
);

create function uni360_private.corrective_dispatch_voice_paths(target uuid, payload jsonb, minimum integer)
returns text[] language plpgsql set search_path = '' as $$
declare
  paths text[];
  recordings jsonb := coalesce(payload->'voice_paths', '[]'::jsonb);
begin
  if jsonb_typeof(recordings) <> 'array' then
    raise exception 'Provide valid voice recordings.';
  end if;
  if jsonb_array_length(recordings) not between minimum and 5 then
    raise exception 'Record up to five voice messages. Worker requests require at least one.';
  end if;
  paths := array(select jsonb_array_elements_text(recordings));
  if cardinality(paths) <> (select count(distinct path) from unnest(paths) path)
    or exists (
      select 1 from unnest(paths) path
      where path !~ ('^' || auth.uid() || '/' || target || '/dispatch_voice/[0-9a-f-]{36}\.(webm|m4a)$')
        or not exists (
          select 1 from storage.objects o where o.bucket_id = 'corrective-evidence'
            and o.name = path and o.owner_id = auth.uid()::text
        )
    ) then
    raise exception 'A voice recording could not be verified.';
  end if;
  return paths;
end;
$$;

create function uni360_private.corrective_alert_admins(target uuid, alert_title text, incident_title text)
returns void language sql set search_path = '' as $$
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
  select a.user_id, target, alert_title, incident_title
  from public.account a
  where a.is_active and a.role in ('administrator', 'super_administrator');
$$;

revoke all on function uni360_private.corrective_dispatch_voice_paths(uuid,jsonb,integer),
  uni360_private.corrective_alert_admins(uuid,text,text) from public, anon, authenticated;

create or replace function uni360_private.corrective_assistance(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  item public.corrective_incident%rowtype;
  selected uuid[];
  names text[];
  paths text[];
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
    paths := uni360_private.corrective_dispatch_voice_paths(target, payload, 1);
    update public.corrective_incident
      set assistance_requested_at = now(), assistance_voices = paths,
          assistance_decline_reason = null, updated_at = now()
      where id = target;
    perform uni360_private.corrective_log(target, 'Worker requested assistance');
    perform uni360_private.corrective_alert_admins(target, 'Worker requested assistance', item.title);
    return item.status;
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

CREATE OR REPLACE FUNCTION uni360_private.corrective_worker_action(target uuid, command text, payload jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  item public.corrective_incident%rowtype;
  paths text[];
begin
  if command <> 'escalate_repair' then
    return uni360_private.corrective_worker(target, command, payload);
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target and worker_id = auth.uid() for update;
  if not found or item.status <> 'in_progress' or not uni360_private.corrective_active() then
    raise exception 'Only the assigned worker can escalate a repair in progress.' using errcode = '42501';
  end if;
  paths := uni360_private.corrective_dispatch_voice_paths(target, payload, 1);
  update public.corrective_incident
    set status = 'escalated', escalation_voices = paths, resume_voices = '{}',
        resume_instructions = null, updated_at = now()
    where id = target;
  perform uni360_private.corrective_log(target, 'Escalated');
  perform uni360_private.corrective_alert_admins(target, 'Repair escalation needs review', item.title);
  return 'escalated';
end;
$function$;

create or replace function uni360_private.corrective_admin_review_request(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.corrective_incident%rowtype;
  paths text[];
  note text := btrim(coalesce(payload->>'note',''));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if command not in ('review_escalation_resume','review_escalation_reassign','decline_assistance') then
    return uni360_private.corrective_review_action(target, command, payload);
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or item.worker_id is null or item.archived_at is not null or item.withdrawn_at is not null then
    raise exception 'This request is no longer available.';
  end if;
  if char_length(note) > 2000 or (command <> 'review_escalation_resume' and char_length(note) < 3) then
    raise exception 'Enter a short reason for the decision.';
  end if;
  if command = 'decline_assistance' then
    if item.assistance_requested_at is null or
        item.assistance_requested_at is distinct from (payload->>'requested_at')::timestamptz then
      raise exception 'Refresh the incident to view the current assistance request.';
    end if;
    update public.corrective_incident
      set assistance_requested_at = null, assistance_decline_reason = note, updated_at = now()
      where id = target;
    perform uni360_private.corrective_log(target, 'Assistance declined', note);
    insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
      values (item.worker_id, target, 'Assistance declined', item.title);
    return item.status;
  end if;
  if item.status <> 'escalated' then raise exception 'This repair is no longer awaiting escalation review.'; end if;
  if command = 'review_escalation_resume' then
    paths := uni360_private.corrective_dispatch_voice_paths(target, payload, 0);
    if char_length(note) < 3 and cardinality(paths) = 0 then
      raise exception 'Provide written or voice instructions for the worker.';
    end if;
    if not exists (
      select 1 from maintenance_api.corrective_visit v
      where v.incident_id = target and v.attempt = item.attempt
        and v.worker_id = item.worker_id and v.started_at is not null
    ) then
      raise exception 'This repair has no started visit to resume. Return it to dispatch.';
    end if;
    update public.corrective_incident
      set status = 'in_progress', due_at = now() + interval '1 hour',
          resume_voices = paths, resume_instructions = nullif(note, ''), updated_at = now()
      where id = target;
    perform uni360_private.corrective_log(target, 'Escalation reviewed - repair resumed', nullif(note, ''));
    insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
      values (item.worker_id, target, 'Repair resumed', item.title);
    return 'in_progress';
  end if;
  update public.corrective_incident set worker_id = null, worker_name = null, attempt = item.attempt + 1,
    status = 'approved', due_at = null, updated_at = now() where id = target;
  perform uni360_private.corrective_log(target, 'Escalation reviewed â returned to dispatch', note);
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
    select recipient, target, 'Assignment transferred', item.title
    from unnest(array_append(item.helper_ids, item.worker_id)) recipient;
  return 'approved';
end;
$$;

revoke all on function uni360_private.corrective_admin_review_request(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_admin_review_request(uuid,text,jsonb) to authenticated;

create or replace function public.corrective_admin(target uuid, command text, payload jsonb)
returns text language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_admin_review_request(target, command, payload);
$$;

commit;
