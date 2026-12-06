-- Run as the database owner. This isolated fixture rolls back all records and alerts.
begin;
set local plpgsql.check_asserts = on;
do $test$
declare
  target_monday date := date_trunc('week',(now() at time zone 'Asia/Kuala_Lumpur'))::date+7;
  route_plan uuid;
  checkpoint_a uuid := gen_random_uuid();
  checkpoint_b uuid := gen_random_uuid();
  guard uuid;
  guard_ids uuid[] := array[]::uuid[];
  shift_start integer;
  guard_number integer;
  covered integer;
  next_covered integer;
  cron_ok boolean;
  limit_rejected boolean := false;
begin
  if exists (select from uni360_private.fixed_patrol_config)
    or exists (select from uni360_private.fixed_patrol_roster)
    or exists (select from uni360_private.fixed_patrol_week) then
    raise exception 'Run the fixed-patrol fixture before configuring the route, or use a disposable database.';
  end if;
  assert uni360_private.is_campus_cleaning_runner(), 'fixture must use scheduler owner';
  insert into public.preventive_facility(id,name,facility_type) values
    (checkpoint_a,'Synthetic patrol checkpoint A','building'),
    (checkpoint_b,'Synthetic patrol checkpoint B','building');
  insert into public.preventive_task_plan(task_definition_id,campaign_name)
    values (uni360_private.fixed_patrol_template(),'Fixed Security Patrol') returning id into route_plan;
  insert into maintenance_api.preventive_campaign_target(plan_id,facility_id)
    values (route_plan,checkpoint_a),(route_plan,checkpoint_b);
  insert into uni360_private.fixed_patrol_config(plan_id,checkpoints,enabled)
    values (route_plan,array[checkpoint_b,checkpoint_a],true);

  for shift_start in 0..2 loop
    for guard_number in 1..3 loop
      guard := gen_random_uuid();
      guard_ids := array_append(guard_ids,guard);
      insert into auth.users(id,aud,role,email)
        values (guard,'authenticated','authenticated',guard||'@patrol-test.invalid');
      insert into public.account(user_id,employee_id,full_name,role)
        values (guard,upper(guard::text),'Synthetic patrol guard','worker');
      update public.worker_profile set job_role='Security Guard',employment_status='active'
        where worker_id=guard;
      insert into uni360_private.fixed_patrol_roster(worker_id,shift_hour,weekdays)
        values (guard,shift_start*8,(array[124,115,79])[guard_number]);
    end loop;
  end loop;

  begin
    update uni360_private.fixed_patrol_roster set weekdays=63 where worker_id=guard_ids[1];
  exception when check_violation then
    limit_rejected := true;
  end;
  assert limit_rejected,'six shifts must be rejected';

  covered := uni360_private.run_fixed_patrol_week(target_monday);
  assert covered=168,format('expected 168 covered rounds, got %s',covered);
  assert (select count(*) from uni360_private.fixed_patrol_round
    where fixed_patrol_round.monday=target_monday) = 168;
  assert (select count(*) from uni360_private.fixed_patrol_round r join public.preventive_work_order o
    on o.id=r.work_order_id where r.monday=target_monday and o.worker_id is not null
    and o.due_at=o.scheduled_for+interval '1 hour')=168;
  assert (select count(*) from uni360_private.fixed_patrol_round r join uni360_private.work_order_checkpoint_order q
    on q.work_order_id=r.work_order_id where r.monday=target_monday and q.facilities=array[checkpoint_b,checkpoint_a])=168;
  assert not exists (
    select from uni360_private.fixed_patrol_duty d where d.monday=target_monday
    group by d.worker_id having sum(extract(epoch from (d.ends-d.starts-interval '1 hour')))/3600>35
  );
  assert not exists (
    select from uni360_private.fixed_patrol_round r join public.preventive_work_order o on o.id=r.work_order_id
    join uni360_private.fixed_patrol_duty d on d.monday=r.monday and d.worker_id=o.worker_id
      and d.starts<=r.starts and r.starts<d.ends
    where r.monday=target_monday and (d.break_start is null or d.break_start=r.starts)
  );
  assert uni360_private.run_fixed_patrol_week(target_monday)=0,'rerun must not duplicate rounds';
  if extract(isodow from (now() at time zone 'Asia/Kuala_Lumpur')::date)=7 then
    perform set_config('request.jwt.claim.sub',guard_ids[1]::text,true);
    assert jsonb_array_length(public.my_fixed_patrol_week()->'days')=7;
    assert (public.my_fixed_patrol_week()->'days'->0->>'status')='Day off';
    assert (public.my_fixed_patrol_week()->'days'->2->>'status')='On duty';
    perform set_config('request.jwt.claim.sub','',true);
  end if;

  update uni360_private.fixed_patrol_roster set weekdays=weekdays & ~1 where shift_hour=0;
  next_covered := uni360_private.run_fixed_patrol_week(target_monday+7);
  assert next_covered=160,format('expected 160 covered rounds after removing Monday overnight, got %s',next_covered);
  assert (select count(*) from uni360_private.fixed_patrol_round r where r.monday=target_monday+7 and r.reason is not null)=8;
  assert exists (
    select from maintenance_api.preventive_notification n where n.title='Security patrol coverage gaps'
      and n.message like '8 rounds need attention%'
  );
  select j.active and j.schedule='0 0 * * 0' and j.username='postgres'
    and current_setting('cron.timezone',true) in ('GMT','UTC')
    and j.command like '%run_fixed_patrol_week%' into cron_ok
  from cron.job j where j.jobname='uni360-fixed-security-patrol';
  assert coalesce(cron_ok,false),'expect Sunday at 8:00 AM Malaysia time';
end;
$test$;
select '168 hourly rounds, staggered breaks, 35-hour cap, idempotence, roster, uncovered alerts and Sunday cron verified' as result;
rollback;
