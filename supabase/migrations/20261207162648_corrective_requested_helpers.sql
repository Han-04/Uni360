alter table public.corrective_incident
  add column assistance_requested_at timestamptz,
  add column helper_ids uuid[] not null default '{}',
  add column helper_names text[] not null default '{}',
  add constraint corrective_helper_limit check (
    cardinality(helper_ids) <= 5 and cardinality(helper_ids) = cardinality(helper_names)
    and (worker_id is null or not (worker_id = any(helper_ids)))
  );

CREATE OR REPLACE FUNCTION uni360_private.corrective_access(target uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select uni360_private.corrective_active() and exists (
    select 1 from public.corrective_incident i where i.id = target and (
      i.worker_id = auth.uid() or i.reporter_id = auth.uid()
      or auth.uid() = any(i.helper_ids)
      or (select public.can_manage_workforce())
    )
  );
$function$;

create function uni360_private.corrective_assistance(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  item public.corrective_incident%rowtype;
  selected uuid[];
  names text[];
  result text;
begin
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or item.worker_id is null or item.archived_at is not null
      or item.withdrawn_at is not null
      or item.status not in ('assigned','acknowledged','checked_in','in_progress','rework') then
    raise exception 'This incident has no active worker assignment.';
  end if;

  if command = 'request_help' then
    if item.worker_id is distinct from auth.uid() or not uni360_private.corrective_active() then
      raise exception 'Only the assigned worker can request helpers.' using errcode = '42501';
    end if;
    if item.assistance_requested_at is not null then
      raise exception 'An assistance request is already pending.';
    end if;
    if cardinality(item.helper_ids) >= 5 then
      raise exception 'This incident already has five helpers.';
    end if;
    result := uni360_private.corrective_worker(target, command, payload);
    update public.corrective_incident set assistance_requested_at = now() where id = target;
    return result;
  end if;
  if command <> 'assign_helpers' or not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if item.assistance_requested_at is null
      or item.assistance_requested_at is distinct from (payload->>'requested_at')::timestamptz then
    raise exception 'Refresh the incident to view the current assistance request.';
  end if;
  if jsonb_typeof(payload->'worker_ids') is distinct from 'array' then
    raise exception 'Select workers to assist.';
  end if;
  select array_agg(value::uuid order by ordinal) into selected
    from jsonb_array_elements_text(payload->'worker_ids') with ordinality as entry(value, ordinal);
  if coalesce(cardinality(selected), 0) not between 1 and 5 - cardinality(item.helper_ids)
      or cardinality(selected) <> (select count(distinct id) from unnest(selected) id)
      or item.worker_id = any(selected) or item.helper_ids && selected then
    raise exception 'Select distinct workers who are not already assigned to this incident.';
  end if;
  select array_agg(c.worker_name order by chosen.ordinal) into names
    from unnest(selected) with ordinality chosen(id, ordinal)
    join uni360_private.corrective_candidates(target) c on c.worker_id = chosen.id;
  if coalesce(cardinality(names), 0) <> cardinality(selected) then
    raise exception 'A selected worker is no longer available. Refresh and choose again.';
  end if;

  update public.corrective_incident
    set helper_ids = item.helper_ids || selected, helper_names = item.helper_names || names,
        assistance_requested_at = null, updated_at = now()
    where id = target;
  perform uni360_private.corrective_log(target, 'Helpers assigned', array_to_string(names, ', '));
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
    select worker_id, target, 'Assigned to assist', item.title
    from unnest(array_append(selected, item.worker_id)) worker_id;
  return item.status;
end;
$$;
revoke all on function uni360_private.corrective_assistance(uuid,text,jsonb) from public, anon;

CREATE OR REPLACE FUNCTION uni360_private.corrective_review_action(target uuid, command text, payload jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result text;
begin
  if not public.can_manage_workforce() then raise exception 'Administrator access required.' using errcode = '42501'; end if;
  if command = 'assign_helpers' then
    return uni360_private.corrective_assistance(target, command, payload);
  end if;
  if command in ('assign','dispatch') then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    if not exists (select 1 from public.corrective_incident where id = target
      and worker_id is null and status in ('approved','escalated','external')
      and archived_at is null and withdrawn_at is null for update) then
      raise exception 'Only approved, unassigned incidents can be dispatched.';
    end if;
  end if;
  if command = 'fake' then
    perform pg_catalog.pg_advisory_xact_lock(360, 2);
    if not exists (select 1 from public.corrective_incident where id = target
      and status in ('reported','needs_info','inspection') for update) then
      raise exception 'Only a report awaiting review can be marked fake.';
    end if;
    result := uni360_private.corrective_admin(target, 'dismiss', payload);
    update public.corrective_incident set fake_report_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Marked fake by administrator', payload->>'note');
    return result;
  end if;
  return uni360_private.corrective_admin(target, command, payload);
end;
$function$;

create or replace function public.corrective_worker(target uuid, command text, payload jsonb)
returns text language sql security invoker set search_path = '' as $$
  select case when command = 'request_help' then
    uni360_private.corrective_assistance(target, command, payload)
  else uni360_private.corrective_worker_action(target, command, payload) end;
$$;
grant execute on function uni360_private.corrective_assistance(uuid,text,jsonb) to authenticated;

create function uni360_private.corrective_reset_helpers() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.worker_id is distinct from old.worker_id then
    new.assistance_requested_at := null;
    new.helper_ids := '{}';
    new.helper_names := '{}';
  elsif new.status not in ('assigned','acknowledged','checked_in','in_progress','rework') then
    new.assistance_requested_at := null;
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.corrective_reset_helpers() from public, anon, authenticated;
create trigger corrective_reset_helpers before update of worker_id, status on public.corrective_incident
for each row execute function uni360_private.corrective_reset_helpers();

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
      select 1 from public.corrective_incident other where (other.worker_id = w.worker_id or w.worker_id = any(other.helper_ids)) and other.id <> i.id
        and other.status in ('assigned','acknowledged','checked_in','in_progress','rework')
    )
    and not exists (
      select 1 from public.preventive_work_order o where o.worker_id = w.worker_id and o.cancelled_at is null
        and (o.status = 'in_progress' or (not ignore_scheduled_preventive and o.status = 'assigned'
          and o.scheduled_for < now() + interval '1 hour' and o.due_at > now()))
    )
  order by (lower(btrim(w.employment_status)) = 'demo' and a.employee_id in ('ROBOTSTAFF-01','ROBOTSTAFF-02','ROBOTSTAFF-03','ROBOTSTAFF-04','ROBOTSTAFF-05')), case when i.urgency in ('High','Critical') then not w.standby_status else w.standby_status end, 6, w.worker_id;
$function$;
