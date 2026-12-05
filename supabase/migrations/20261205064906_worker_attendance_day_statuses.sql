begin;

create or replace function uni360_private.staff_attendance_overview(month_start date) returns jsonb
language sql stable security definer set search_path = '' as $$
  with bounds as (
    select month_start as first_day,
      least((month_start + interval '1 month')::date, today + 1) as end_day, today
    from (select (now() at time zone 'Asia/Kuala_Lumpur')::date as today) current_day
    where isfinite(month_start) and extract(day from month_start) = 1
  ), staff as (
    select user_id from public.account
    where user_id = (select auth.uid()) and is_active
      and role in ('worker', 'administrator', 'super_administrator')
  ), scheduled as (
    select distinct (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date as work_day
    from staff s join maintenance_api.worker_availability v on v.worker_id = s.user_id
    cross join bounds b
    where v.shift_start >= (greatest(b.first_day, date '2026-12-04')::timestamp at time zone 'Asia/Kuala_Lumpur')
      and v.shift_start < (b.end_day::timestamp at time zone 'Asia/Kuala_Lumpur')
      and lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none', 'rejected')
  ), days as (
    select s.user_id, b.first_day + d.day_offset as work_day, b.today
    from bounds b cross join staff s
    cross join lateral generate_series(0, b.end_day - b.first_day - 1) as d(day_offset)
  ), daily as (
    select d.work_day, d.today, a.clock_in, a.clock_out, s.work_day is not null as scheduled,
      exists (
        select 1 from maintenance_api.worker_leave_request r
        where r.worker_id = d.user_id and r.status = 'approved'
          and d.work_day between r.starts_on and r.ends_on
      ) or exists (
        select 1 from maintenance_api.worker_availability v
        where v.worker_id = d.user_id and lower(btrim(v.leave_status)) = 'approved'
          and (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date <= d.work_day
          and (v.shift_end at time zone 'Asia/Kuala_Lumpur')::date >= d.work_day
      ) as on_leave
    from days d
    left join scheduled s using (work_day)
    left join uni360_private.staff_attendance a on a.staff_id = d.user_id and a.work_day = d.work_day
  ), statuses as (
    select work_day, clock_in, clock_out, scheduled,
      case when on_leave then 'leave' when clock_in is not null then 'present' else 'absent' end as status
    from daily
    where on_leave or clock_in is not null or (scheduled and work_day < today)
  )
  select jsonb_build_object(
    'scheduled_days', count(*) filter (where scheduled and status <> 'leave'),
    'attended_days', count(*) filter (where scheduled and status = 'present'),
    'records', uni360_private.staff_attendance_month(month_start),
    'days', coalesce(jsonb_agg(jsonb_build_object(
      'work_day', work_day, 'clock_in', clock_in, 'clock_out', clock_out, 'status', status
    ) order by work_day), '[]'::jsonb)
  ) from statuses;
$$;

commit;
