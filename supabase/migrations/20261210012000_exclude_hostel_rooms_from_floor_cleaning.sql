-- Exclude Student Hostel private rooms from Mop Floor and Sweep Floor cleaning schedules,
-- while keeping Student Hostel corridors, stairs, and toilets eligible.
begin;

-- 1. Update cleaning_space_type so hostel rooms are never classified as cleanable 'room' spaces.
create or replace function uni360_private.cleaning_space_type(kind text, metadata jsonb)
returns text language sql immutable set search_path = '' as $$
  select case
    when kind = 'building' and lower(btrim(metadata->>'facility_type_label')) = 'lecture hall' then 'lecture_hall'
    when kind <> 'room' then null
    when metadata->>'room_type' = 'toilet' or lower(btrim(metadata->>'facility_type_label')) = 'toilet' then 'toilet'
    when lower(btrim(metadata->>'facility_type_label')) = 'corridor' then 'corridor'
    when lower(btrim(metadata->>'facility_type_label')) in ('stairs','stair','stairwell','staircase') then 'stairs'
    when lower(btrim(metadata->>'facility_type_label')) = 'lecture hall' then 'lecture_hall'
    when metadata->>'room_type' = 'hostel_room'
      or lower(btrim(metadata->>'facility_type_label')) in ('hostel room', 'student hostel room', 'dormitory', 'bedroom')
      then null
    else 'room'
  end;
$$;
revoke all on function uni360_private.cleaning_space_type(text, jsonb) from public, anon, authenticated;

-- 2. Tag existing private rooms inside Student Hostel buildings with room_type = 'hostel_room'
--    (leaving toilets, corridors, and stairs untouched).
with recursive tree as (
  select f.id, f.parent_id, f.name as building_name, f.facility_type, f.metadata
  from public.preventive_facility f
  where f.parent_id is null
  union all
  select c.id, c.parent_id, t.building_name, c.facility_type, c.metadata
  from public.preventive_facility c
  join tree t on t.id = c.parent_id
), hostel_private_rooms as (
  select id
  from tree
  where building_name ilike 'Student Hostel%'
    and facility_type = 'room'
    and uni360_private.cleaning_space_type(facility_type, metadata) = 'room'
)
update public.preventive_facility f
set metadata = jsonb_set(
  coalesce(f.metadata, '{}'::jsonb) || jsonb_build_object('room_type', 'hostel_room'),
  '{facility_type_label}',
  to_jsonb(coalesce(nullif(btrim(f.metadata->>'facility_type_label'), ''), 'Hostel Room')),
  true
)
from hostel_private_rooms r
where f.id = r.id;

-- 3. Deactivate any existing Mop Floor / Sweep Floor recurring plans attached to hostel private rooms.
update public.preventive_task_plan p
set is_active = false
from public.preventive_facility f,
     maintenance_api.preventive_task_definition d
where p.facility_id = f.id
  and p.task_definition_id = d.id
  and p.is_active = true
  and f.metadata->>'room_type' = 'hostel_room'
  and lower(btrim(d.title)) in ('mop floor', 'sweep floor');

-- 4. Guard preventive_picker_locations so even newly added untagged rooms inside Student Hostel
--    buildings are excluded when filtering by cleaning space types (e.g. Mop Floor / Sweep Floor),
--    while corridors, stairs, and toilets remain included.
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
      uni360_private.facility_space_category(f.facility_type, f.metadata) as category,
      f.last_serviced_on
    from uni360_private.active_preventive_locations(false, false) l
    join public.preventive_facility f on f.id = l.id
    where public.can_manage_workforce()
      and (
        coalesce(cardinality(allowed_space_types), 0) = 0
        or (
          uni360_private.cleaning_space_type(f.facility_type, f.metadata) = any(allowed_space_types)
          and not (
            l.building ilike 'Student Hostel%'
            and uni360_private.cleaning_space_type(f.facility_type, f.metadata) = 'room'
          )
        )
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

-- 5. Apply the same guard to cleaning_schedule_locations.
create or replace function public.cleaning_schedule_locations(
  space_types text[], search_text text, building_name text, page_number integer
) returns jsonb language sql stable set search_path = '' as $$
  with locations as materialized (
    select l.* from uni360_private.active_preventive_locations(false,false) l
    join public.preventive_facility f on f.id=l.id
    where public.can_manage_workforce()
      and uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(space_types)
      and not (
        l.building ilike 'Student Hostel%'
        and uni360_private.cleaning_space_type(f.facility_type,f.metadata)='room'
      )
  ), matching as materialized (
    select * from locations l where (building_name='' or l.building=building_name)
      and strpos(lower(l.path),lower(btrim(search_text)))>0
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.path,p.id) from (
      select * from matching order by path,id
      limit case when page_number is null then null else 50 end
      offset greatest(0,page_number)::bigint*50
    ) p),'[]'::jsonb),
    'total',(select count(*) from matching),
    'buildings',coalesce((select jsonb_agg(building order by building)
      from (select distinct building from locations) b),'[]'::jsonb)
  );
$$;
revoke all on function public.cleaning_schedule_locations(text[],text,text,integer) from public,anon,authenticated;
grant execute on function public.cleaning_schedule_locations(text[],text,text,integer) to authenticated;

notify pgrst, 'reload schema';
commit;
