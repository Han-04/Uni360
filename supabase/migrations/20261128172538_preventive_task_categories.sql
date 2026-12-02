begin;

create table maintenance_api.preventive_task_category (
  id uuid primary key default gen_random_uuid(),
  name text not null check (name = btrim(name) and char_length(name) between 1 and 120),
  default_checklist text[] not null default '{}'
);

create unique index preventive_task_category_name_idx
  on maintenance_api.preventive_task_category (lower(name));

alter table maintenance_api.preventive_task_category enable row level security;
revoke all on maintenance_api.preventive_task_category from public, anon, authenticated;
grant select, insert on maintenance_api.preventive_task_category to authenticated;
grant all on maintenance_api.preventive_task_category to service_role;

create policy task_category_read on maintenance_api.preventive_task_category
  for select to authenticated using ((select public.can_manage_workforce()));

create policy task_category_create on maintenance_api.preventive_task_category
  for insert to authenticated with check ((select public.can_manage_workforce()));

insert into maintenance_api.preventive_task_category (name, default_checklist) values
  ('Toilet Cleaning', array[
    'Clean fixtures', 'Mop floor', 'Refill soap and paper', 'Empty waste bins',
    'Report leaks or damaged fixtures'
  ]),
  ('Security Patrol', array[
    'Check entrances and exits', 'Check doors and gates', 'Inspect corridors and common areas',
    'Record incidents or hazards'
  ]),
  ('Facility Safety Inspection', array[
    'Check lighting', 'Check exit access', 'Record defects', 'Inspect floors and walkways'
  ]),
  ('Gardening and Weeding', array[
    'Remove weeds', 'Water plants', 'Trim overgrowth', 'Clear garden waste',
    'Report damaged plants or equipment'
  ]),
  ('Mosquito Control Site Check', array[
    'Check for standing water', 'Record affected locations', 'Submit site notes',
    'Check drains and gutters'
  ]);

notify pgrst, 'reload schema';

commit;
