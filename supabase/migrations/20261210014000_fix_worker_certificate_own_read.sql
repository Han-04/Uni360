-- Restore and harden Storage RLS so active workers can create signed URLs
-- and preview their own uploaded certificates in the worker-certificates bucket.
begin;

create or replace function uni360_private.worker_owns_certificate_object(object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from uni360_data.maintenance_workforce c
    join public.account a on a.user_id = c.worker_id
    where c.record_kind = 'worker_certification'
      and c.worker_id = (select auth.uid())
      and c.document_path = object_name
      and a.is_active
  );
$$;

revoke all on function uni360_private.worker_owns_certificate_object(text)
  from public, anon, authenticated;
grant execute on function uni360_private.worker_owns_certificate_object(text)
  to authenticated;

drop policy if exists worker_certificate_storage_own_read on storage.objects;

create policy worker_certificate_storage_own_read
  on storage.objects for select to authenticated
  using (
    bucket_id = 'worker-certificates'
    and (select uni360_private.worker_owns_certificate_object(storage.objects.name))
  );

commit;
