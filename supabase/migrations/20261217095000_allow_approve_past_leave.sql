-- Allow administrators to approve pending leave requests even when the leave
-- dates have already passed. Approving past leave:
--   1. Marks those dates as 'leave' in staff_attendance_days (removing any 'absent'
--      record and restoring the worker's attendance & +5 absence mark).
--   2. Cancels any uncompleted preventive tasks on those passed leave dates so they
--      are not reassigned as overdue to another worker and any -5 overdue deductions
--      for those dates are also restored to the worker's monthly performance score.
begin;

create or replace function uni360_private.review_worker_leave(
  target_request uuid,
  approve boolean,
  feedback text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  request maintenance_api.worker_leave_request;
  today_myt date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  today_start timestamptz := today_myt::timestamp at time zone 'Asia/Kuala_Lumpur';
  opens timestamptz;
  closes timestamptz;
  slot_end timestamptz;
  leave_slot uuid;
  replacement uuid;
  target_order uuid;
  reassigned integer := 0;
  uncovered integer := 0;
  active integer := 0;
  result text;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if approve is null or (not approve and nullif(btrim(feedback), '') is null) then
    raise exception 'Give a reason when rejecting a request.' using errcode = '23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into request
  from maintenance_api.worker_leave_request r
  where r.id = target_request
  for update;

  if not found or request.status <> 'pending' then
    raise exception 'This request is no longer pending. Refresh the list.' using errcode = '23514';
  end if;

  result := case when approve then 'approved' else 'rejected' end;

  if approve then
    opens := request.starts_on::timestamp at time zone 'Asia/Kuala_Lumpur';
    closes := (request.ends_on + 1)::timestamp at time zone 'Asia/Kuala_Lumpur';
    slot_end := closes - interval '1 second';

    insert into maintenance_api.worker_availability
      (worker_id, availability, shift_start, shift_end, availability_status, leave_status)
    values (request.worker_id, 'Approved leave', opens, slot_end, 'unavailable', 'approved')
    returning availability_id into leave_slot;

    -- For past leave dates, cancel uncompleted tasks on those days so they do not
    -- count as overdue deductions against the worker or get reassigned as overdue.
    update public.preventive_work_order
    set cancelled_at = now()
    where worker_id = request.worker_id
      and status in ('assigned', 'in_progress')
      and cancelled_at is null
      and scheduled_for < least(closes, today_start)
      and due_at > opens;

    -- For today / future leave dates, count in-progress tasks and reassign unstarted tasks.
    if closes > today_start then
      select count(*) into active
      from public.preventive_work_order
      where worker_id = request.worker_id
        and status = 'in_progress'
        and cancelled_at is null
        and scheduled_for >= today_start
        and scheduled_for < closes
        and due_at > greatest(opens, today_start);

      for target_order in
        select id
        from public.preventive_work_order
        where worker_id = request.worker_id
          and status = 'assigned'
          and cancelled_at is null
          and scheduled_for >= today_start
          and scheduled_for < closes
          and due_at > greatest(opens, today_start)
        order by scheduled_for, id
        for update
      loop
        replacement := uni360_private.leave_replacement(target_order, request.worker_id);
        update public.preventive_work_order set worker_id = replacement where id = target_order;
        if replacement is null then
          uncovered := uncovered + 1;
        else
          reassigned := reassigned + 1;
        end if;
      end loop;
    end if;
  end if;

  update maintenance_api.worker_leave_request
  set status = result,
    reviewed_at = now(),
    reviewed_by = auth.uid(),
    review_note = nullif(btrim(feedback), ''),
    availability_id = leave_slot,
    reassigned_count = reassigned,
    uncovered_count = uncovered,
    active_count = active
  where id = target_request;

  insert into maintenance_api.preventive_notification(recipient_id, leave_request_id, title, message)
  values (
    request.worker_id,
    target_request,
    case when approve then 'Leave approved' else 'Leave rejected' end,
    to_char(request.starts_on, 'DD Mon YYYY') ||
      case when request.ends_on <> request.starts_on
        then ' to ' || to_char(request.ends_on, 'DD Mon YYYY')
        else ''
      end ||
      coalesce(' · ' || nullif(btrim(feedback), ''), '')
  );

  return jsonb_build_object(
    'status', result,
    'reassigned', reassigned,
    'uncovered', uncovered,
    'active', active
  );
end;
$$;

revoke all on function uni360_private.review_worker_leave(uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function uni360_private.review_worker_leave(uuid, boolean, text),
  public.review_worker_leave(uuid, boolean, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
