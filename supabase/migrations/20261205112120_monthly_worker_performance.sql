begin;

create table uni360_private.worker_attitude_penalty (
  work_order_id uuid not null references public.preventive_work_order(id) on delete cascade,
  worker_id uuid not null,
  reviewer_id uuid not null,
  reason text not null check (length(btrim(reason)) between 1 and 1000),
  recorded_at timestamptz not null default now(),
  primary key (work_order_id, worker_id)
);
create index worker_attitude_penalty_worker_date
  on uni360_private.worker_attitude_penalty (worker_id, recorded_at);
alter table uni360_private.worker_attitude_penalty enable row level security;
revoke all on uni360_private.worker_attitude_penalty from public, anon, authenticated;

create function uni360_private.staff_attendance_days(
  worker uuid, first_day date, last_day date
) returns table (work_day date, shift_start timestamptz, clock_in timestamptz, clock_out timestamptz, status text)
language sql stable set search_path = ''
as $$
  with scheduled as (
    select (v.shift_start at time zone 'Asia/Kuala_Lumpur')::date as day, min(v.shift_start) as starts
    from maintenance_api.worker_availability v
    where v.worker_id = worker
      and v.shift_start >= (greatest(first_day, date '2026-12-04')::timestamp at time zone 'Asia/Kuala_Lumpur')
      and v.shift_start < ((last_day + 1)::timestamp at time zone 'Asia/Kuala_Lumpur')
      and lower(btrim(v.availability_status)) = 'available'
      and lower(btrim(v.leave_status)) in ('none', 'rejected', 'approved')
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
      when s.starts + interval '2 hours' < now() then 'absent'
      when s.starts is not null and d.day < (now() at time zone 'Asia/Kuala_Lumpur')::date then 'absent'
    end
  from generate_series(0, last_day - first_day) offset_days(n)
  cross join lateral (select first_day + offset_days.n as day) d
  left join scheduled s on s.day = d.day
  left join uni360_private.staff_attendance a on a.staff_id = worker and a.work_day = d.day;
$$;
revoke all on function uni360_private.staff_attendance_days(uuid, date, date) from public, anon, authenticated;

do $migration$
declare
  target constant regprocedure :=
    'uni360_private.staff_campus_clock(text,double precision,double precision,double precision,timestamptz)'::regprocedure;
  original text := pg_get_functiondef(target);
  marker constant text := '    insert into uni360_private.staff_attendance(staff_id, work_day)';
begin
  if length(original) - length(replace(original, marker, '')) <> length(marker) then
    raise exception 'Expected one attendance insert in %.', target;
  end if;
  execute replace(original, marker, $guard$    if staff_role = 'worker' and exists (
      select 1 from uni360_private.staff_attendance_days(actor, today, today)
      where clock_in is null and shift_start + interval '2 hours' < now()
    ) then
      raise exception 'Clock-in closed two hours after your scheduled shift started.' using errcode = '23514';
    end if;
$guard$ || marker);
end;
$migration$;

create or replace function uni360_private.staff_attendance_overview(month_start date)
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'scheduled_days', count(*) filter (where shift_start is not null),
    'attended_days', count(*) filter (where shift_start is not null and status in ('present', 'leave')),
    'records', uni360_private.staff_attendance_month(month_start),
    'days', coalesce(jsonb_agg(jsonb_build_object(
      'work_day', work_day, 'clock_in', clock_in, 'clock_out', clock_out, 'status', status
    ) order by work_day), '[]'::jsonb)
  )
  from public.account a
  cross join lateral uni360_private.staff_attendance_days(a.user_id, month_start,
    least((month_start + interval '1 month')::date - 1, (now() at time zone 'Asia/Kuala_Lumpur')::date)) d
  where a.user_id = (select auth.uid()) and a.is_active
    and a.role in ('worker', 'administrator', 'super_administrator')
    and isfinite(month_start) and extract(day from month_start) = 1 and d.status is not null;
$$;

