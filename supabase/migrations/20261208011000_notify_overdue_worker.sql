begin;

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

  insert into maintenance_api.preventive_notification (
    recipient_id,
    work_order_id,
    title,
    message
  )
  values (
    order_row.worker_id,
    order_row.id,
    clean_title,
    clean_message
  )
  returning id into created_id;

  return created_id;
end;
$$;

create or replace function public.notify_overdue_worker(
  target_order uuid,
  notification_title text,
  notification_message text
) returns uuid language sql security invoker set search_path = '' as $$
  select uni360_private.notify_overdue_worker(
    target_order,
    notification_title,
    notification_message
  );
$$;

revoke all on function uni360_private.notify_overdue_worker(uuid, text, text),
  public.notify_overdue_worker(uuid, text, text)
  from public, anon, authenticated;

grant execute on function uni360_private.notify_overdue_worker(uuid, text, text),
  public.notify_overdue_worker(uuid, text, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
