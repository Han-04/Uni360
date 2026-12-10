with routing(category, previous_role, workforce_role) as (
  values
    ('Air conditioning', 'air conditioning technician', 'Facilities Maintenance Technician'),
    ('Building', 'maintenance technician', 'Facilities Maintenance Technician'),
    ('Furniture', 'carpenter', 'Facilities Maintenance Technician'),
    ('Plumbing', 'plumber', 'Facilities Maintenance Technician'),
    ('Security', 'security', 'Security Guard')
), updated_categories as (
  update maintenance_api.corrective_category c
  set worker_role = routing.workforce_role
  from routing
  where c.name = routing.category
    and lower(btrim(c.worker_role)) = routing.previous_role
    and exists (
      select 1 from public.worker_profile w
      where lower(btrim(w.job_role)) = lower(routing.workforce_role)
        and lower(btrim(w.employment_status)) = 'active'
    )
  returning c.name, c.worker_role
)
update public.corrective_incident i
set required_role = c.worker_role
from updated_categories c join routing r on r.category = c.name
where i.category = c.name
  and lower(btrim(i.required_role)) = r.previous_role
  and i.worker_id is null
  and i.status in ('reported', 'needs_info', 'inspection', 'approved', 'escalated', 'external');

