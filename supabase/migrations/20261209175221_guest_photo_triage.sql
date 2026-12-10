create or replace function public.corrective_submit_guest_with_evidence(payload jsonb, ticket uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  draft uni360_private.corrective_guest_upload%rowtype;
  prefix text := 'guest/' || target || '/' || ticket || '/';
  paths text[];
  voice text := payload->>'voice_path';
  receipt jsonb;
  primary_path text;
  finding jsonb;
  priorities constant text[] := array['Low','Medium','High','Critical'];
begin
  select * into draft from uni360_private.corrective_guest_upload u
    where u.report_id = target and u.ticket = $2 for update;
  if not found or draft.created_at < now() - interval '1 hour' then
    raise exception 'This upload session expired. Open a new report.';
  end if;
  if draft.facility_id is distinct from (payload->>'facility_id')::uuid
      or draft.email is distinct from lower(btrim(payload->>'email')) then
    raise exception 'The report location and email must match its upload session.';
  end if;
  if draft.submitted then
    return (select jsonb_build_object('reference', i.reference)
      from public.corrective_incident i where i.id = target);
  end if;
  if jsonb_typeof(payload->'attachments') is distinct from 'array'
      or jsonb_array_length(payload->'attachments') not between 1 and 7 then
    raise exception 'Attach at least one photo or video.';
  end if;
  select array_agg(distinct value) into paths from jsonb_array_elements_text(payload->'attachments');
  if exists (select 1 from unnest(paths) p where p is null or
      left(p, length(prefix)) <> prefix or
      substring(p from length(prefix) + 1) !~ '^[0-6]\.(jpg|png|webp|mp4|mov)$'
      or not exists (select 1 from storage.objects o where o.bucket_id = 'corrective-evidence' and o.name = p))
      or (select count(*) from unnest(paths) p where p ~ '\.(mp4|mov)$') > 2
      or (select count(*) from unnest(paths) p where p ~ '\.(jpg|png|webp)$') > 5 then
    raise exception 'Check the attached photos and videos and try again.';
  end if;
  if voice is not null and (voice not in (prefix || '7.webm', prefix || '7.m4a')
      or not exists (select 1 from storage.objects o where o.bucket_id = 'corrective-evidence' and o.name = voice)) then
    raise exception 'Record the voice message again.';
  end if;
  select o.name, o.user_metadata->'guest_finding' into primary_path, finding
    from storage.objects o
    where o.bucket_id = 'corrective-evidence' and o.name = any(paths)
    order by array_position(priorities, o.user_metadata->'guest_finding'->>'priority') desc nulls last,
      (o.name ~ '\.(jpg|png|webp)$') desc, o.name
    limit 1;
  receipt := public.corrective_submit_public_report(payload);
  update public.corrective_incident i set report_attachments = paths, voice_path = voice,
    report_photo = primary_path,
    urgency = priorities[greatest(array_position(priorities, i.urgency),
      array_position(priorities, finding->>'priority'))],
    triage = coalesce(i.triage, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
      'vision_status', finding->>'vision_status', 'observation', finding->>'observation',
      'photo_category', finding->>'category', 'photo_priority', finding->>'priority',
      'priority', priorities[greatest(array_position(priorities, i.urgency),
        array_position(priorities, finding->>'priority'))]
    ))
  where id = target and reporter_id is null;
  update uni360_private.corrective_guest_upload set submitted = true where report_id = target;
  return receipt;
end;
$$;
