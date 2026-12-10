begin;

create or replace function uni360_private.save_corrective_voice(target uuid, payload jsonb) returns void
language plpgsql set search_path = '' as $$
declare path text := payload->>'voice_path';
begin
  if path is null then return; end if;
  if not exists (
    select 1 from storage.objects where bucket_id = 'corrective-evidence'
      and name = path and owner_id = auth.uid()::text
      and path ~ ('^' || auth.uid() || '/' || target || '/report/[0-9a-f-]{36}\.(webm|m4a)$')
  ) then raise exception 'Voice recording could not be verified.'; end if;
  update public.corrective_incident set voice_path = path
    where id = target and reporter_id = auth.uid();
end;
$$;

revoke all on function public.corrective_voice_transcript(uuid) from authenticated, anon, public;

create function uni360_private.corrective_admin_review_request(target uuid, command text, payload jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.corrective_incident%rowtype;
  note text := btrim(coalesce(payload->>'note',''));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if command in ('request_information','inspect','external') then
    raise exception 'This review action is no longer available.';
  end if;
  if command not in ('review_escalation_resume','review_escalation_reassign','decline_assistance') then
    return uni360_private.corrective_review_action(target, command, payload);
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  select * into item from public.corrective_incident where id = target for update;
  if not found or item.worker_id is null or item.archived_at is not null then
    raise exception 'This request is no longer available.';
  end if;
  if char_length(note) not between 3 and 2000 then
    raise exception 'Enter a short reason for the decision.';
  end if;
  if command = 'decline_assistance' then
    if item.assistance_requested_at is null then raise exception 'No assistance request is pending.'; end if;
    update public.corrective_incident set assistance_requested_at = null, updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Assistance declined', note);
    return item.status;
  end if;
  if item.status <> 'escalated' then raise exception 'This repair is no longer awaiting escalation review.'; end if;
  if command = 'review_escalation_resume' then
    if not exists (select 1 from uni360_private.corrective_candidates(target) c where c.worker_id = item.worker_id) then
      raise exception 'The current worker is unavailable. Return this repair to dispatch.';
    end if;
    update public.corrective_incident set status = 'in_progress', due_at = now() + interval '1 hour',
      updated_at = now() where id = target;
    perform uni360_private.corrective_log(target, 'Escalation reviewed — repair resumed', note);
    return 'in_progress';
  end if;
  update public.corrective_incident set worker_id = null, worker_name = null, attempt = item.attempt + 1,
    status = 'approved', updated_at = now() where id = target;
  perform uni360_private.corrective_log(target, 'Escalation reviewed — returned to dispatch', note);
  return 'approved';
end;
$$;
revoke all on function uni360_private.corrective_admin_review_request(uuid,text,jsonb) from public, anon;
grant execute on function uni360_private.corrective_admin_review_request(uuid,text,jsonb) to authenticated;
create or replace function public.corrective_admin(target uuid, command text, payload jsonb)
returns text language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_admin_review_request(target, command, payload);
$$;

commit;
