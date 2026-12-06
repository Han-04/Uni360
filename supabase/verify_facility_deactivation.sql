-- Run as database owner. Fixtures and deactivation roll back.
begin;
set local plpgsql.check_asserts = on;

do $test$
declare
  admin_id uuid := gen_random_uuid();
  worker uuid := gen_random_uuid();
  building uuid := gen_random_uuid();
  level_id uuid := gen_random_uuid();
  room uuid := gen_random_uuid();
  other_building uuid := gen_random_uuid();
  template uuid;
  root_plan uuid;
  room_plan uuid;
  other_plan uuid;
  orders uuid[];
  tomorrow date := (now() at time zone 'Asia/Kuala_Lumpur')::date + 1;
  start_time timestamptz := (tomorrow + time '08:00') at time zone 'Asia/Kuala_Lumpur';
begin
  insert into auth.users(id,aud,role,email)
  select id,'authenticated','authenticated',id || '@deactivation-test.invalid'
  from unnest(array[admin_id,worker]) users(id);
  insert into public.account(user_id,employee_id,full_name,role) values
    (admin_id,upper(admin_id::text),'Deactivation test admin','administrator'),
    (worker,upper(worker::text),'Deactivation test worker','worker');
  update public.worker_profile set employment_status='active',job_role='Cleaner'
  where worker_id=worker;

  insert into public.preventive_facility(id,parent_id,name,facility_type) values
    (building,null,'Deactivation test ' || building,'building'),
    (level_id,building,'Level 1','floor'),
    (room,level_id,'Room 1','room'),
    (other_building,null,'Unrelated test ' || other_building,'building');
  select id into strict template from maintenance_api.preventive_task_definition
  where title='Sweep floor' and is_active;
  insert into public.preventive_task_plan(task_definition_id,facility_id)
  values (template,building) returning id into root_plan;
  insert into public.preventive_task_plan(task_definition_id,facility_id)
  values (template,room) returning id into room_plan;
  insert into public.preventive_task_plan(task_definition_id,facility_id)
  values (template,other_building) returning id into other_plan;

  insert into public.preventive_schedule(plan_id,frequency,starts_on,local_time,duration_minutes)
  select plan_id,'daily',tomorrow,time '08:00',10
  from unnest(array[root_plan,room_plan,other_plan]) plans(plan_id);
  with inserted as (
    insert into public.preventive_work_order(schedule_id,worker_id,scheduled_for,due_at,status)
    select s.id,worker,start_time + 20*task.position*interval '1 minute',
      start_time + (20*task.position+10)*interval '1 minute',task.status
    from public.preventive_schedule s join (values
      (root_plan,1,'assigned'),(room_plan,2,'in_progress'),
      (room_plan,3,'submitted'),(room_plan,4,'completed'),
      (other_plan,5,'assigned'),(other_plan,6,'assigned')
    ) task(plan_id,position,status) on task.plan_id=s.plan_id
    returning id,scheduled_for
  )
  select array_agg(id order by scheduled_for) into orders from inserted;

  -- The last order also visits the deactivated branch.
  insert into maintenance_api.preventive_work_order_target(work_order_id,facility_id,facility_name,facility_path)
  values (orders[6],room,'Room 1','Level 1 / Room 1');

  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',admin_id::text,true);
  update maintenance_api.preventive_facility set is_active=false where id=building;

  assert (select count(*) from public.preventive_work_order
    where id=any(array[orders[1],orders[2],orders[6]]) and cancelled_at is not null)=3;
  assert (select count(*) from public.preventive_work_order
    where id=any(array[orders[3],orders[4],orders[5]]) and cancelled_at is null)=3;

  perform set_config('request.jwt.claim.sub',worker::text,true);
  assert (select array_agg(id order by scheduled_for) from maintenance_api.preventive_work_order
    where worker_id=worker and cancelled_at is null and id=any(orders))
    = array[orders[3],orders[4],orders[5]];
end;
$test$;

rollback;
