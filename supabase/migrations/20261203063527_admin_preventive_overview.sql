create function public.admin_preventive_overview()
returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $$
declare
  local_date date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  today_start timestamptz := local_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  tomorrow_start timestamptz := (local_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  history_start timestamptz := (local_date - 30)::timestamp at time zone 'Asia/Kuala_Lumpur';
  overview jsonb;
begin
  if not (select public.can_manage_workforce()) then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  with retired as materialized (
    select f.id
    from maintenance_api.preventive_facility f
    where f.metadata->'catalog_removed' = 'true'::jsonb
       or f.metadata->'arena_replaced' = 'true'::jsonb
  ),
  orders as materialized (
    select o.id, o.title, o.scheduled_for, o.due_at, o.submitted_at, o.status,
      o.scheduled_for < today_start and o.worker_id is not null
        and o.status in ('assigned', 'in_progress') as overdue,
      o.scheduled_for >= now() and o.worker_id is null
        and o.status = 'assigned' as needs_coverage
    from maintenance_api.preventive_work_order o
    where o.cancelled_at is null
      and (
        o.scheduled_for >= history_start and o.scheduled_for < tomorrow_start
        or o.status = 'submitted'
        or o.scheduled_for < today_start and o.worker_id is not null
          and o.status in ('assigned', 'in_progress')
        or o.scheduled_for >= now() and o.worker_id is null and o.status = 'assigned'
      )
      and (
        not exists (
          select 1 from maintenance_api.preventive_work_order_target t
          where t.work_order_id = o.id
        )
        or exists (
          select 1 from maintenance_api.preventive_work_order_target t
          where t.work_order_id = o.id
            and not exists (select 1 from retired r where r.id = t.facility_id)
        )
      )
  ),
  totals as (
    select count(*) filter (
        where scheduled_for >= today_start and scheduled_for < tomorrow_start
      ) as scheduled_today,
      count(*) filter (where overdue) as overdue,
      count(*) filter (where status = 'submitted') as awaiting_approval,
      count(*) filter (where needs_coverage) as needs_coverage
    from orders
  ),
  task_queue as (
    (select id, title, 'overdue' as kind, due_at as event_at
     from orders where overdue order by due_at, id limit 1)
    union all
    (select id, title, 'coverage', scheduled_for
     from orders where needs_coverage order by scheduled_for, id limit 1)
    union all
    (select id, title, 'approval', submitted_at
     from orders where status = 'submitted' order by submitted_at, id limit 1)
  ),
  queue_details as (
    select q.kind, q.title, q.event_at,
      case count(t.facility_path)
        when 0 then null
        when 1 then min(t.facility_path)
        else count(t.facility_path)::text || ' locations'
      end as location
    from task_queue q
    left join maintenance_api.preventive_work_order_target t
      on t.work_order_id = q.id
      and not exists (select 1 from retired r where r.id = t.facility_id)
    group by q.id, q.kind, q.title, q.event_at
  ),
  oldest_leave as (
    select leave_type, starts_on, ends_on
    from maintenance_api.worker_leave_request
    where status = 'pending'
    order by requested_at, id
    limit 1
  ),
  daily as (
    select (scheduled_for at time zone 'Asia/Kuala_Lumpur')::date as day,
      count(*) as scheduled,
      count(*) filter (where status = 'completed') as completed
    from orders
    where scheduled_for >= history_start and scheduled_for < today_start
    group by 1
  )
  select jsonb_build_object(
    'today', local_date,
    'counts', to_jsonb(totals),
    'task_queue', coalesce(
      (select jsonb_agg(to_jsonb(q) order by q.kind) from queue_details q),
      '[]'::jsonb
    ),
    'leave', (select to_jsonb(l) from oldest_leave l),
    'days', (
      select jsonb_agg(jsonb_build_object(
        'day', local_date - period.days_ago,
        'scheduled', coalesce(daily.scheduled, 0),
        'completed', coalesce(daily.completed, 0)
      ) order by period.days_ago desc)
      from generate_series(1, 30) as period(days_ago)
      left join daily on daily.day = local_date - period.days_ago
    )
  ) into overview
  from totals;

  return overview;
end;
$$;

revoke all on function public.admin_preventive_overview() from public, anon, authenticated;
grant execute on function public.admin_preventive_overview() to authenticated;
