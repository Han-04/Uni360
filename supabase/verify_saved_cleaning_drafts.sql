-- Run as database owner. Test records and publication roll back.
begin;
set local plpgsql.check_asserts = on;

do $test$
declare
  manager uuid := gen_random_uuid();
  worker uuid := gen_random_uuid();
  other_worker uuid := gen_random_uuid();
  building uuid := gen_random_uuid();
  level_id uuid := gen_random_uuid();
  corridor_one uuid := gen_random_uuid();
  corridor_two uuid := gen_random_uuid();
  template uuid;
  day date := (now() at time zone 'Asia/Kuala_Lumpur')::date+1;
  first_schedule uuid;
  second_schedule uuid;
  legacy uuid;
  input jsonb;
  task jsonb;
  saved_first jsonb;
  saved_second jsonb;
  new_first jsonb;
  result jsonb;
begin
  insert into auth.users(id,aud,role,email)
  select id,'authenticated','authenticated',id || '@saved-draft-test.invalid'
  from unnest(array[manager,worker,other_worker]) fixture(id);
  insert into public.account(user_id,employee_id,full_name,role) values
    (manager,upper(manager::text),'Saved draft test admin','administrator'),
    (worker,upper(worker::text),'Same name','worker'),
    (other_worker,upper(other_worker::text),'Same name','worker');
  update public.worker_profile set job_role='Cleaner',employment_status='active',fixed_shift='morning'
  where worker_id in (worker,other_worker);
  insert into public.preventive_facility(id,name,facility_type) values (building,building::text,'building');
  insert into public.preventive_facility(id,parent_id,name,facility_type,metadata) values
    (level_id,building,'Level 1','floor','{}'),
    (corridor_one,level_id,'Corridor 1','room','{"facility_type_label":"Corridor"}'),
    (corridor_two,level_id,'Corridor 2','room','{"facility_type_label":"Corridor"}');

  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',manager::text,true);
  select id into strict template from maintenance_api.preventive_task_definition
    where is_active and title='Sweep floor';

  first_schedule := (public.create_saved_cleaning_schedule(day,jsonb_build_array(
    jsonb_build_object('template_id',template,'facility_ids',array[corridor_one],'start_times',array['08:00'])
  ))->>'id')::uuid;
  second_schedule := (public.create_saved_cleaning_schedule(day,jsonb_build_array(
    jsonb_build_object('template_id',template,'facility_ids',array[corridor_two],'start_times',array['08:00'])
  ))->>'id')::uuid;
  select id into strict legacy from public.saved_cleaning_schedules(0) where name='Existing cleaning schedules';
  assert (select count(*) from public.saved_cleaning_schedule_rules(first_schedule,0))=1;
  assert not exists (
    select 1 from jsonb_array_elements(public.saved_cleaning_optimizer_input(legacy,day)->'tasks') j
    where j->>'facility_id' in (corridor_one::text,corridor_two::text)
  );

  input := public.saved_cleaning_optimizer_input(first_schedule,day);
  assert jsonb_array_length(input->'tasks')=1;
  task := input->'tasks'->0;
  assert task->>'facility_id'=corridor_one::text;
  assert public.saved_cleaning_optimizer_input(second_schedule,day)->'tasks'->0->>'facility_id'=corridor_two::text;

  result := jsonb_build_object('revision',input->>'revision','unassigned','[]'::jsonb,
    'assignments',jsonb_build_array(jsonb_build_object('task_id',task->>'id','worker_id',worker,
      'worker_name','Same name','starts',480,'ends',490,'travel',0,'title','Sweep floor','path','Corridor 1')));
  saved_first := public.store_saved_cleaning_draft(first_schedule,day,result);
  saved_second := public.store_saved_cleaning_draft(first_schedule,day+1,
    jsonb_set(result,'{assignments,0,worker_id}',to_jsonb(other_worker)));
  assert public.saved_cleaning_draft(first_schedule,day)=saved_first;
  assert public.saved_cleaning_draft(first_schedule,day+1)=saved_second;
  assert jsonb_typeof(saved_first->'assignments')='number';
  assert (select count(*) from public.saved_cleaning_draft_rows((saved_first->>'id')::uuid,worker,0))=1;
  assert (select count(*) from public.saved_cleaning_draft_rows((saved_first->>'id')::uuid,other_worker,0))=0;
  new_first := public.store_saved_cleaning_draft(first_schedule,day,result);
  assert new_first->>'id'<>saved_first->>'id';
  assert public.saved_cleaning_draft(first_schedule,day)=new_first;
  assert public.saved_cleaning_draft(first_schedule,day+1)=saved_second;
  assert public.publish_saved_cleaning_draft((new_first->>'id')::uuid)=1;
  assert public.saved_cleaning_draft(first_schedule,day)->>'published_at' is not null;

  perform set_config('request.jwt.claim.sub',worker::text,true);
  assert public.saved_cleaning_draft(first_schedule,day) is null;
  assert (select count(*) from public.saved_cleaning_draft_rows((new_first->>'id')::uuid,worker,0))=0;
end;
$test$;

rollback;
