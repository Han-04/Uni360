begin;

drop function if exists public.preventive_picker_locations(text, text, text, text[], text[], integer);

create or replace function public.preventive_picker_locations(
  search_text text default '',
  building_name text default '',
  space_category text default '',
  space_categories text[] default '{}'::text[],
  allowed_space_types text[] default '{}'::text[],
  allowed_categories text[] default '{}'::text[],
  page_number integer default 0
) returns jsonb language sql stable set search_path = '' as $$
  with locations as materialized (
    select l.id, l.path, l.building,
      uni360_private.facility_space_category(f.facility_type, f.metadata) as category
    from uni360_private.active_preventive_locations(false, false) l
    join public.preventive_facility f on f.id = l.id
    where public.can_manage_workforce()
      and (
        coalesce(cardinality(allowed_space_types), 0) = 0
        or uni360_private.cleaning_space_type(f.facility_type, f.metadata) = any(allowed_space_types)
      )
      and (
        coalesce(cardinality(allowed_categories), 0) = 0
        or lower(uni360_private.facility_space_category(f.facility_type, f.metadata)) = any(
          select lower(btrim(c)) from unnest(allowed_categories) c where btrim(c) <> ''
        )
      )
  ), matching as materialized (
    select * from locations l
    where (coalesce(building_name, '') = '' or l.building = building_name)
      and (
        case
          when coalesce(cardinality(space_categories), 0) > 0 then
            lower(l.category) = any(
              select lower(btrim(c)) from unnest(space_categories) c where btrim(c) <> ''
            )
          when coalesce(btrim(space_category), '') <> '' then
            lower(l.category) = lower(btrim(space_category))
          else true
        end
      )
      and (coalesce(btrim(search_text), '') = '' or strpos(lower(l.path), lower(btrim(search_text))) > 0)
  )
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(to_jsonb(p) order by p.path, p.id) from (
      select * from matching order by path, id
      limit case when page_number is null then null else 50 end
      offset case when page_number is null then 0 else greatest(0, page_number)::bigint * 50 end
    ) p), '[]'::jsonb),
    'total', (select count(*) from matching),
    'buildings', coalesce((select jsonb_agg(building order by building)
      from (select distinct building from locations where building is not null and building <> '') b), '[]'::jsonb),
    'categories', coalesce((select jsonb_agg(category order by category)
      from (select distinct category from locations where category is not null and category <> '') c), '[]'::jsonb)
  );
$$;

revoke all on function public.preventive_picker_locations(text, text, text, text[], text[], text[], integer) from public, anon, authenticated;
grant execute on function public.preventive_picker_locations(text, text, text, text[], text[], text[], integer) to authenticated;

notify pgrst, 'reload schema';
commit;
