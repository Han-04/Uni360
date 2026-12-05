-- Run as database owner. All fixtures and published assignments roll back.
begin;
set local plpgsql.check_asserts = on;

do $$
declare
  manager uuid := gen_random_uuid();
  cleaner uuid := gen_random_uuid();
  building uuid := gen_random_uuid();
  floor_id uuid := gen_random_uuid();
  toilet uuid := gen_random_uuid();
  stairs uuid := gen_random_uuid();
  day date := (now() at time zone 'Asia/Kuala_Lumpur')::date+1;
  opens timestamptz := (day+time '08:00') at time zone 'Asia/Kuala_Lumpur';
  sweep uuid;
  mop uuid;
  clean uuid;
  input jsonb;
  draft jsonb;
  solved_starts jsonb := coalesce(nullif(current_setting('uni360.test_cleaning_draft',true),'')::jsonb,
    '{"Toilet Cleaning@540":540,"Toilet Cleaning@840":840,"Sweep floor@480":480,"Mop floor@495":495}'::jsonb);
begin
  insert into auth.users(id,aud,role,email)
  select id,'authenticated','authenticated',id || '@optimizer-test.invalid' from unnest(array[manager,cleaner]) a(id);
  insert into public.account(user_id,employee_id,full_name,role) values
    (manager,upper(manager::text),'Optimizer test admin','administrator'),
    (cleaner,upper(cleaner::text),'Optimizer test cleaner','worker');
  update public.worker_profile set job_role='Cleaner',employment_status='active' where worker_id=cleaner;
  insert into public.preventive_facility(id,name,facility_type) values (building,building::text,'building');
  insert into public.preventive_facility(id,parent_id,name,facility_type,metadata) values
    (floor_id,building,'Level 1','floor','{}'),
    (toilet,floor_id,'Toilet 1','room','{"room_type":"toilet"}'),
    (stairs,floor_id,'Stairs 1','room','{"facility_type_label":"Stairs"}');
  insert into maintenance_api.worker_availability(worker_id,availability,shift_start,shift_end,availability_status,leave_status)
  values (cleaner,'Scheduled',opens,opens+interval '9 hours','Available','None');
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',manager::text,true);
  select id into strict sweep from maintenance_api.preventive_task_definition where title='Sweep floor' and is_active;
  select id into strict mop from maintenance_api.preventive_task_definition where title='Mop floor' and is_active;
  select id into strict clean from maintenance_api.preventive_task_definition where title='Toilet Cleaning' and is_active;
  begin
    perform public.save_daily_cleaning_schedules(day,time '08:00',jsonb_build_array(
      jsonb_build_object('template_id',sweep,'facility_ids',array[stairs]),
      jsonb_build_object('template_id',clean,'facility_ids',array[stairs])));
    raise exception 'A toilet checklist could be assigned to stairs.';
  exception when check_violation then
    if sqlerrm not like 'Select only active spaces%' then raise; end if;
  end;
  assert not exists (select 1 from public.preventive_task_plan where facility_id in (toilet,stairs));
  begin
    perform public.save_daily_cleaning_schedules(day,jsonb_build_array(
      jsonb_build_object('template_id',clean,'facility_ids',array[toilet],'start_times',array['09:00','09:00'])));
    raise exception 'Duplicate earliest start times were accepted.';
  exception when check_violation then
    if sqlerrm not like 'Choose at least one distinct earliest start time%' then raise; end if;
  end;
  assert public.save_daily_cleaning_schedules(day,jsonb_build_array(
    jsonb_build_object('template_id',mop,'facility_ids',array[stairs],'start_times',array['08:15']),
    jsonb_build_object('template_id',sweep,'facility_ids',array[stairs],'start_times',array['08:00']),
    jsonb_build_object('template_id',clean,'facility_ids',array[toilet],'start_times',array['09:00','14:00'])))=4;
  input := public.cleaning_optimizer_input(day,array[building]);
  assert jsonb_array_length(input->'tasks')=4;
  assert input->'tasks' @> jsonb_build_array(
    jsonb_build_object('template_id',mop,'duration',10,'earliest',495),
    jsonb_build_object('template_id',sweep,'duration',10,'earliest',480),
    jsonb_build_object('template_id',clean,'duration',45,'earliest',540,'cutoff',840),
    jsonb_build_object('template_id',clean,'duration',45,'earliest',840));
  assert not exists(select 1 from public.preventive_work_order where plan_id in (
    select id from public.preventive_task_plan where facility_id in (toilet,stairs)));
  select jsonb_agg(jsonb_build_object(
    'task_id',j->>'id','worker_id',cleaner,'starts',(solved_starts->>((j->>'title') || '@' || (j->>'earliest')))::int
  )) into draft from jsonb_array_elements(input->'tasks') j;
  begin
    perform public.publish_cleaning_optimizer(day,array[building],input->>'revision',
      (select jsonb_agg(jsonb_set(j,'{starts}','480')) from jsonb_array_elements(draft) j));
    raise exception 'Overlapping assignments were published.';
  exception when check_violation then
    if sqlerrm not like 'An assignment is no longer valid%' then raise; end if;
  end;
  assert public.publish_cleaning_optimizer(day,array[building],input->>'revision',draft)=4;
  assert (select count(*) from public.preventive_work_order where worker_id=cleaner)=4;
  assert (select count(*) from public.preventive_work_order where worker_id=cleaner and title='Toilet Cleaning')=2;
  assert not exists (
    select 1 from public.preventive_work_order o
    where o.worker_id=cleaner and cardinality(o.checklist)=0
  );
  perform set_config('request.jwt.claim.sub',cleaner::text,true);
  begin
    perform public.cleaning_optimizer_input(day,array[building]);
    raise exception 'A worker could read the admin optimization snapshot.';
  exception when insufficient_privilege then null;
  end;
end;
$$;

rollback;
