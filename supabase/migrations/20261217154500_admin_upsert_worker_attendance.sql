-- Allow administrators to record clock-in / clock-out for a date with no attendance row yet,
-- in addition to editing existing attendance records.
begin;

create or replace function uni360_private.admin_update_worker_attendance(
  target_worker uuid,
  attendance_date date,
  new_clock_in timestamptz,
  new_clock_out timestamptz,
  expected_clock_in timestamptz,
  expected_clock_out timestamptz
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  if attendance_date is null or new_clock_in is null
    or (new_clock_in at time zone 'Asia/Kuala_Lumpur')::date <> attendance_date
    or (new_clock_out is not null and (new_clock_out at time zone 'Asia/Kuala_Lumpur')::date <> attendance_date) then
    raise exception 'Enter attendance times on the selected date in Malaysia time.' using errcode = '23514';
  end if;
  if new_clock_out is not null and new_clock_out < new_clock_in then
    raise exception 'Clock-out must be at or after clock-in.' using errcode = '23514';
  end if;
  if new_clock_in > now() or (new_clock_out is not null and new_clock_out > now()) then
    raise exception 'Attendance times cannot be in the future.' using errcode = '23514';
  end if;
  if expected_clock_out is not null and new_clock_out is null then
    raise exception 'Enter a replacement time for the recorded clock-out.' using errcode = '23514';
  end if;

  -- Coordinate with worker clock-in, clock-out, and same-day assignment.
  perform pg_catalog.pg_advisory_xact_lock(360, 2);

  if not exists (
    select 1 from public.account w
    where w.user_id = target_worker and w.role = 'worker'
  ) then
    raise exception 'Worker account not found.' using errcode = '23514';
  end if;

  if expected_clock_in is null then
    if exists (
      select 1 from uni360_private.staff_attendance a
      where a.staff_id = target_worker and a.work_day = attendance_date
    ) then
      raise exception 'Attendance has changed. Close the editor and refresh the record.' using errcode = '23514';
    end if;

    insert into uni360_private.staff_attendance (staff_id, work_day, clock_in, clock_out)
    values (target_worker, attendance_date, new_clock_in, new_clock_out);
  else
    update uni360_private.staff_attendance a
    set clock_in = new_clock_in, clock_out = new_clock_out
    where a.staff_id = target_worker and a.work_day = attendance_date
      and (a.clock_in, a.clock_out) is not distinct from (expected_clock_in, expected_clock_out);

    if not found then
      raise exception 'Attendance has changed or is unavailable. Close the editor and refresh the record.' using errcode = '23514';
    end if;
  end if;
end;
$$;

notify pgrst, 'reload schema';
commit;
