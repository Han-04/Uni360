begin;

set local lock_timeout = '8s';

-- The backing table also stores worker skills, which still use their own expiry.
update uni360_data.maintenance_workforce
set expiry_date = null
where record_kind = 'worker_certification' and expiry_date is not null;

alter table uni360_data.maintenance_workforce
  add constraint worker_certification_no_expiry
  check (record_kind <> 'worker_certification' or expiry_date is null);

drop policy worker_certificate_storage_cleanup on storage.objects;
drop function maintenance_api.worker_certification(maintenance_api.worker_profile);
drop view maintenance_api.worker_certification;

create view maintenance_api.worker_certification with (security_invoker = true) as
  select certification_id, worker_id, certification_name, certification_no, verified, document_path, record_kind
  from uni360_data.maintenance_workforce
  where record_kind = 'worker_certification'
  with local check option;

alter view maintenance_api.worker_certification alter column certification_id set default gen_random_uuid();
alter view maintenance_api.worker_certification alter column verified set default false;
alter view maintenance_api.worker_certification alter column record_kind set default 'worker_certification';

revoke all on maintenance_api.worker_certification from public, anon, authenticated, service_role;
grant select, insert on maintenance_api.worker_certification to authenticated;
grant update (certification_name, certification_no, verified, document_path)
  on maintenance_api.worker_certification to authenticated;
grant select, insert, update, delete on maintenance_api.worker_certification to service_role;

create function maintenance_api.worker_certification(worker maintenance_api.worker_profile)
returns setof maintenance_api.worker_certification
language sql stable set search_path = '' as $$
  select c.* from maintenance_api.worker_certification c where c.worker_id = worker.worker_id;
$$;
revoke all on function maintenance_api.worker_certification(maintenance_api.worker_profile)
  from public, anon, authenticated, service_role;
grant execute on function maintenance_api.worker_certification(maintenance_api.worker_profile) to authenticated;

create policy worker_certificate_storage_cleanup on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'worker-certificates'
    and (select public.can_manage_workforce())
    and not exists (
      select 1 from maintenance_api.worker_certification certificate
      where certificate.document_path = storage.objects.name
    )
  );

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
    and lower(btrim(w.employment_status)) = 'active'
    and (i.required_role is not null or i.required_skill_id is not null)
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
    and exists (
      select 1 from maintenance_api.worker_availability v where v.worker_id = w.worker_id
        and lower(btrim(v.availability_status)) = 'available'
        and lower(btrim(v.leave_status)) in ('none','rejected')
        and v.shift_start <= now() and v.shift_end >= now() + interval '1 hour'
    )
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
  order by case when i.urgency in ('High','Critical') then not w.standby_status else w.standby_status end, 6, w.worker_id;
$function$;

notify pgrst, 'reload schema';

commit;
