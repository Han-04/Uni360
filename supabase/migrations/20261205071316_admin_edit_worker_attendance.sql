begin;

create function uni360_private.admin_worker_attendance(target_worker uuid, attendance_date date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  result jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  select jsonb_build_object('clock_in', a.clock_in, 'clock_out', a.clock_out) into result
  from uni360_private.staff_attendance a join public.account w on w.user_id = a.staff_id
  where a.staff_id = target_worker and a.work_day = attendance_date and w.role = 'worker';
  return coalesce(result, '{}'::jsonb);
end;
$$;

create function uni360_private.admin_update_worker_attendance(
  target_worker uuid, attendance_date date, new_clock_in timestamptz, new_clock_out timestamptz,
  expected_clock_in timestamptz, expected_clock_out timestamptz
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  if attendance_date is null or new_clock_in is null
    or (new_clock_in at time zone 'Asia/Kuala_Lumpur')::date <> attendance_date
    or (new_clock_out is not null and (new_clock_out at time zone 'Asia/Kuala_Lumpur')::date <> attendance_date) then
    raise exception 'Enter attendance times on the selected date in Malaysia time.' using errcode = '23514';
  end if;
  if new_clock_out < new_clock_in then
    raise exception 'Clock-out must be at or after clock-in.' using errcode = '23514';
  end if;
  if new_clock_in > now() or new_clock_out > now() then
    raise exception 'Attendance times cannot be in the future.' using errcode = '23514';
  end if;
  if expected_clock_out is not null and new_clock_out is null then
    raise exception 'Enter a replacement time for the recorded clock-out.' using errcode = '23514';
  end if;

  -- Coordinate with worker clock-in, clock-out, and same-day assignment.
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  update uni360_private.staff_attendance a
  set clock_in = new_clock_in, clock_out = new_clock_out
  where a.staff_id = target_worker and a.work_day = attendance_date
    and (a.clock_in, a.clock_out) is not distinct from (expected_clock_in, expected_clock_out)
    and exists (select 1 from public.account w where w.user_id = a.staff_id and w.role = 'worker');
  if not found then
    raise exception 'Attendance has changed or is unavailable. Close the editor and refresh the record.' using errcode = '23514';
  end if;
end;
$$;

create function public.admin_worker_attendance(target_worker uuid, attendance_date date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.admin_worker_attendance(target_worker, attendance_date);
$$;

create function public.admin_update_worker_attendance(
  target_worker uuid, attendance_date date, new_clock_in timestamptz, new_clock_out timestamptz,
  expected_clock_in timestamptz, expected_clock_out timestamptz
) returns void
language sql security invoker set search_path = '' as $$
  select uni360_private.admin_update_worker_attendance(target_worker, attendance_date,
    new_clock_in, new_clock_out, expected_clock_in, expected_clock_out);
$$;

revoke all on function
  uni360_private.admin_worker_attendance(uuid, date), public.admin_worker_attendance(uuid, date),
  uni360_private.admin_update_worker_attendance(uuid, date, timestamptz, timestamptz, timestamptz, timestamptz),
  public.admin_update_worker_attendance(uuid, date, timestamptz, timestamptz, timestamptz, timestamptz)
  from public, anon;
grant execute on function
  uni360_private.admin_worker_attendance(uuid, date), public.admin_worker_attendance(uuid, date),
  uni360_private.admin_update_worker_attendance(uuid, date, timestamptz, timestamptz, timestamptz, timestamptz),
  public.admin_update_worker_attendance(uuid, date, timestamptz, timestamptz, timestamptz, timestamptz)
  to authenticated;

notify pgrst, 'reload schema';

commit;
