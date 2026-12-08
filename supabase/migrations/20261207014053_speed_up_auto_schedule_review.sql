begin;

create index preventive_work_order_active_title_idx
  on public.preventive_work_order(title)
  where cancelled_at is null;

create function public.admin_scheduled_task_names()
returns text[]
language sql stable security invoker set search_path='' as $$
  with retired as materialized (
    select f.id
    from maintenance_api.preventive_facility f
    where f.metadata->'catalog_removed'='true'::jsonb
       or f.metadata->'arena_replaced'='true'::jsonb
  ), titles as (
    select distinct o.title
    from public.preventive_work_order o
    where o.cancelled_at is null and (select public.can_manage_workforce())
  )
  select coalesce(array_agg(t.title order by lower(t.title),t.title),array[]::text[])
  from titles t
  where exists (
    select from public.preventive_work_order o
    where o.cancelled_at is null and o.title=t.title
      and (
        not exists (
          select from maintenance_api.preventive_work_order_target target
          where target.work_order_id=o.id
        )
        or exists (
          select from maintenance_api.preventive_work_order_target target
          where target.work_order_id=o.id
            and not exists (select from retired f where f.id=target.facility_id)
        )
      )
  );
$$;

revoke all on function public.admin_scheduled_task_names() from public,anon,authenticated;
grant execute on function public.admin_scheduled_task_names() to authenticated;
notify pgrst,'reload schema';

commit;
