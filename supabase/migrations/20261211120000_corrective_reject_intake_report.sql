begin;

create function uni360_private.corrective_reject_intake_report(target uuid, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  item public.corrective_incident%rowtype;
  reason text := btrim(coalesce(payload->>'note', ''));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if char_length(reason) not between 3 and 2000 then
    raise exception 'Enter a short reason for rejecting the report.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or item.status not in ('reported', 'needs_info', 'inspection')
      or item.withdrawn_at is not null or item.archived_at is not null then
    raise exception 'Only a report awaiting review can be rejected.';
  end if;

  update public.corrective_incident
    set status = 'rejected', worker_id = null, worker_name = null,
        due_at = null, updated_at = now()
    where id = target;
  perform uni360_private.corrective_log(target, 'Report rejected', reason);
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
    select i.reporter_id, i.id, 'Report rejected', i.title
    from public.corrective_incident i
    join public.account a on a.user_id = i.reporter_id and a.is_active
    where i.id = target or i.merged_into = target;
  return 'rejected';
end;
$$;

revoke all on function uni360_private.corrective_reject_intake_report(uuid,jsonb) from public, anon;
grant execute on function uni360_private.corrective_reject_intake_report(uuid,jsonb) to authenticated;

create or replace function public.corrective_admin(target uuid, command text, payload jsonb)
returns text language sql security invoker set search_path = '' as $$
  select case when command = 'reject_report'
    then uni360_private.corrective_reject_intake_report(target, payload)
    else uni360_private.corrective_admin_review_request(target, command, payload)
  end;
$$;

commit;
