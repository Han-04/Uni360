begin;

create or replace function public.fixed_cleaning_templates(search_query text)
returns table(template_id uuid,title text,rule_count bigint)
language sql stable security invoker set search_path = '' as $$
  select min(r.template_id::text)::uuid,min(btrim(r.title)),count(*)
  from uni360_private.fixed_cleaning_rules(null,search_query) r
  group by lower(btrim(r.title))
  order by lower(btrim(r.title));
$$;

create or replace function public.fixed_cleaning_template_rules(
  target_template uuid,
  search_query text,
  page_number integer
)
returns table(facility_path text,frequency text,starts_on date,ends_on date,local_time time,is_active boolean)
language sql stable security invoker set search_path = '' as $$
  select r.facility_path,r.frequency,r.starts_on,r.ends_on,r.local_time,r.is_active
  from uni360_private.fixed_cleaning_rules(null,search_query) r
  where lower(btrim(r.title))=(
    select lower(btrim(d.title))
    from maintenance_api.preventive_task_definition d
    where d.id=target_template
  )
  order by r.facility_path,r.starts_on,r.local_time,r.rule_id
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

commit;
