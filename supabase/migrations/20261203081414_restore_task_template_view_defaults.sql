begin;

-- Preserve inserts through the template view after recreating it without zones.
alter view maintenance_api.preventive_task_definition
  alter column record_kind set default 'preventive_task_definition';
alter view maintenance_api.preventive_task_definition
  alter column id set default gen_random_uuid();
alter view maintenance_api.preventive_task_definition
  alter column checklist set default '{}'::text[];
alter view maintenance_api.preventive_task_definition
  alter column is_active set default true;
alter view maintenance_api.preventive_task_definition
  alter column duration_minutes set default 30;

notify pgrst, 'reload schema';

commit;
