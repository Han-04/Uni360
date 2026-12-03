update storage.buckets
set allowed_mime_types = array_append(allowed_mime_types, 'video/mp4')
where id = 'preventive-work-evidence'
  and not ('video/mp4' = any(allowed_mime_types));

alter policy preventive_evidence_upload on storage.objects
  with check (
    bucket_id = 'preventive-work-evidence'
    and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/camera-[0-9a-f]{32}\.(jpg|png|webp|mp4)$'
    and split_part(name, '/', 1) = (select auth.uid())::text
    and exists (
      select 1 from public.preventive_work_order o
      where o.id::text = split_part(name, '/', 2) and o.worker_id = (select auth.uid())
        and o.status = 'in_progress' and o.cancelled_at is null
        and public.can_read_own_workforce(o.worker_id)
    )
  );

create or replace function uni360_private.require_preventive_submission_evidence()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'submitted' and new.status = 'in_progress' then
    new.location_verified_at := null;
  end if;
  if new.status = 'submitted' and old.status is distinct from new.status then
    if new.location_verified_at is distinct from now() then
      raise exception 'Verify your campus location before submitting.' using errcode = '23514';
    end if;
    if not exists (
      select 1 from maintenance_api.preventive_work_evidence e
      where e.work_order_id = new.id and split_part(e.path, '/', 3) like 'camera-%'
    ) then
      raise exception 'Capture an evidence photo or video with the in-app camera before submitting.'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

-- Extend the existing camera action without changing its public RPC arguments.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.preventive_campus_action(uuid,text,double precision,double precision,double precision,timestamptz,text,text)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  photo_format constant text := '(jpg|png|webp)';
begin
  if length(original) - length(replace(original, photo_format, '')) <> length(photo_format) then
    raise exception 'Expected one evidence format check in %.', target;
  end if;
  execute replace(
    replace(original, photo_format, '(jpg|png|webp|mp4)'),
    'Take and attach a photo for this work order.',
    'Capture and attach a photo or video for this work order.'
  );
end;
$migration$;
