begin;

-- Keep the schedule relationship and its grants while exposing the repeat
-- interval to the Facilities schedule editor.
create or replace view maintenance_api.preventive_schedule
with (security_invoker = true) as
select id, plan_id, frequency, starts_on, ends_on, local_time, is_active,
       duration_minutes, fixed_monthly_interval
from public.preventive_schedule;

notify pgrst, 'reload schema';

commit;
