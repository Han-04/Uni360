begin;

create policy corrective_work_media_insert on storage.objects
for insert to authenticated with check (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and split_part(name, '/', 1) = auth.uid()::text
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/work/[0-9a-f-]{36}\.(mp4|mov|m4a)$'
  and exists (select 1 from public.corrective_incident i
    where i.id::text = split_part(name, '/', 2)
      and i.worker_id = auth.uid() and i.status = 'in_progress')
);
update storage.buckets set allowed_mime_types = array_append(allowed_mime_types, 'audio/mp4')
where id = 'corrective-evidence' and not ('audio/mp4' = any(allowed_mime_types));

create function uni360_private.corrective_worker_evidence(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  item public.corrective_incident%rowtype;
  evidence text := payload->>'path';
  extension text := substring(evidence from '\.([a-z0-9]+)$');
  media_type text;
  result text;
begin
  if command = 'check_in' then
    result := uni360_private.corrective_worker_action(target, command, payload);
    if result = 'checked_in' then
      return uni360_private.corrective_worker_action(target, 'start', '{}'::jsonb);
    end if;
    return result;
  end if;

  select * into item from public.corrective_incident
    where id = target and worker_id = auth.uid()
      and public.can_read_own_workforce(worker_id) for update;
  if not found then
    raise exception 'This assignment is unavailable to your account.' using errcode = '42501';
  end if;
  if command = 'submit_evidence' and item.status = 'submitted' then return item.status; end if;
  if item.status <> 'in_progress' then raise exception 'Refresh the assignment before editing evidence.'; end if;
  if (payload->>'attempt')::integer is distinct from item.attempt then
    raise exception 'This draft belongs to a different repair visit.';
  end if;

  if command = 'remove_evidence' then
    delete from maintenance_api.corrective_photo
      where incident_id = target and attempt = item.attempt and path = evidence;
  elsif command = 'submit_evidence' then
    if not exists (select 1 from maintenance_api.corrective_photo
        where incident_id = target and attempt = item.attempt and path ~ '\.(jpg|png|webp)$') then
      raise exception 'Take at least one repair photo.';
    end if;
    if not exists (select 1 from maintenance_api.corrective_photo
        where incident_id = target and attempt = item.attempt and path ~ '\.m4a$') then
      raise exception 'Record a voice update before submitting.';
    end if;
    update maintenance_api.corrective_visit set submitted_at = now()
      where incident_id = target and attempt = item.attempt;
    update public.corrective_incident set status = 'submitted', updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Evidence submitted');
    return 'submitted';
  elsif command = 'add_evidence' then
    media_type := case when extension in ('jpg','png','webp') then 'photo'
      when extension in ('mp4','mov') then 'video' when extension = 'm4a' then 'voice' end;
    if media_type is null or not exists (
        select 1 from storage.objects where bucket_id = 'corrective-evidence'
          and name = evidence and owner_id = auth.uid()::text
          and name ~ ('^' || auth.uid() || '/' || target || '/work/[0-9a-f-]{36}\.' || extension || '$')
      ) then raise exception 'The evidence file could not be verified.'; end if;
    if exists (select 1 from maintenance_api.corrective_photo
      where incident_id = target and attempt = item.attempt and path = evidence) then return item.status; end if;
    if (select count(*) from maintenance_api.corrective_photo
        where incident_id = target and attempt = item.attempt and path ~
          case media_type when 'photo' then '\.(jpg|png|webp)$' when 'video' then '\.(mp4|mov)$' else '\.m4a$' end)
      >= (case when media_type = 'photo' then 5 else 1 end) then
      raise exception 'Remove existing evidence of this type before adding more.';
    end if;
    insert into maintenance_api.corrective_photo (path, incident_id, attempt)
      values (evidence, target, item.attempt);
  else
    raise exception 'Unknown evidence action.';
  end if;
  return item.status;
end;
$$;
revoke all on function uni360_private.corrective_worker_evidence(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_worker_evidence(uuid,text,jsonb) to authenticated;

create or replace function public.corrective_worker(target uuid, command text, payload jsonb)
returns text language sql security invoker set search_path = '' as $$
  select case when command = 'request_help' then
    uni360_private.corrective_assistance(target, command, payload)
  when command in ('check_in','add_evidence','remove_evidence','submit_evidence') then
    uni360_private.corrective_worker_evidence(target, command, payload)
  else uni360_private.corrective_worker_action(target, command, payload) end;
$$;

commit;
