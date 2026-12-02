begin;

create function uni360_private.active_preventive_locations(
  toilets_only boolean, top_level_only boolean
) returns table (id uuid, path text, building text, is_top_level boolean)
language sql stable security invoker set search_path = '' as $$
  select f.id, f.name::text, f.name::text, true
  from public.preventive_facility f
  where coalesce(top_level_only, false) and f.parent_id is null and f.is_active
    and (not coalesce(toilets_only, false)
      or (f.facility_type = 'room' and f.metadata->>'room_type' = 'toilet'))
  union all
  select l.id, l.path, l.building, f.parent_id is null
  from uni360_private.active_preventive_locations(toilets_only) l
  join public.preventive_facility f on f.id = l.id
  where not coalesce(top_level_only, false);
$$;

-- Keep the existing RPC signatures available to older admin clients.
create function public.preventive_schedule_locations(
  search_text text, building_name text, toilets_only boolean, page_number integer,
  top_level_only boolean
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  with locations as materialized (
    select * from uni360_private.active_preventive_locations(toilets_only, top_level_only)
  ), matches as materialized (
    select l.id, l.path, l.is_top_level from locations l
    where (coalesce(building_name, '') = '' or l.building = building_name)
      and strpos(lower(l.path), lower(btrim(coalesce(search_text, '')))) > 0
  )
  select jsonb_build_object(
    'rows', coalesce((
      select jsonb_agg(to_jsonb(p) order by p.path, p.id)
      from (
        select id, path, is_top_level from matches order by path, id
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

create function public.preventive_schedule_location_matches(
  search_text text, building_name text, toilets_only boolean, top_level_only boolean
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', l.id, 'path', l.path, 'is_top_level', l.is_top_level)
    order by l.path, l.id
  ), '[]'::jsonb)
  from uni360_private.active_preventive_locations(toilets_only, top_level_only) l
  where (coalesce(building_name, '') = '' or l.building = building_name)
    and strpos(lower(l.path), lower(btrim(coalesce(search_text, '')))) > 0;
$$;

revoke all on function uni360_private.active_preventive_locations(boolean, boolean),
  public.preventive_schedule_locations(text, text, boolean, integer, boolean),
  public.preventive_schedule_location_matches(text, text, boolean, boolean)
  from public, anon, authenticated;
grant execute on function uni360_private.active_preventive_locations(boolean, boolean),
  public.preventive_schedule_locations(text, text, boolean, integer, boolean),
  public.preventive_schedule_location_matches(text, text, boolean, boolean)
  to authenticated;

notify pgrst, 'reload schema';
commit;
