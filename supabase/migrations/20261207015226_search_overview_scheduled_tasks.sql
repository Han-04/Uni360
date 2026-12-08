begin;

create index preventive_work_order_active_date_idx
  on public.preventive_work_order(scheduled_for,id)
  where cancelled_at is null;

create function public.admin_overview_scheduled_tasks_page(
  work_date date, search_text text, page_number integer
)
returns setof jsonb
language sql stable security invoker set search_path='' as $$
  with filters as (
    select work_date::timestamp at time zone 'Asia/Kuala_Lumpur' as opens,
      (work_date+1)::timestamp at time zone 'Asia/Kuala_Lumpur' as closes,
      lower(btrim(coalesce(search_text,''))) as term
  ), retired as materialized (
    select f.id from public.preventive_facility f
    where f.metadata->'catalog_removed'='true'::jsonb
       or f.metadata->'arena_replaced'='true'::jsonb
  ), page as materialized (
    select o.id,o.title,o.worker_id,o.scheduled_for,o.due_at,o.status,
      a.full_name,a.employee_id
    from filters q
    join public.preventive_work_order o
      on o.scheduled_for>=q.opens and o.scheduled_for<q.closes
    left join public.account a on a.user_id=o.worker_id
    cross join lateral (
      select count(*) as total,
        count(*) filter (where r.id is null) as visible,
        coalesce(bool_or(r.id is null and strpos(lower(t.facility_path),q.term)>0),false) as location_match
      from maintenance_api.preventive_work_order_target t
      left join retired r on r.id=t.facility_id
      where t.work_order_id=o.id
    ) targets
    where (select public.can_manage_workforce()) and o.cancelled_at is null
      and (targets.total=0 or targets.visible>0)
      and (q.term='' or strpos(lower(o.title),q.term)>0
        or strpos(lower(coalesce(a.full_name,'')),q.term)>0
        or strpos(lower(coalesce(a.employee_id,'')),q.term)>0
        or targets.location_match)
    order by o.scheduled_for,o.id
    limit 21 offset greatest(page_number,0)::bigint*20
  )
  select to_jsonb(p) || jsonb_build_object('preventive_work_order_target',coalesce((
    select jsonb_agg(jsonb_build_object('facility_path',t.facility_path)
      order by t.facility_path,t.facility_id)
    from maintenance_api.preventive_work_order_target t
    where t.work_order_id=p.id and not exists (select from retired r where r.id=t.facility_id)
  ),'[]'::jsonb))
  from page p order by p.scheduled_for,p.id;
$$;

revoke all on function public.admin_overview_scheduled_tasks_page(date,text,integer)
  from public,anon,authenticated;
grant execute on function public.admin_overview_scheduled_tasks_page(date,text,integer)
  to authenticated;
notify pgrst,'reload schema';
commit;
