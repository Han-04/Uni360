begin;

create function uni360_private.fixed_cleaning_rules(
  target_template uuid,
  search_query text
)
returns table(
  rule_id uuid, template_id uuid, title text, facility_path text,
  frequency text, starts_on date, ends_on date, local_time time, is_active boolean
)
language sql stable security invoker set search_path = '' as $$
  with locations as materialized (
    select * from uni360_private.active_preventive_locations(false,false)
  )
  select r.id,d.id,d.title,coalesce(l.path,f.name),r.frequency,r.starts_on,r.ends_on,r.local_time,
    r.is_active and p.is_active and d.is_active and l.id is not null
  from uni360_private.saved_cleaning_schedule s
  join uni360_private.saved_cleaning_rule linked on linked.saved_schedule_id=s.id
  join public.preventive_schedule r on r.id=linked.rule_id
  join public.preventive_task_plan p on p.id=r.plan_id
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
  join public.preventive_facility f on f.id=p.facility_id
  left join locations l on l.id=f.id
  where s.is_fixed and (select public.can_manage_workforce())
    and (target_template is null or d.id=target_template)
    and (
      coalesce(btrim(search_query),'')=''
      or strpos(lower(d.title),lower(btrim(search_query)))>0
      or strpos(lower(coalesce(l.path,f.name)),lower(btrim(search_query)))>0
    );
$$;

create function public.fixed_cleaning_templates(search_query text)
returns table(template_id uuid,title text,rule_count bigint)
language sql stable security invoker set search_path = '' as $$
  select r.template_id,r.title,count(*)
  from uni360_private.fixed_cleaning_rules(null,search_query) r
  group by r.template_id,r.title
  order by r.title,r.template_id;
$$;

create function public.fixed_cleaning_template_rules(
  target_template uuid,
  search_query text,
  page_number integer
)
returns table(facility_path text,frequency text,starts_on date,ends_on date,local_time time,is_active boolean)
language sql stable security invoker set search_path = '' as $$
  select r.facility_path,r.frequency,r.starts_on,r.ends_on,r.local_time,r.is_active
  from uni360_private.fixed_cleaning_rules(target_template,search_query) r
  where target_template is not null
  order by r.facility_path,r.starts_on,r.local_time,r.rule_id
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

revoke all on function uni360_private.fixed_cleaning_rules(uuid,text),
  public.fixed_cleaning_templates(text),public.fixed_cleaning_template_rules(uuid,text,integer)
  from public,anon,authenticated;
grant execute on function uni360_private.fixed_cleaning_rules(uuid,text),
  public.fixed_cleaning_templates(text),public.fixed_cleaning_template_rules(uuid,text,integer)
  to authenticated;

notify pgrst, 'reload schema';
commit;
