create function public.corrective_reporting_qr_location(facility uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with recursive lineage as (
    select f.id, f.parent_id, f.name, f.facility_type, 0 as depth
    from public.preventive_facility f
    where f.id = facility and f.facility_type in ('building','floor','room')
      and uni360_private.preventive_facility_active(f.id)
    union all
    select f.id, f.parent_id, f.name, f.facility_type, l.depth + 1
    from public.preventive_facility f join lineage l on f.id = l.parent_id
  )
  select jsonb_build_object(
    'block', (array_agg(name order by depth) filter (where facility_type = 'building'))[1],
    'level', (array_agg(name order by depth) filter (where facility_type = 'floor'))[1],
    'room', (array_agg(name order by depth) filter (where facility_type = 'room'))[1]
  ) from lineage having count(*) > 0;
$$;
revoke all on function public.corrective_reporting_qr_location(uuid) from public;
grant execute on function public.corrective_reporting_qr_location(uuid) to anon, authenticated;
