create or replace function public.monthly_maintenance_rules(target_template uuid,page_number integer)
returns table(path text,starts_on date,local_time time,duration_minutes integer)
language sql stable security invoker set search_path='' as $$
  with locations as materialized (
    select * from uni360_private.active_preventive_locations(false,false)
    where (select public.can_manage_workforce())
  )
  select f.path,s.starts_on,s.local_time,coalesce(s.duration_minutes,d.duration_minutes)
  from uni360_private.monthly_maintenance_rule link
  join public.preventive_schedule s on s.id=link.schedule_id and s.is_active
  join public.preventive_task_plan p on p.id=s.plan_id and p.is_active
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id and d.is_active
  join locations f on f.id=p.facility_id
  where d.id=target_template
  order by s.starts_on,s.local_time,f.path,s.id
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

insert into maintenance_api.preventive_task_category(name,default_checklist)
select category,checklist from maintenance_api.preventive_task_definition
where title='Lift and Escalator Service'
on conflict do nothing;
