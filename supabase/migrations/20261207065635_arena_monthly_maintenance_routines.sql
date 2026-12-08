create table uni360_private.monthly_maintenance_rule (
  schedule_id uuid primary key references public.preventive_schedule(id) on delete cascade
);
alter table uni360_private.monthly_maintenance_rule enable row level security;
revoke all on uni360_private.monthly_maintenance_rule from public,anon,authenticated;
grant select on uni360_private.monthly_maintenance_rule to authenticated;
create policy monthly_maintenance_rule_admin_read
  on uni360_private.monthly_maintenance_rule for select to authenticated
  using ((select public.can_manage_workforce()));

do $seed$
declare
  arena uuid;
  ground_floor uuid;
  vertical_template uuid;
  air_template uuid;
begin
  select id into strict arena from public.preventive_facility
  where name='TARUMT Arena' and facility_type='building' and parent_id is null and is_active;
  select id into strict ground_floor from public.preventive_facility
  where parent_id=arena and lower(name)='ground floor' and facility_type='floor' and is_active;

  if exists (select from public.preventive_facility f
    where f.parent_id=ground_floor and f.name ~* '^TAL00[5-9]([^0-9]|$)') then
    raise exception 'The planned TAL005–TAL009 codes are already in use.';
  end if;
  insert into public.preventive_facility(parent_id,name,facility_type,metadata)
  select ground_floor,'TAL00'||n||' - '||kind,'asset',jsonb_build_object('facility_type_label',kind)
  from (values (5,'Lift'),(6,'Lift'),(7,'Lift'),(8,'Escalator'),(9,'Escalator')) units(n,kind);

  insert into maintenance_api.preventive_task_definition
    (id,title,category,instructions,checklist,required_job_role,duration_minutes,is_active,record_kind)
  values (gen_random_uuid(),'Lift and Escalator Service','Lift and Escalator Maintenance',
    'Coordinate the service with the appointed competent person and follow the manufacturer’s service procedure. The assigned technician records the service findings and follow-up.',
    array[
      'Confirm the equipment code, location and previous service record.',
      'Confirm the appointed competent person and the service window.',
      'Record the inspections and service completed under the manufacturer’s procedure.',
      'Document defects, follow-up work and the competent person’s return-to-service decision.',
      'Attach the signed service report or its reference.'
    ],'Facilities Maintenance Technician',240,true,'preventive_task_definition')
  returning id into vertical_template;

  insert into maintenance_api.preventive_task_definition
    (id,title,category,instructions,checklist,required_job_role,duration_minutes,is_active,record_kind)
  select gen_random_uuid(),'Air-conditioner Service',category,instructions,checklist,
    'Facilities Maintenance Technician',60,true,'preventive_task_definition'
  from maintenance_api.preventive_task_definition where title='Air-conditioner Maintenance' and is_active
  returning id into strict air_template;

  with recursive locations as (
    select id,name,facility_type,metadata,name as path from public.preventive_facility where id=arena
    union all
    select f.id,f.name,f.facility_type,f.metadata,l.path||' / '||f.name
    from public.preventive_facility f join locations l on l.id=f.parent_id where f.is_active
  ), targets as (
    select f.id,vertical_template as template_id,
      date '2026-12-08'+(row_number() over(order by f.name)-1)::int as first_service,
      240 as minutes
    from public.preventive_facility f
    where f.parent_id=ground_floor and f.facility_type='asset' and f.name ~ '^TAL00[5-9] - (Lift|Escalator)$'
    union all
    select id,air_template,date '2026-12-08'+((row_number() over(order by path,id)-1)/5)::int,60
    from locations where facility_type='asset' and
      (name ~* 'air.?conditioner' or (metadata->>'facility_type_label') ~* 'air.?conditioner')
  ), plans as (
    insert into public.preventive_task_plan(facility_id,task_definition_id)
    select id,template_id from targets
    returning id,facility_id,task_definition_id
  ), rules as (
    insert into public.preventive_schedule(plan_id,frequency,starts_on,local_time,duration_minutes)
    select p.id,'monthly',t.first_service,time '08:00',t.minutes
    from plans p join targets t on t.id=p.facility_id and t.template_id=p.task_definition_id
    returning id
  )
  insert into uni360_private.monthly_maintenance_rule(schedule_id)
  select id from rules;
end;
$seed$;

create function public.monthly_maintenance_routines()
returns table(id uuid,name text,asset_count bigint,duration_minutes integer,required_job_role text)
language sql stable security invoker set search_path='' as $$
  select d.id,d.title,count(*),d.duration_minutes,d.required_job_role
  from uni360_private.monthly_maintenance_rule link
  join public.preventive_schedule s on s.id=link.schedule_id and s.is_active
  join public.preventive_task_plan p on p.id=s.plan_id and p.is_active
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id and d.is_active
  where uni360_private.preventive_facility_active(p.facility_id)
  group by d.id,d.title,d.duration_minutes,d.required_job_role
  order by d.title,d.id;
