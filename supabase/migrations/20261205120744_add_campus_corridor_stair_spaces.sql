begin;

with buildings as (
  select id, case
    when metadata->>'facility_type_label' = 'Lecture Hall' then 'lecture_hall'
    when name like 'Block %' then 'block'
    when name like 'Student Hostel %' then 'hostel'
  end as kind
  from public.preventive_facility
  where parent_id is null and facility_type = 'building' and is_active
), space_parents as (
  select b.id, b.kind from buildings b where b.kind = 'lecture_hall'
  union all
  select level.id, b.kind
  from buildings b
  join public.preventive_facility level on level.parent_id = b.id
  where b.kind in ('block', 'hostel') and level.facility_type = 'floor' and level.is_active
), spaces as (
  select p.id as parent_id, s.name, s.category
  from space_parents p
  cross join (
    values ('Stairs 1', 'Stairs', array['block', 'hostel', 'lecture_hall']),
           ('Stairs 2', 'Stairs', array['block', 'hostel', 'lecture_hall']),
           ('Corridor 1', 'Corridor', array['block', 'hostel']),
           ('Corridor 2', 'Corridor', array['block'])
  ) s(name, category, allowed_kinds)
  where p.kind = any(s.allowed_kinds)
)
-- Keep the stored room hierarchy key used by existing facility and QR workflows.
insert into public.preventive_facility (parent_id, name, facility_type, metadata)
select s.parent_id, s.name, 'room', jsonb_build_object('facility_type_label', s.category)
from spaces s
where not exists (
  select 1 from public.preventive_facility existing
  where existing.parent_id = s.parent_id and lower(btrim(existing.name)) = lower(s.name)
)
on conflict do nothing;

commit;
