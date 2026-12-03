begin;

-- Managed avatars use the same account folder as self-uploaded avatars.
-- The Edge Function uses the service role, so its upload has no worker owner ID.
alter policy account_photo_read on storage.objects
  using (
    bucket_id = 'account-photos'
    and (owner_id = (select auth.uid())::text or split_part(name, '/', 1) = (select auth.uid())::text)
    and exists (select 1 from public.account a where a.user_id = (select auth.uid()) and a.is_active)
  );

alter policy account_photo_cleanup on storage.objects
  using (
    bucket_id = 'account-photos'
    and (owner_id = (select auth.uid())::text or split_part(name, '/', 1) = (select auth.uid())::text)
    and exists (select 1 from public.account a
      where a.user_id = (select auth.uid()) and a.is_active
        and a.profile_photo_path is distinct from storage.objects.name)
  );

alter policy account_photo_worker_administrator_read on storage.objects
  using (
    bucket_id = 'account-photos'
    and uni360_private.administrator_can_read_worker_photo(name, split_part(name, '/', 1))
  );

alter policy notification_sender_photo_read on storage.objects
  using (
    bucket_id = 'account-photos'
    and uni360_private.notification_sender_photo(name, split_part(name, '/', 1))
  );

create or replace function public.preventive_facility_page(
  parent_trail uuid[], search_text text, page_number integer
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  with request as (
    select parent_trail[cardinality(parent_trail)] as parent,
      lower(btrim(coalesce(search_text, ''))) as term
  ), candidates as materialized (
    select f.id, f.name, f.parent_id, f.facility_type, f.metadata, f.is_active
    from public.preventive_facility f cross join request r
    where (f.parent_id = r.parent or (r.parent is null and f.parent_id is null))
      and not (f.metadata @> '{"arena_replaced": true}' or f.metadata @> '{"catalog_removed": true}')
      and strpos(lower(f.name), r.term) > 0
    order by f.name, f.id
    limit 11 offset (greatest(0, page_number)::bigint * 10)
  )
  select jsonb_build_object(
    'trail', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', f.id, 'name', f.name, 'parent_id', f.parent_id,
        'facility_type', f.facility_type, 'metadata', f.metadata,
        'is_active', f.is_active,
        'effective_active', uni360_private.preventive_facility_active(f.id)
      ))
      from public.preventive_facility f where f.id = any(parent_trail)
    ), '[]'::jsonb),
    'rows', coalesce((
      select jsonb_agg(to_jsonb(p) || jsonb_build_object(
        'effective_active', uni360_private.preventive_facility_active(p.id)
      ) order by p.name, p.id)
      from (select * from candidates order by name, id limit 10) p
    ), '[]'::jsonb),
    'hasNext', (select count(*) > 10 from candidates)
  );
$$;

commit;
