begin;

-- Extend monthly_staff_score to return itemized deduction reasons so workers
-- can see exactly why points were deducted in their Monthly performance card.
create or replace function uni360_private.monthly_staff_score(worker uuid, month_start date)
returns jsonb
language sql stable set search_path = ''
as $$
  with bounds as (
    select
      month_start::timestamp at time zone 'Asia/Kuala_Lumpur' as opens,
      (month_start + interval '1 month') at time zone 'Asia/Kuala_Lumpur' as closes,
      least(
        (month_start + interval '1 month')::date - 1,
        (now() at time zone 'Asia/Kuala_Lumpur')::date
      ) as last_day
  ),
  att_days as (
    select d.work_day, d.shift_start, d.clock_in, d.status
    from bounds b
    cross join lateral uni360_private.staff_attendance_days(worker, month_start, b.last_day) d
  ),
  attendance as (
    select
      count(*) filter (where status = 'absent') as absences,
      count(*) filter (
        where status = 'present'
          and shift_start is not null
          and clock_in > shift_start
          and clock_in <= shift_start + interval '1 hour'
      ) as late_clock_ins
    from att_days
  ),
  overdue_rows as (
    select title, deadline from (
      select o.title, o.due_at as deadline, o.submitted_at as submitted
      from public.preventive_work_order o cross join bounds b
      where o.worker_id = worker and o.cancelled_at is null
        and o.due_at >= b.opens and o.due_at < b.closes and o.due_at < now()
      union all
      select i.title, i.target_at, coalesce(proof.last_submission, i.resolved_at)
      from public.corrective_incident i cross join bounds b
      left join lateral (
        select max(e.occurred_at) last_submission from maintenance_api.corrective_event e
        where e.incident_id = i.id and e.actor_id = worker and e.event = 'Evidence submitted'
      ) proof on true
      where i.worker_id = worker and i.approved_at is not null and i.status not in ('dismissed', 'merged')
        and i.triage->>'demo_seed' is null and left(lower(i.title), 6) <> '[demo]'
        and i.target_at >= b.opens and i.target_at < b.closes and i.target_at < now()
    ) deadlines
    where submitted is null or submitted > deadline
  ),
  overdue as (
    select count(*) as jobs from overdue_rows
  ),
  attitude_rows as (
    select p.work_order_id, p.reason, p.recorded_at, o.title as task
    from uni360_private.worker_attitude_penalty p cross join bounds b
    join public.preventive_work_order o on o.id = p.work_order_id
    where p.worker_id = worker and p.recorded_at >= b.opens and p.recorded_at < b.closes
  ),
  attitude as (
    select
      count(*) as penalties,
      coalesce(jsonb_agg(jsonb_build_object(
        'reason', reason, 'recorded_at', recorded_at, 'task', task
      ) order by recorded_at desc, work_order_id), '[]'::jsonb) as details
    from attitude_rows
  ),
  deduction_items as (
    select
      'absent'::text as kind,
      -5 as points,
      work_day as occurred_on,
      'Absent on ' || to_char(work_day, 'FMDD Mon') as label,
      null::text as detail
    from att_days
    where status = 'absent'

    union all

    select
      'late_clock_in'::text as kind,
      -2 as points,
      work_day as occurred_on,
      'Late clock-in on ' || to_char(work_day, 'FMDD Mon') as label,
      to_char(clock_in at time zone 'Asia/Kuala_Lumpur', 'FMHH12:MI AM') as detail
    from att_days
    where status = 'present'
      and shift_start is not null
      and clock_in > shift_start
      and clock_in <= shift_start + interval '1 hour'

    union all

    select
      'overdue'::text as kind,
      -5 as points,
      (deadline at time zone 'Asia/Kuala_Lumpur')::date as occurred_on,
      'Overdue task on ' || to_char(deadline at time zone 'Asia/Kuala_Lumpur', 'FMDD Mon') as label,
      title as detail
    from overdue_rows

    union all

    select
      'attitude'::text as kind,
      -2 as points,
      (recorded_at at time zone 'Asia/Kuala_Lumpur')::date as occurred_on,
      'Attitude penalty on ' || to_char(recorded_at at time zone 'Asia/Kuala_Lumpur', 'FMDD Mon') as label,
      task || ' · ' || reason as detail
    from attitude_rows
  ),
  deductions as (
    select coalesce(jsonb_agg(jsonb_build_object(
      'kind', kind,
      'points', points,
      'date', occurred_on,
      'label', label,
      'detail', detail
    ) order by occurred_on desc, kind, label), '[]'::jsonb) as items
    from deduction_items
  )
  select jsonb_build_object(
    'score', greatest(0, 100 - 5 * attendance.absences - 5 * overdue.jobs
      - 2 * attendance.late_clock_ins - 2 * attitude.penalties),
    'absences', attendance.absences,
    'late', overdue.jobs,
    'late_clock_ins', attendance.late_clock_ins,
    'attitude_penalties', attitude.penalties,
    'penalties', attitude.details,
    'deductions', deductions.items
  )
  from attendance cross join overdue cross join attitude cross join deductions;
$$;

revoke all on function uni360_private.monthly_staff_score(uuid, date) from public, anon, authenticated;

-- Include itemized deductions for the signed-in worker's own performance row
create or replace function uni360_private.staff_performance()
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(
    (case
      when a.user_id = (select auth.uid())
        then uni360_private.monthly_staff_score(a.user_id, date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur')::date) - 'penalties'
      else uni360_private.monthly_staff_score(a.user_id, date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur')::date) - 'penalties' - 'deductions'
    end) || jsonb_build_object('name', a.full_name, 'on_duty', uni360_private.staff_on_duty(a.user_id))
    order by a.full_name, a.user_id
  ), '[]'::jsonb)
  from public.account a
  where a.is_active and a.role in ('worker','administrator','super_administrator')
    and (a.user_id = (select auth.uid()) or (select public.can_manage_workforce()));
$$;

notify pgrst, 'reload schema';
commit;
