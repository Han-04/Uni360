begin;

create function uni360_private.staff_attendance_overview(month_start date) returns jsonb
language sql stable security definer set search_path = '' as $$
  with bounds as (
    select greatest(month_start, date '2026-12-04') as first_day,
      least((month_start + interval '1 month')::date, today + 1) as end_day, today
    from (select (now() at time zone 'Asia/Kuala_Lumpur')::date as today) current_day
    where isfinite(month_start) and extract(day from month_start) = 1
  ), staff as (
    select user_id from public.account
    where user_id = (select auth.uid()) and is_active
      and role in ('worker', 'administrator', 'super_administrator')
  ), scheduled as (
    select distinct s.user_id, (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date as work_day, b.today
    from staff s join maintenance_api.worker_availability v on v.worker_id = s.user_id
    cross join bounds b
    where v.shift_start >= (b.first_day::timestamp at time zone 'Asia/Kuala_Lumpur')
      and v.shift_start < (b.end_day::timestamp at time zone 'Asia/Kuala_Lumpur')
      and lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none', 'rejected')
  ), totals as (
    select count(*) as scheduled_days, count(a.work_day) as attended_days
    from scheduled d
    left join uni360_private.staff_attendance a on a.staff_id = d.user_id and a.work_day = d.work_day
    where (d.work_day < d.today or a.work_day is not null)
      and not exists (
        select 1 from maintenance_api.worker_leave_request r
        where r.worker_id = d.user_id and r.status = 'approved'
          and d.work_day between r.starts_on and r.ends_on
      )
      and not exists (
        select 1 from maintenance_api.worker_availability v
        where v.worker_id = d.user_id and lower(btrim(v.leave_status)) = 'approved'
          and (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date <= d.work_day
          and (v.shift_end at time zone 'Asia/Kuala_Lumpur')::date >= d.work_day
      )
  )
  select jsonb_build_object(
    'scheduled_days', scheduled_days,
    'attended_days', attended_days,
    'records', uni360_private.staff_attendance_month(month_start)
  ) from totals;
$$;

create function public.staff_attendance_overview(month_start date) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select uni360_private.staff_attendance_overview(month_start);
$$;

revoke all on function uni360_private.staff_attendance_overview(date), public.staff_attendance_overview(date)
  from public, anon;
grant execute on function uni360_private.staff_attendance_overview(date), public.staff_attendance_overview(date)
  to authenticated;

notify pgrst, 'reload schema';

commit;