$$;

create function public.monthly_maintenance_rules(target_template uuid,page_number integer)
returns table(path text,starts_on date,local_time time,duration_minutes integer)
language sql stable security invoker set search_path='' as $$
  select uni360_private.preventive_facility_path(p.facility_id),s.starts_on,s.local_time,
    coalesce(s.duration_minutes,d.duration_minutes)
  from uni360_private.monthly_maintenance_rule link
  join public.preventive_schedule s on s.id=link.schedule_id and s.is_active
  join public.preventive_task_plan p on p.id=s.plan_id and p.is_active
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id and d.is_active
  where d.id=target_template and uni360_private.preventive_facility_active(p.facility_id)
  order by s.starts_on,s.local_time,p.facility_id,s.id
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

revoke all on function public.monthly_maintenance_routines(),public.monthly_maintenance_rules(uuid,integer)
  from public,anon,authenticated;
grant execute on function public.monthly_maintenance_routines(),public.monthly_maintenance_rules(uuid,integer)
  to authenticated;

-- Allow the existing administrator-only assignment planner to process the
-- explicitly supplied monthly routine slots when called by the database job.
do $migration$
declare
  source text := pg_get_functiondef('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)'::regprocedure);
  guard constant text := 'if not public.can_manage_workforce() then';
begin
  if strpos(source,guard)=0 then raise exception 'Unexpected preventive planner guard'; end if;
  execute replace(source,guard,
    'if not public.can_manage_workforce() and not (requested is not null and uni360_private.is_campus_cleaning_runner()) then');
end;
$migration$;

create function uni360_private.generate_monthly_maintenance(work_date date)
returns integer language plpgsql security invoker set search_path='' as $$
declare
  slots jsonb;
  affected integer;
begin
  if not uni360_private.is_campus_cleaning_runner() then
    raise exception 'This operation is reserved for the database scheduler.' using errcode='42501';
  end if;
  if work_date is null or work_date<=(now() at time zone 'Asia/Kuala_Lumpur')::date then
    return 0;
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select jsonb_agg(jsonb_build_object('plan_id',p.id,'schedule_id',s.id,'title',d.title,
    'required_job_role',d.required_job_role,'required_skill_id',d.required_skill_id,
    'duration_minutes',coalesce(s.duration_minutes,d.duration_minutes),'template_id',d.id,
    'facility',f.name,'facility_id',f.id,'occurrence',(work_date+s.local_time) at time zone 'Asia/Kuala_Lumpur'))
  into slots
  from uni360_private.monthly_maintenance_rule link
  join public.preventive_schedule s on s.id=link.schedule_id and s.is_active and s.frequency='monthly'
  join public.preventive_task_plan p on p.id=s.plan_id and p.is_active
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id and d.is_active
  join public.preventive_facility f on f.id=p.facility_id
  where uni360_private.preventive_facility_active(f.id) and work_date>=s.starts_on
    and (s.ends_on is null or work_date<=s.ends_on)
    and extract(day from work_date)=extract(day from s.starts_on);
  if slots is null then return 0; end if;

  insert into public.preventive_work_order(schedule_id,worker_id,occurrence_at,scheduled_for,due_at)
  select a.schedule_id,a.worker_id,a.occurrence,coalesce(a.starts,a.occurrence),
    coalesce(a.ends,a.occurrence+make_interval(mins=>a.duration_minutes))
  from jsonb_to_recordset(uni360_private.assign_preventive_day(work_date,null,slots,'[]','{}'))
    a(schedule_id uuid,worker_id uuid,occurrence timestamptz,starts timestamptz,ends timestamptz,duration_minutes int)
  on conflict (plan_id,occurrence_at) do update
    set worker_id=excluded.worker_id,scheduled_for=excluded.scheduled_for,due_at=excluded.due_at
    where preventive_work_order.worker_id is null and preventive_work_order.cancelled_at is null
      and preventive_work_order.status='assigned' and excluded.worker_id is not null;
  get diagnostics affected=row_count;
  return affected;
end;
$$;
revoke all on function uni360_private.generate_monthly_maintenance(date) from public,anon,authenticated;

select uni360_private.generate_monthly_maintenance(day::date)
from generate_series(date '2026-12-08',date '2026-12-26',interval '1 day') day;

select cron.schedule('uni360-monthly-arena-maintenance','0 12 * * *',
  $job$select uni360_private.generate_monthly_maintenance((now() at time zone 'Asia/Kuala_Lumpur')::date+n)
       from generate_series(1,7) n;$job$);
