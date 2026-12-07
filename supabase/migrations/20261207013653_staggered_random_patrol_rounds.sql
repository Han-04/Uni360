begin;

create or replace function uni360_private.fixed_patrol_candidates(
  target_week date, slot_start timestamptz, template_id uuid, ignored_order uuid default null,
  excluded_worker uuid default null
)
returns setof uuid language sql stable security invoker set search_path = '' as $$
  select d.worker_id
  from uni360_private.fixed_patrol_duty d
  cross join lateral (
    select count(*) as round_count, coalesce(bool_or(
      r.starts in (slot_start-interval '1 hour',slot_start+interval '1 hour')
    ),false) as adjacent
    from public.preventive_work_order o
    join uni360_private.fixed_patrol_round r on r.work_order_id=o.id
    where o.worker_id=d.worker_id and o.cancelled_at is null
      and o.id is distinct from ignored_order
      and o.scheduled_for>=d.starts and o.scheduled_for<d.ends
      and r.monday=d.monday
  ) assigned
  where d.monday=target_week and d.starts<=slot_start and d.ends>=slot_start+interval '1 hour'
    and not d.on_leave and d.break_start is not null and d.break_start<>slot_start
    and d.worker_id is distinct from excluded_worker
    and assigned.round_count<4 and not assigned.adjacent
    and uni360_private.fixed_patrol_guard(d.worker_id,template_id)
    and uni360_private.fixed_patrol_hour_free(d.worker_id,slot_start,ignored_order)
    and (
      select coalesce(sum(extract(epoch from (least(o.due_at,d.ends)-greatest(o.scheduled_for,d.starts)))/60),0)
      from public.preventive_work_order o
      where o.worker_id=d.worker_id and o.cancelled_at is null and o.id is distinct from ignored_order
        and o.scheduled_for<d.ends and o.due_at>d.starts
    )+60<=least(420,(select w.daily_work_limit_minutes from public.worker_profile w where w.worker_id=d.worker_id))
  -- The time seed changes the ordering per round and week, and retries use the same order.
  order by md5(extract(epoch from slot_start)::bigint::text||':'||d.worker_id::text),d.worker_id;
$$;

commit;