create function uni360_private.monthly_staff_score(worker uuid, month_start date)
returns jsonb
language sql stable set search_path = ''
as $$
  with bounds as (
    select month_start::timestamp at time zone 'Asia/Kuala_Lumpur' as opens,
      (month_start + interval '1 month') at time zone 'Asia/Kuala_Lumpur' as closes
  ), attendance as (
    select count(*) filter (where status = 'absent') as absences,
      count(*) filter (where status = 'present' and clock_in > shift_start
        and clock_in <= shift_start + interval '1 hour') as late_clock_ins
    from uni360_private.staff_attendance_days(worker, month_start,
      least((month_start + interval '1 month')::date - 1, (now() at time zone 'Asia/Kuala_Lumpur')::date))
  ), overdue as (
    select count(*) as jobs from (
      select o.due_at as deadline, o.submitted_at as submitted
      from public.preventive_work_order o cross join bounds b
      where o.worker_id = worker and o.cancelled_at is null
        and o.due_at >= b.opens and o.due_at < b.closes and o.due_at < now()
      union all
      select i.target_at, coalesce(proof.last_submission, i.resolved_at)
      from public.corrective_incident i cross join bounds b
      left join lateral (
        select max(e.occurred_at) last_submission from maintenance_api.corrective_event e
        where e.incident_id = i.id and e.actor_id = worker and e.event = 'Evidence submitted'
      ) proof on true
      where i.worker_id = worker and i.approved_at is not null and i.status not in ('dismissed', 'merged')
        and i.triage->>'demo_seed' is null and left(lower(i.title), 6) <> '[demo]'
        and i.target_at >= b.opens and i.target_at < b.closes and i.target_at < now()
    ) deadlines where submitted is null or submitted > deadline
  ), attitude as (
    select count(*) as penalties, coalesce(jsonb_agg(jsonb_build_object(
      'reason', p.reason, 'recorded_at', p.recorded_at, 'task', o.title
    ) order by p.recorded_at desc, p.work_order_id), '[]'::jsonb) as details
    from uni360_private.worker_attitude_penalty p cross join bounds b
    join public.preventive_work_order o on o.id = p.work_order_id
    where p.worker_id = worker and p.recorded_at >= b.opens and p.recorded_at < b.closes
  )
  select jsonb_build_object(
    'score', greatest(0, 100 - 5 * attendance.absences - 5 * overdue.jobs
      - 2 * attendance.late_clock_ins - 2 * attitude.penalties),
    'absences', attendance.absences, 'late', overdue.jobs,
    'late_clock_ins', attendance.late_clock_ins, 'attitude_penalties', attitude.penalties,
    'penalties', attitude.details
  ) from attendance cross join overdue cross join attitude;
$$;
revoke all on function uni360_private.monthly_staff_score(uuid, date) from public, anon, authenticated;

create or replace function uni360_private.staff_performance()
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(
    (uni360_private.monthly_staff_score(a.user_id, date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur')::date)
      - 'penalties') || jsonb_build_object('name', a.full_name, 'on_duty', uni360_private.staff_on_duty(a.user_id))
    order by a.full_name, a.user_id
  ), '[]'::jsonb)
  from public.account a
  where a.is_active and a.role in ('worker','administrator','super_administrator')
    and (a.user_id = (select auth.uid()) or (select public.can_manage_workforce()));
$$;

create function uni360_private.admin_worker_monthly_performance(target_worker uuid, month_start date)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if month_start is null or not isfinite(month_start) or extract(day from month_start) <> 1 then
    raise exception 'Choose the first day of a month.' using errcode = '23514';
  end if;
  return uni360_private.monthly_staff_score(target_worker, month_start);
end;
$$;

create function uni360_private.admin_penalize_work_submission(target_order uuid, reason text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  assigned_worker uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if reason is null or length(btrim(reason)) not between 1 and 1000 then
    raise exception 'Enter a penalty reason of 1 to 1,000 characters.' using errcode = '23514';
  end if;
  select o.worker_id into assigned_worker from public.preventive_work_order o
    where o.id = target_order and o.status = 'submitted' and o.cancelled_at is null for update;
  if assigned_worker is null then
    raise exception 'This task is no longer awaiting review.' using errcode = '23514';
  end if;
  insert into uni360_private.worker_attitude_penalty(work_order_id, worker_id, reviewer_id, reason)
  values (target_order, assigned_worker, auth.uid(), btrim(reason))
  on conflict do nothing;
  if not found then
    raise exception 'An attitude penalty has already been recorded for this worker and task.' using errcode = '23514';
  end if;
end;
$$;

create function public.admin_worker_monthly_performance(target_worker uuid, month_start date)
returns jsonb language sql stable set search_path = ''
as $$ select uni360_private.admin_worker_monthly_performance(target_worker, month_start); $$;
create function public.admin_penalize_work_submission(target_order uuid, reason text)
returns void language sql set search_path = ''
as $$ select uni360_private.admin_penalize_work_submission(target_order, reason); $$;

revoke all on function public.admin_worker_monthly_performance(uuid, date),
  uni360_private.admin_worker_monthly_performance(uuid, date), public.admin_penalize_work_submission(uuid, text),
  uni360_private.admin_penalize_work_submission(uuid, text) from public, anon, authenticated;
grant execute on function public.admin_worker_monthly_performance(uuid, date),
  uni360_private.admin_worker_monthly_performance(uuid, date), public.admin_penalize_work_submission(uuid, text),
  uni360_private.admin_penalize_work_submission(uuid, text) to authenticated;

notify pgrst, 'reload schema';
commit;
