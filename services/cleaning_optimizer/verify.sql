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
  other_stairs uuid := gen_random_uuid();
  day date := (now() at time zone 'Asia/Kuala_Lumpur')::date+1;
  sweep uuid;
  mop uuid;
  clean uuid;
  input jsonb;
  compact_input jsonb;
  draft jsonb;
  alternate_day jsonb;
  floor_settings jsonb;
  daily_settings jsonb;
  solved_starts jsonb := coalesce(nullif(current_setting('uni360.test_cleaning_draft',true),'')::jsonb,
    '{"Toilet Cleaning@540":540,"Toilet Cleaning@840":840,"Sweep floor@480":480,"Mop floor@495":495}'::jsonb);
begin
  insert into auth.users(id,aud,role,email)
  select id,'authenticated','authenticated',id || '@optimizer-test.invalid' from unnest(array[manager,cleaner]) a(id);
  insert into public.account(user_id,employee_id,full_name,role) values
    (manager,upper(manager::text),'Optimizer test admin','administrator'),
    (cleaner,upper(cleaner::text),'Optimizer test cleaner','worker');
  update public.worker_profile set job_role='Cleaner',employment_status='active',fixed_shift='morning'
    where worker_id=cleaner;
  insert into public.preventive_facility(id,name,facility_type) values (building,building::text,'building');
  insert into public.preventive_facility(id,parent_id,name,facility_type,metadata) values
    (floor_id,building,'Level 1','floor','{}'),
    (toilet,floor_id,'Toilet 1','room','{"room_type":"toilet"}'),
    (stairs,floor_id,'Stairs 1','room','{"facility_type_label":"Stairs"}'),
    (other_stairs,floor_id,'Stairs 2','room','{"facility_type_label":"Stairs"}');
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
  compact_input := public.cleaning_optimizer_input(day,array[building],true);
  assert input->>'revision'=compact_input->>'revision';
  assert compact_input->'template_eligibility'->(sweep::text) ? cleaner::text;
  assert compact_input->'workers' @> jsonb_build_array(
    jsonb_build_object('id',cleaner,'availability','[[480,720],[780,960]]'::jsonb));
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
  floor_settings := jsonb_build_object('facility_ids',array[other_stairs,stairs],
    'sweep_template',sweep,'mop_template',mop,'earliest_start','08:00');
  daily_settings := jsonb_build_array(jsonb_build_object(
    'template_id',clean,'facility_ids',array[toilet],'start_times',array['09:00','14:00']));
  begin
    perform public.save_daily_cleaning_schedules(day+1,
      jsonb_build_array(jsonb_build_object(
        'template_id',clean,'facility_ids',array[stairs],'start_times',array['09:00'])),
      floor_settings);
    raise exception 'Saved a mixed schedule with an invalid daily location.';
  exception when check_violation then
    assert not exists (
      select 1 from public.preventive_schedule s join public.preventive_task_plan p on p.id=s.plan_id
      where p.facility_id in (stairs,other_stairs) and s.frequency='every_two_days'
    );
  end;
  assert public.save_daily_cleaning_schedules(day+1,daily_settings,floor_settings)=6;
  assert (select count(*) from public.preventive_schedule s
    join public.preventive_task_plan p on p.id=s.plan_id
    where p.facility_id=toilet and p.task_definition_id=clean
      and s.frequency='daily' and s.starts_on=day+1 and s.local_time in (time '09:00',time '14:00'))=2;
  input := public.cleaning_optimizer_input(day+1,array[building],true);
  alternate_day := public.cleaning_optimizer_input(day+2,array[building],true);
  assert jsonb_array_length(input->'tasks')=4 and jsonb_array_length(alternate_day->'tasks')=4;
  assert (select count(*) from jsonb_array_elements(input->'tasks') t where t->>'facility_id'=stairs::text)=2;
  assert (select count(*) from jsonb_array_elements(alternate_day->'tasks') t where t->>'facility_id'=other_stairs::text)=2;
  assert (select count(*) from jsonb_array_elements(alternate_day->'tasks') t where t->>'facility_id'=toilet::text)=2;
  assert public.save_alternating_floor_cleaning(
    day+1,array[stairs,other_stairs],sweep,mop,time '08:00')=4;
  assert public.cleaning_optimizer_input(day+1,array[building],true)->>'revision'=input->>'revision';

  perform set_config('request.jwt.claim.sub',cleaner::text,true);
  begin
    perform public.cleaning_optimizer_input(day,array[building]);
    raise exception 'A worker could read the admin optimization snapshot.';
  exception when insufficient_privilege then null;
  end;
end;
$$;

rollback;
