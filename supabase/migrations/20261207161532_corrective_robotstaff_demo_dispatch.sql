-- Demo placeholders have no login. The dispatch exception is limited to these five records.
do $seed$
declare
  slot integer;
  employee_code text;
  robot_id uuid;
begin
  for slot in 1..5 loop
    employee_code := 'ROBOTSTAFF-' || lpad(slot::text, 2, '0');
    if exists (select 1 from public.account where employee_id = employee_code) then
      continue;
    end if;
    robot_id := gen_random_uuid();
    insert into auth.users (id, aud, role, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values (robot_id, 'authenticated', 'authenticated', '{}'::jsonb, '{}'::jsonb, now(), now());
    insert into public.account (user_id, employee_id, full_name, role)
    values (robot_id, employee_code, 'RobotStaff ' || lpad(slot::text, 2, '0'), 'worker');
    insert into public.worker_profile (worker_id, job_role, employment_status)
    values (robot_id, 'Facilities Maintenance Technician', 'demo')
    on conflict (worker_id) do update
      set job_role = excluded.job_role, employment_status = excluded.employment_status;
  end loop;
end;
$seed$;

CREATE OR REPLACE FUNCTION uni360_private.corrective_candidates(target uuid, ignore_scheduled_preventive boolean DEFAULT false)
 RETURNS TABLE(worker_id uuid, worker_name text, job_role text, same_zone boolean, standby boolean, workload integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select w.worker_id, a.full_name, w.job_role,
    false, w.standby_status,
    w.current_workload + (
      select count(*)::integer from public.preventive_work_order o where o.worker_id = w.worker_id
        and o.cancelled_at is null and o.status in ('assigned','in_progress')
        and o.scheduled_for < now() + interval '1 day' and o.due_at > now()
    )
  from public.corrective_incident i
  cross join public.worker_profile w join public.account a on a.user_id = w.worker_id
  where i.id = target and a.is_active and a.role = 'worker'
    and ((lower(btrim(w.employment_status)) = 'demo' and a.employee_id in ('ROBOTSTAFF-01','ROBOTSTAFF-02','ROBOTSTAFF-03','ROBOTSTAFF-04','ROBOTSTAFF-05')) and (i.required_role is null or lower(btrim(w.job_role)) = lower(btrim(i.required_role))) or (
      lower(btrim(w.employment_status)) = 'active'
    and (i.required_role is null or lower(btrim(w.job_role)) = lower(i.required_role))
    and (i.required_skill_id is null or exists (
      select 1 from maintenance_api.worker_skill ws join public.skill s using (skill_id)
      where ws.worker_id = w.worker_id and s.skill_id = i.required_skill_id
        and (not s.certification_required
          or (ws.verified and ws.certification_no is not null
            and (ws.expiry_date is null or ws.expiry_date >= (now() at time zone 'Asia/Kuala_Lumpur')::date))
          or exists (select 1 from maintenance_api.worker_certification certificate
            where certificate.worker_id = w.worker_id and certificate.verified
              and lower(btrim(certificate.certification_name)) = lower(btrim(s.skill_name))))
    ))
    and uni360_private.staff_on_duty(w.worker_id)
    ))
    and not exists (select 1 from maintenance_api.worker_leave_request r
      where r.worker_id = w.worker_id and r.status = 'approved'
        and (now() at time zone 'Asia/Kuala_Lumpur')::date between r.starts_on and r.ends_on)
    and not exists (
      select 1 from maintenance_api.worker_availability v where v.worker_id = w.worker_id
        and (lower(btrim(v.availability_status)) = 'unavailable' or lower(btrim(v.leave_status)) = 'approved')
        and v.shift_start < now() + interval '1 hour' and v.shift_end > now()
    )
    and not exists (
      select 1 from public.corrective_incident other where other.worker_id = w.worker_id and other.id <> i.id
        and other.status in ('assigned','acknowledged','checked_in','in_progress','rework')
    )
    and not exists (
      select 1 from public.preventive_work_order o where o.worker_id = w.worker_id and o.cancelled_at is null
        and (o.status = 'in_progress' or (not ignore_scheduled_preventive and o.status = 'assigned'
          and o.scheduled_for < now() + interval '1 hour' and o.due_at > now()))
    )
  order by (lower(btrim(w.employment_status)) = 'demo' and a.employee_id in ('ROBOTSTAFF-01','ROBOTSTAFF-02','ROBOTSTAFF-03','ROBOTSTAFF-04','ROBOTSTAFF-05')), case when i.urgency in ('High','Critical') then not w.standby_status else w.standby_status end, 6, w.worker_id;
$function$;
