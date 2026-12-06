begin;

create or replace function uni360_private.preventive_snapshot_targets() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into maintenance_api.preventive_work_order_target (work_order_id,facility_id,facility_name,facility_path)
  with plan as materialized (
    select p.id,p.facility_id from public.preventive_schedule s
    join public.preventive_task_plan p on p.id=s.plan_id where s.id=new.schedule_id
  ), targets as materialized (
    select plan.facility_id from plan where plan.facility_id is not null
    union
    select t.facility_id from plan
    join maintenance_api.preventive_campaign_target t on t.plan_id=plan.id
  )
  select new.id,f.id,f.name,uni360_private.preventive_facility_path(f.id)
  from targets join public.preventive_facility f on f.id=targets.facility_id;
  if not found then
    raise exception 'A work order requires at least one target facility.' using errcode='23514';
  end if;
  return new;
end;
$$;

commit;
