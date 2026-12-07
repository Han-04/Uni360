alter table public.corrective_incident
  add column report_attachments text[] not null default '{}',
  add column voice_path text;

create table uni360_private.corrective_voice_transcript (
  incident_id uuid primary key references public.corrective_incident(id) on delete cascade,
  transcript text not null check (char_length(transcript) <= 8000)
);
alter table uni360_private.corrective_voice_transcript enable row level security;
revoke all on uni360_private.corrective_voice_transcript from public, anon, authenticated;

create function uni360_private.save_corrective_voice(target uuid, payload jsonb) returns void
language plpgsql set search_path = '' as $$
declare path text := payload->>'voice_path';
begin
  if path is null then return; end if;
  if not exists (
    select 1 from storage.objects where bucket_id = 'corrective-evidence'
      and name = path and owner_id = auth.uid()::text
      and path ~ ('^' || auth.uid() || '/' || target || '/report/[0-9a-f-]{36}\.webm$')
  ) then raise exception 'Voice recording could not be verified.'; end if;
  update public.corrective_incident set voice_path = path
    where id = target and reporter_id = auth.uid();
  if found then
    insert into uni360_private.corrective_voice_transcript(incident_id, transcript)
      values (target, left(coalesce(payload->>'voice_transcript',''), 8000))
      on conflict (incident_id) do update set transcript = excluded.transcript;
  end if;
end;
$$;
revoke all on function uni360_private.save_corrective_voice(uuid,jsonb) from public, anon, authenticated;

create function public.corrective_voice_transcript(target uuid) returns text
language sql stable security definer set search_path = '' as $$
  select transcript from uni360_private.corrective_voice_transcript
  where incident_id = target and public.can_manage_workforce();
$$;
revoke all on function public.corrective_voice_transcript(uuid) from public, anon;
grant execute on function public.corrective_voice_transcript(uuid) to authenticated;

update storage.buckets set allowed_mime_types = array_append(allowed_mime_types, 'audio/webm')
  where id = 'corrective-evidence' and not ('audio/webm' = any(allowed_mime_types));

create policy corrective_voice_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and split_part(name, '/', 1) = auth.uid()::text
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/report/[0-9a-f-]{36}\.webm$'
);

create function uni360_private.set_corrective_attachments(target uuid, items jsonb) returns void
language plpgsql set search_path = '' as $$
declare
  paths text[];
begin
  if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) > 7 then
    raise exception 'Attach up to five photos and two videos.';
  end if;
  select coalesce(array_agg(distinct value), '{}') into paths from jsonb_array_elements_text(items);
  if exists (select 1 from unnest(paths) p where p is null
      or not uni360_private.corrective_owned_photo(p, target, 'report'))
     or (select count(*) from unnest(paths) p where p ~ '\.(mp4|mov)$') > 2
     or (select count(*) from unnest(paths) p where p ~ '\.(jpg|png|webp)$') > 5 then
    raise exception 'Verify attachments and keep the report within five photos and two videos.';
  end if;
  update public.corrective_incident set report_attachments = paths
    where id = target and reporter_id = auth.uid();
end;
$$;
revoke all on function uni360_private.set_corrective_attachments(uuid,jsonb) from public, anon, authenticated;

create function uni360_private.corrective_report_with_attachments(payload jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare target uuid;
begin
  target := uni360_private.corrective_smart_report(payload);
  if payload ? 'attachments' then
    perform uni360_private.set_corrective_attachments(target, payload->'attachments');
  end if;
  perform uni360_private.save_corrective_voice(target, payload);
  return target;
end;
$$;

create function uni360_private.corrective_reporter_with_attachments(target uuid, command text, payload jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform uni360_private.corrective_smart_reporter(target, command, payload);
  if command = 'edit' and payload ? 'attachments' then
    perform uni360_private.set_corrective_attachments(target, payload->'attachments');
  end if;
  if command = 'edit' then
    perform uni360_private.save_corrective_voice(target, payload);
  end if;
end;
$$;
revoke all on function uni360_private.corrective_report_with_attachments(jsonb),
  uni360_private.corrective_reporter_with_attachments(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_report_with_attachments(jsonb),
  uni360_private.corrective_reporter_with_attachments(uuid,text,jsonb) to authenticated;

create or replace function public.corrective_report(payload jsonb) returns uuid
language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_report_with_attachments(payload);
$$;
create or replace function public.corrective_reporter(target uuid, command text, payload jsonb) returns void
language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_reporter_with_attachments(target, command, payload);
$$;

create or replace function uni360_private.corrective_registered_photo(object_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.corrective_incident
    where report_photo = object_path or object_path = any(prior_report_photos)
      or object_path = any(report_attachments) or voice_path = object_path)
    or exists (select 1 from maintenance_api.corrective_photo where path = object_path);
$$;

alter policy corrective_evidence_read on storage.objects using (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active() and (
    (owner_id = auth.uid()::text and not uni360_private.corrective_registered_photo(name))
    or exists (select 1 from public.corrective_incident i where
      i.report_photo = objects.name or objects.name = any(i.report_attachments)
      or (i.voice_path = objects.name and (i.reporter_id = auth.uid()
        or (select public.can_manage_workforce())))
      or (objects.name = any(i.prior_report_photos)
        and (i.reporter_id = auth.uid() or (select public.can_manage_workforce()))))
    or exists (select 1 from maintenance_api.corrective_photo p where p.path = objects.name)
  )
);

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
      when raw_text ~* 'flood|burst pipe|heavy leak|major leak|overflowing water|water.{0,24}(socket|outlet|wiring)|power outage|out of service|broken glass|chemical spill|blocked exit' then 'High'
      when raw_text ~* '(air ?con|air conditioner|air conditioning|ac unit)' and raw_text ~* '(drip|droplet|small leak|slow leak|minor leak)' then 'Low'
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
