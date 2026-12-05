begin;

create function uni360_private.staff_campus_clock(
  action text, latitude double precision, longitude double precision,
  accuracy double precision, fix_at timestamptz
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  staff_role text;
  entry uni360_private.staff_attendance%rowtype;
begin
  select role into staff_role from public.account where user_id = actor and is_active
    and role in ('worker', 'administrator', 'super_administrator');
  if not found then
    raise exception 'Only active staff can use attendance.' using errcode = '42501';
  end if;

  if action = 'verify' or (action = 'in' and staff_role = 'worker') then
    perform uni360_private.require_tar_umt_fix(latitude, longitude, accuracy, fix_at);
  end if;

  if action = 'in' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    insert into uni360_private.staff_attendance(staff_id, work_day)
      values (actor, today) on conflict do nothing;
  elsif action = 'out' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    update uni360_private.staff_attendance set clock_out = now()
      where staff_id = actor and work_day = today and clock_out is null;
  elsif action is distinct from 'status' and action is distinct from 'verify' then
    raise exception 'Choose an attendance action.' using errcode = '23514';
  end if;

  select * into entry from uni360_private.staff_attendance
    where staff_id = actor and work_day = today;
  return jsonb_build_object('clock_in', entry.clock_in, 'clock_out', entry.clock_out);
end;
$$;

-- Keep the existing status, clock-out, and administrator APIs.
create or replace function uni360_private.staff_clock(action text) returns jsonb
language sql security invoker set search_path = '' as $$
  select uni360_private.staff_campus_clock(action, null, null, null, null);
$$;

create function public.staff_campus_clock(
  action text, latitude double precision, longitude double precision,
  accuracy double precision, fix_at timestamptz
) returns jsonb
language sql security invoker set search_path = '' as $$
  select uni360_private.staff_campus_clock(action, latitude, longitude, accuracy, fix_at);
$$;

create function uni360_private.staff_attendance_month(month_start date) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'work_day', a.work_day, 'clock_in', a.clock_in, 'clock_out', a.clock_out
  ) order by a.work_day desc), '[]'::jsonb)
  from uni360_private.staff_attendance a
  join public.account staff on staff.user_id = a.staff_id
  where a.staff_id = (select auth.uid()) and staff.is_active
    and staff.role in ('worker', 'administrator', 'super_administrator')
    and isfinite(month_start) and extract(day from month_start) = 1
    and a.work_day >= month_start and a.work_day < month_start + interval '1 month';
$$;

create function public.staff_attendance_month(month_start date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.staff_attendance_month(month_start);
$$;

revoke all on function
  uni360_private.staff_campus_clock(text, double precision, double precision, double precision, timestamptz),
  public.staff_campus_clock(text, double precision, double precision, double precision, timestamptz),
  uni360_private.staff_attendance_month(date), public.staff_attendance_month(date)
  from public, anon;
grant execute on function
  uni360_private.staff_campus_clock(text, double precision, double precision, double precision, timestamptz),
  public.staff_campus_clock(text, double precision, double precision, double precision, timestamptz),
  uni360_private.staff_attendance_month(date), public.staff_attendance_month(date)
  to authenticated;

notify pgrst, 'reload schema';

commit;
