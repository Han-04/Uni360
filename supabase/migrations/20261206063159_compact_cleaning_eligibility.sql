begin;

-- The worker pool is shared by every occurrence of a template. Store it once
-- in the snapshot so the draft RPC and revision do not duplicate that pool.
do $migration$
declare
  input_definition text := pg_get_functiondef('uni360_private.cleaning_optimizer_input(date,uuid[])'::regprocedure);
  publish_definition text := pg_get_functiondef('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb)'::regprocedure);
  original_input text := input_definition;
  original_publish text := publish_definition;
begin
  input_definition := replace(input_definition,
    'select w.*,existing.id as existing_id,e.eligible',
    'select w.*,existing.id as existing_id');
  input_definition := replace(input_definition,
    'from windows w join template_eligibility e on e.template_id=w.template_id',
    'from windows w');
  input_definition := replace(input_definition,
    '''date'',work_date,''origin'',origin,',
    '''date'',work_date,''origin'',origin,
    ''template_eligibility'', (select coalesce(jsonb_object_agg(e.template_id::text,e.eligible),''{}''::jsonb)
      from template_eligibility e),');
  input_definition := replace(input_definition, ',''eligible'',t.eligible', '');
  publish_definition := replace(publish_definition,
    'earliest integer,cutoff integer,equipment text) on t.id=a.task_id and a.worker_id=any(t.eligible)',
    'earliest integer,cutoff integer,equipment text,template_id uuid) on t.id=a.task_id
      and (snapshot->''template_eligibility''->t.template_id::text) ? a.worker_id::text');
  if original_input=input_definition
    or position('''eligible'',t.eligible' in input_definition)>0
    or position('template_eligibility'', (select' in input_definition)=0
    or original_publish=publish_definition then
    raise exception 'Unexpected cleaning draft function definitions.';
  end if;
  execute input_definition;
  execute publish_definition;
end;
$migration$;

-- Keep the existing two-argument contract for callers expecting per-task
-- eligibility. Both payloads use the same canonical revision for publishing.
create or replace function public.cleaning_optimizer_input(work_date date,building_ids uuid[])
returns jsonb language sql stable security invoker set search_path = ''
as $$
  with source as materialized (
    select uni360_private.cleaning_optimizer_input(work_date,building_ids) as draft
  )
  select (draft-'template_eligibility') || jsonb_build_object('tasks', (
    select coalesce(jsonb_agg(task || jsonb_build_object('eligible',
      draft->'template_eligibility'->(task->>'template_id'))
      order by position),'[]'::jsonb)
    from jsonb_array_elements(draft->'tasks') with ordinality rows(task,position)
  ))
  from source;
$$;

create function public.cleaning_optimizer_input(work_date date,building_ids uuid[],compact boolean)
returns jsonb language sql stable security invoker set search_path = ''
as $$
  select case when compact then uni360_private.cleaning_optimizer_input(work_date,building_ids)
    else public.cleaning_optimizer_input(work_date,building_ids) end;
$$;

revoke all on function public.cleaning_optimizer_input(date,uuid[],boolean) from public, anon;
grant execute on function public.cleaning_optimizer_input(date,uuid[],boolean) to authenticated;

notify pgrst, 'reload schema';

commit;
