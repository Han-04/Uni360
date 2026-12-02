begin;

create function public.preventive_facility_page(
  parent_trail uuid[], search_text text, page_number integer
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  with request as (
    select parent_trail[cardinality(parent_trail)] as parent,
      lower(btrim(coalesce(search_text, ''))) as term
  ), candidates as materialized (
    select f.id, f.name, f.parent_id, f.facility_type, f.metadata, f.is_active
    from public.preventive_facility f cross join request r
    where (f.parent_id = r.parent
        or (r.parent is null and f.parent_id is null and f.facility_type = 'building'))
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

create function public.preventive_facility_branch_ids(target_facility uuid)
returns jsonb language sql stable security invoker set search_path = '' as $$
  with recursive branch(id) as (
    select f.id from public.preventive_facility f
    where f.id = target_facility and f.parent_id is not null
      and f.facility_type in ('floor', 'room', 'asset')
    union
    select f.id from public.preventive_facility f join branch b on f.parent_id = b.id
  )
  select coalesce(jsonb_agg(id order by id), '[]'::jsonb) from branch;
$$;

create function uni360_private.active_preventive_locations(toilets_only boolean)
returns table (id uuid, path text, building text)
language sql stable security invoker set search_path = '' as $$
  with recursive active_facilities as materialized (
    select f.id, f.parent_id, f.name,
      f.facility_type = 'room' and f.metadata->>'room_type' = 'toilet' as toilet
    from public.preventive_facility f where f.is_active
  ), locations(id, path, building, toilet) as (
    select f.id, f.name::text, f.name::text, f.toilet
    from active_facilities f where f.parent_id is null
    union all
    select f.id, l.path || ' / ' || f.name, l.building, f.toilet
    from active_facilities f join locations l on f.parent_id = l.id
  )
  select l.id, l.path, l.building from locations l
  where not coalesce(toilets_only, false) or l.toilet;
$$;

create function public.preventive_schedule_locations(
  search_text text, building_name text, toilets_only boolean, page_number integer
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  with locations as materialized (
    select * from uni360_private.active_preventive_locations(toilets_only)
  ), matches as materialized (
    select l.id, l.path from locations l
    where (coalesce(building_name, '') = '' or l.building = building_name)
      and strpos(lower(l.path), lower(btrim(coalesce(search_text, '')))) > 0
  )
  select jsonb_build_object(
    'rows', coalesce((
      select jsonb_agg(to_jsonb(p) order by p.path, p.id)
      from (
        select id, path from matches order by path, id
        limit 50 offset (greatest(0, page_number)::bigint * 50)
      ) p
    ), '[]'::jsonb),
    'total', (select count(*) from matches),
    'buildings', coalesce((
      select jsonb_agg(building order by building)
      from (select distinct l.building from locations l) b
    ), '[]'::jsonb)
  );
$$;

-- Fetch only the IDs and labels required for an explicit bulk selection.
create function public.preventive_schedule_location_matches(
  search_text text, building_name text, toilets_only boolean
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'path', l.path)), '[]'::jsonb)
  from uni360_private.active_preventive_locations(toilets_only) l
  where (coalesce(building_name, '') = '' or l.building = building_name)
    and strpos(lower(l.path), lower(btrim(coalesce(search_text, '')))) > 0;
$$;

revoke all on function public.preventive_facility_page(uuid[], text, integer),
  public.preventive_facility_branch_ids(uuid),
  uni360_private.active_preventive_locations(boolean),
  public.preventive_schedule_locations(text, text, boolean, integer),
  public.preventive_schedule_location_matches(text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.preventive_facility_page(uuid[], text, integer),
  public.preventive_facility_branch_ids(uuid),
  uni360_private.active_preventive_locations(boolean),
  public.preventive_schedule_locations(text, text, boolean, integer),
  public.preventive_schedule_location_matches(text, text, boolean)
  to authenticated;

notify pgrst, 'reload schema';

commit;
