-- Separate unnotified overdue tasks from notified overdue history, and let
-- administrators view the exact notification title/message already sent.
begin;

-- 1. Explicitly tag manual overdue reminders on preventive_notification so they
--    are never confused with automatic 'New task assigned' / 'Scheduled task' alerts.
alter table maintenance_api.preventive_notification
  add column if not exists is_overdue_reminder boolean not null default false;

update maintenance_api.preventive_notification
set is_overdue_reminder = true
where work_order_id is not null
  and leave_request_id is null
  and title not in (
    'New task assigned',
    'Scheduled task',
    'Task approved',
    'Task returned for changes',
    'Changes requested',
    'Weekly security roster'
  );

-- 2. Record sender_id + is_overdue_reminder = true and prevent duplicate sends.
create or replace function uni360_private.notify_overdue_worker(
  target_order uuid,
  notification_title text,
  notification_message text
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  order_row record;
  clean_title text;
  clean_message text;
  created_id uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;

  clean_title := btrim(coalesce(notification_title, ''));
  clean_message := btrim(coalesce(notification_message, ''));
  if clean_title = '' then
    raise exception 'Notification title is required.' using errcode = '22023';
  end if;
  if length(clean_title) > 160 then
    raise exception 'Notification title is too long.' using errcode = '22023';
  end if;
  if clean_message = '' then
    raise exception 'Notification message is required.' using errcode = '22023';
  end if;
  if length(clean_message) > 2000 then
    raise exception 'Notification message is too long.' using errcode = '22023';
  end if;

  select o.id, o.worker_id, o.title
    into order_row
  from public.preventive_work_order o
  where o.id = target_order and o.cancelled_at is null;

  if not found then
    raise exception 'Work order not found.' using errcode = 'P0002';
  end if;
  if order_row.worker_id is null then
    raise exception 'This task has no assigned worker to notify.' using errcode = '22023';
  end if;

  if exists (
    select 1
    from maintenance_api.preventive_notification n
    where n.work_order_id = order_row.id
      and n.is_overdue_reminder = true
  ) then
    raise exception 'This overdue task has already been notified.' using errcode = '23505';
  end if;

  insert into maintenance_api.preventive_notification (
    recipient_id,
    sender_id,
    work_order_id,
    title,
    message,
    is_overdue_reminder
  )
  values (
    order_row.worker_id,
    auth.uid(),
    order_row.id,
    clean_title,
    clean_message,
    true
  )
  returning id into created_id;

  return created_id;
end;
$$;

-- 3. Paginated RPC for Overdue tasks (notified_only = false) and History (notified_only = true),
--    matching only explicit overdue reminders (is_overdue_reminder = true).
create or replace function uni360_private.admin_overdue_work_orders(
  page_number integer default 0,
  notified_only boolean default false,
  target_workers uuid[] default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  safe_page integer := greatest(coalesce(page_number, 0), 0);
  today_start timestamptz :=
    ((now() at time zone 'Asia/Kuala_Lumpur')::date)::timestamp
      at time zone 'Asia/Kuala_Lumpur';
  result jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;

  with overdue as (
    select
      o.id,
      o.title,
      o.worker_id,
      o.scheduled_for,
      o.due_at,
      o.status,
      notif.title as notification_title,
      notif.message as notification_message,
      notif.created_at as notified_at
    from public.preventive_work_order o
    left join lateral (
      select n.title, n.message, n.created_at
      from maintenance_api.preventive_notification n
      where n.work_order_id = o.id
        and n.is_overdue_reminder = true
      order by n.created_at desc, n.id desc
      limit 1
    ) notif on true
    where o.cancelled_at is null
      and o.status in ('assigned', 'in_progress')
      and o.worker_id is not null
      and o.scheduled_for < today_start
      and (target_workers is null or o.worker_id = any(target_workers))
      and (
        (notified_only and notif.created_at is not null)
        or (not notified_only and notif.created_at is null)
      )
    order by
      case when notified_only then notif.created_at else o.scheduled_for end desc,
      o.id
    offset safe_page * 25
    limit 26
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', ov.id,
        'title', ov.title,
        'worker_id', ov.worker_id,
        'scheduled_for', ov.scheduled_for,
        'due_at', ov.due_at,
        'status', ov.status,
        'notification_title', ov.notification_title,
        'notification_message', ov.notification_message,
        'notified_at', ov.notified_at,
        'preventive_work_order_target', coalesce((
          select jsonb_agg(jsonb_build_object('facility_path', t.facility_path))
          from maintenance_api.preventive_work_order_target t
          where t.work_order_id = ov.id
        ), '[]'::jsonb)
      )
      order by
        case when notified_only then ov.notified_at else ov.scheduled_for end desc,
        ov.id
    ),
    '[]'::jsonb
  )
  into result
  from overdue ov;

  return result;
end;
$$;

create or replace function public.admin_overdue_work_orders(
  page_number integer default 0,
  notified_only boolean default false,
  target_workers uuid[] default null
) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.admin_overdue_work_orders(
    page_number,
    notified_only,
    target_workers
  );
$$;

revoke all on function uni360_private.admin_overdue_work_orders(integer, boolean, uuid[]),
  public.admin_overdue_work_orders(integer, boolean, uuid[])
  from public, anon, authenticated;

grant execute on function uni360_private.admin_overdue_work_orders(integer, boolean, uuid[]),
  public.admin_overdue_work_orders(integer, boolean, uuid[])
  to authenticated;

notify pgrst, 'reload schema';
commit;
