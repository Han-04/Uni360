-- Keep these recurring windows aligned with build_day_optimizer_snapshot.
create function uni360_private.admin_planned_worker_availability(
  target_worker uuid, first_date date, end_date date
) returns table (
  availability text, shift_start timestamptz, shift_end timestamptz,
  availability_status text, leave_status text
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Workforce administrator access required.' using errcode = '42501';
  end if;
  if first_date is null or end_date is null
    or not isfinite(first_date) or not isfinite(end_date)
    or end_date - first_date not between 1 and 31 then
    raise exception 'Choose a date range of up to 31 days.' using errcode = '23514';
  end if;

  return query
  with profile as (
    select w.fixed_shift, r.shift_hour, r.weekdays
    from public.worker_profile w
    join public.account a on a.user_id = w.worker_id
    left join uni360_private.fixed_patrol_roster r on r.worker_id = w.worker_id
    where w.worker_id = target_worker and a.is_active and a.role = 'worker'
      and lower(btrim(w.employment_status)) = 'active'
  ), dates as (
    select first_date + offset_day as work_date
    from generate_series(0, end_date - first_date - 1) as offsets(offset_day)
    where first_date + offset_day >= (now() at time zone 'Asia/Kuala_Lumpur')::date
  ), days as (
    select d.work_date,
      d.work_date::timestamp at time zone 'Asia/Kuala_Lumpur' as starts,
      (d.work_date + 1)::timestamp at time zone 'Asia/Kuala_Lumpur' as ends,
      extract(isodow from d.work_date)::int as weekday,
      exists (
        select from maintenance_api.worker_leave_request l
        where l.worker_id = target_worker and l.status = 'approved'
          and d.work_date between l.starts_on and l.ends_on
      ) as approved_leave
    from dates d
  ), recurring as (
    select d.starts + make_interval(mins => slot.first_minute) as starts,
      d.starts + make_interval(mins => slot.last_minute) as ends
    from days d cross join profile w
    cross join lateral (
      select first_minute, last_minute from (values
        ('morning', 480, 720), ('morning', 780, 960),
        ('afternoon', 840, 1080), ('afternoon', 1140, 1320)
      ) s(shift_name, first_minute, last_minute)
      where w.fixed_shift = s.shift_name and d.weekday <= 6
      union all
      select w.shift_hour * 60, (w.shift_hour + 8) * 60
      where (w.weekdays & (1 << (d.weekday - 1))) <> 0
      union all
      select first_minute, last_minute from (values
        (480, 720), (780, 1020)
      ) s(first_minute, last_minute)
      where w.fixed_shift is null and w.shift_hour is null and d.weekday <= 5
    ) slot
    where not d.approved_leave and not exists (
      select from maintenance_api.worker_availability v
      where v.worker_id = target_worker and v.shift_start < d.ends and v.shift_end > d.starts
    )
  )
  select 'Planned shift'::text, r.starts, r.ends, 'available'::text, 'none'::text
  from recurring r
  union all
  select 'Approved leave'::text, d.starts, d.ends, 'unavailable'::text, 'approved'::text
  from days d
  where d.approved_leave and not exists (
    select from maintenance_api.worker_availability v
    where v.worker_id = target_worker and v.shift_start < d.ends and v.shift_end > d.starts
      and lower(btrim(v.leave_status)) = 'approved'
  );
end;
$$;

create function public.admin_planned_worker_availability(
  target_worker uuid, first_date date, end_date date
) returns table (
  availability text, shift_start timestamptz, shift_end timestamptz,
  availability_status text, leave_status text
)
language sql stable security invoker set search_path = ''
as $$
  select * from uni360_private.admin_planned_worker_availability(target_worker, first_date, end_date);
$$;

revoke all on function uni360_private.admin_planned_worker_availability(uuid,date,date),
  public.admin_planned_worker_availability(uuid,date,date) from public, anon, authenticated;
grant execute on function uni360_private.admin_planned_worker_availability(uuid,date,date),
  public.admin_planned_worker_availability(uuid,date,date) to authenticated;
