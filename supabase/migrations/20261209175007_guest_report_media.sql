begin;

create table uni360_private.corrective_guest_upload (
  report_id uuid primary key,
  facility_id uuid not null,
  email text not null,
  ticket uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(),
  submitted boolean not null default false
);
alter table uni360_private.corrective_guest_upload enable row level security;
revoke all on uni360_private.corrective_guest_upload from public, anon, authenticated;
create index corrective_guest_upload_created_idx
  on uni360_private.corrective_guest_upload (created_at);

create function public.corrective_begin_guest_upload(report_id uuid, facility_id uuid, email text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  row_data uni360_private.corrective_guest_upload%rowtype;
  address text := lower(btrim(email));
begin
  if address is null or length(address) > 254
      or address !~ '^[^@[:space:]]+@(student[.])?tarc[.]edu[.]my$' then
    raise exception 'A TAR UMT email address is needed to track your report.';
  end if;
  if public.corrective_reporting_qr_location(facility_id) is null then
    raise exception 'Scan an active Reporting QR first.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 6);
  if (select count(*) from uni360_private.corrective_guest_upload
      where created_at > now() - interval '1 minute') >= 20
    or (select count(*) from uni360_private.corrective_guest_upload u
      where u.email = address and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Too many upload requests. Try again later.';
  end if;
  insert into uni360_private.corrective_guest_upload(report_id, facility_id, email)
    values ($1, $2, address) on conflict on constraint corrective_guest_upload_pkey do nothing;
  select * into row_data from uni360_private.corrective_guest_upload u where u.report_id = $1;
  if row_data.email is distinct from address or row_data.facility_id is distinct from $2
     or row_data.submitted or row_data.created_at < now() - interval '1 hour' then
    raise exception 'This upload session is unavailable. Open a new report.';
  end if;
  return row_data.ticket;
end;
$$;
revoke all on function public.corrective_begin_guest_upload(uuid,uuid,text) from public;
grant execute on function public.corrective_begin_guest_upload(uuid,uuid,text) to anon, authenticated;

create function public.corrective_guest_upload_allowed(report_id uuid, ticket uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from uni360_private.corrective_guest_upload u
    where u.report_id = $1 and u.ticket = $2 and not u.submitted
      and u.created_at >= now() - interval '1 hour');
$$;
revoke all on function public.corrective_guest_upload_allowed(uuid,uuid) from public, anon, authenticated;
grant execute on function public.corrective_guest_upload_allowed(uuid,uuid) to service_role;

create function public.corrective_submit_guest_with_evidence(payload jsonb, ticket uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  target uuid := (payload->>'id')::uuid;
  draft uni360_private.corrective_guest_upload%rowtype;
  prefix text := 'guest/' || target || '/' || ticket || '/';
  paths text[];
  voice text := payload->>'voice_path';
  receipt jsonb;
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
  receipt := public.corrective_submit_public_report(payload);
  update public.corrective_incident set report_attachments = paths, voice_path = voice,
    report_photo = paths[1] where id = target and reporter_id is null;
  update uni360_private.corrective_guest_upload set submitted = true where report_id = target;
  return receipt;
end;
$$;
revoke all on function public.corrective_submit_guest_with_evidence(jsonb,uuid) from public;
grant execute on function public.corrective_submit_guest_with_evidence(jsonb,uuid) to anon, authenticated;

create or replace function uni360_private.save_corrective_voice(target uuid, payload jsonb) returns void
language plpgsql set search_path = '' as $$
declare path text := payload->>'voice_path';
begin
  if path is null then return; end if;
  if not exists (
    select 1 from storage.objects where bucket_id = 'corrective-evidence'
      and name = path and owner_id = auth.uid()::text
      and path ~ ('^' || auth.uid() || '/' || target || '/report/[0-9a-f-]{36}\.(webm|m4a)$')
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
create policy corrective_native_voice_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'corrective-evidence' and uni360_private.corrective_active()
  and split_part(name, '/', 1) = auth.uid()::text
  and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/report/[0-9a-f-]{36}\.m4a$'
);

commit;
