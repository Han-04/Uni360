begin;

-- Count a day as a scheduled attendance day when the worker has at least one
-- active (non-cancelled) scheduled task on that day (Malaysia time, from 2026-12-04).
-- Days with no scheduled tasks are treated as off days (unless on approved leave
-- or the worker explicitly clocked in).
create or replace function uni360_private.staff_attendance_days(
  worker uuid, first_day date, last_day date
) returns table (work_day date, shift_start timestamptz, clock_in timestamptz, clock_out timestamptz, status text)
language sql stable set search_path = ''
as $$
  with scheduled as (
    select
      (o.scheduled_for at time zone 'Asia/Kuala_Lumpur')::date as day,
      min(o.scheduled_for) as starts
    from public.preventive_work_order o
    where o.worker_id = worker
      and o.cancelled_at is null
      and o.scheduled_for >= (greatest(first_day, date '2026-12-04')::timestamp at time zone 'Asia/Kuala_Lumpur')
      and o.scheduled_for < ((last_day + 1)::timestamp at time zone 'Asia/Kuala_Lumpur')
    group by 1
  )
  select d.day, s.starts, a.clock_in, a.clock_out,
    case
      when exists (
        select 1 from maintenance_api.worker_leave_request r
        where r.worker_id = worker and r.status = 'approved' and d.day between r.starts_on and r.ends_on
      ) or exists (
        select 1 from maintenance_api.worker_availability v
        where v.worker_id = worker and lower(btrim(v.leave_status)) = 'approved'
          and d.day between (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date
                        and (v.shift_end at time zone 'Asia/Kuala_Lumpur')::date
      ) then 'leave'
      when a.clock_in is not null then 'present'
      when s.starts is not null and s.starts + interval '2 hours' < now() then 'absent'
      when s.starts is not null and d.day < (now() at time zone 'Asia/Kuala_Lumpur')::date then 'absent'
    end
  from generate_series(0, last_day - first_day) offset_days(n)
  cross join lateral (select first_day + offset_days.n as day) d
  left join scheduled s on s.day = d.day
  left join uni360_private.staff_attendance a on a.staff_id = worker and a.work_day = d.day;
$$;

revoke all on function uni360_private.staff_attendance_days(uuid, date, date) from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;
