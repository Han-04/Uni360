-- Allow active administrators (via existing RLS policies) to delete worker skills and certifications.
begin;

grant delete on maintenance_api.worker_certification to authenticated;
grant delete on maintenance_api.worker_skill to authenticated;

notify pgrst, 'reload schema';
commit;
