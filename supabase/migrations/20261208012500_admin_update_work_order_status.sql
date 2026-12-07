begin;

create or replace function uni360_private.admin_update_work_order_status(
  target_order uuid,
  next_status text,
  status_remark text
) returns text language plpgsql security definer set search_path = '' as $$
declare
  order_row public.preventive_work_order%rowtype;
  clean_status text;
  clean_remark text;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;

  clean_status := lower(btrim(coalesce(next_status, '')));
  clean_remark := btrim(coalesce(status_remark, ''));

  if clean_status not in ('assigned', 'in_progress', 'submitted', 'completed', 'cancelled') then
    raise exception 'Choose a valid task status.' using errcode = '22023';
  end if;
  if clean_remark = '' then
    raise exception 'Please enter a remark for this status change.' using errcode = '22023';
  end if;
  if length(clean_remark) > 2000 then
    raise exception 'Remark is too long.' using errcode = '22023';
  end if;

  select o.*
    into order_row
  from public.preventive_work_order o
  where o.id = target_order
  for update;

  if not found then
    raise exception 'Work order not found.' using errcode = 'P0002';
  end if;

  if clean_status = 'cancelled' then
    delete from maintenance_api.preventive_work_completion
    where work_order_id = target_order;

    if order_row.status = 'completed' then
      update public.preventive_work_order
      set status = 'assigned'
      where id = target_order;
    end if;

    update public.preventive_work_order
    set cancelled_at = coalesce(cancelled_at, now()),
        review_note = clean_remark
    where id = target_order;

    return 'cancelled';
  end if;

  if clean_status = 'completed' then
    update public.preventive_work_order
    set status = 'completed',
        cancelled_at = null,
        started_at = coalesce(started_at, now()),
        submitted_at = coalesce(submitted_at, now()),
        review_note = clean_remark
    where id = target_order;

    if order_row.worker_id is not null and not exists (
      select 1 from maintenance_api.preventive_work_completion
      where work_order_id = target_order
    ) then
      insert into maintenance_api.preventive_work_completion (
        work_order_id,
        worker_id,
        notes,
        photo_path
      )
      values (
        target_order,
        order_row.worker_id,
        coalesce(nullif(order_row.worker_notes, ''), clean_remark),
        (
          select path
          from maintenance_api.preventive_work_evidence
          where work_order_id = target_order
          order by created_at, path
          limit 1
        )
      );
    end if;

    return 'completed';
  end if;

  -- Moving to assigned, in_progress, or submitted: clear completion row if previously completed.
  delete from maintenance_api.preventive_work_completion
  where work_order_id = target_order;

  update public.preventive_work_order
  set status = clean_status,
      cancelled_at = null,
      started_at = case
        when clean_status = 'assigned' then null
        else coalesce(started_at, now())
      end,
      submitted_at = case
        when clean_status = 'submitted' then coalesce(submitted_at, now())
        else null
      end,
      review_note = clean_remark
  where id = target_order;

  return clean_status;
end;
$$;

create or replace function public.admin_update_work_order_status(
  target_order uuid,
  next_status text,
  status_remark text
) returns text language sql security invoker set search_path = '' as $$
  select uni360_private.admin_update_work_order_status(
    target_order,
    next_status,
    status_remark
  );
$$;

revoke all on function uni360_private.admin_update_work_order_status(uuid, text, text),
  public.admin_update_work_order_status(uuid, text, text)
  from public, anon, authenticated;

grant execute on function uni360_private.admin_update_work_order_status(uuid, text, text),
  public.admin_update_work_order_status(uuid, text, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
