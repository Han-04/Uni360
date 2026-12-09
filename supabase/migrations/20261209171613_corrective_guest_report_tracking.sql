begin;

create table uni360_private.corrective_guest_contact (
  incident_id uuid primary key references public.corrective_incident(id) on delete cascade,
  campus_email text not null
);
alter table uni360_private.corrective_guest_contact enable row level security;
revoke all on uni360_private.corrective_guest_contact from public, anon, authenticated;
create index corrective_guest_contact_email_idx
  on uni360_private.corrective_guest_contact (campus_email);

create or replace function public.corrective_submit_public_report(payload jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  receipt bigint;
  incident public.corrective_incident%rowtype;
  email text := lower(btrim(payload->>'email'));
begin
  if email is null or length(email) > 254
      or email !~ '^[^@[:space:]]+@(student[.])?tarc[.]edu[.]my$' then
    raise exception 'A TAR UMT email address is needed to track your report.';
  end if;
  receipt := uni360_private.corrective_public_report(payload);
  select * into strict incident from public.corrective_incident where reference = receipt;
  insert into uni360_private.corrective_guest_contact(incident_id, campus_email)
    values (incident.id, email) on conflict (incident_id) do nothing;
  if not exists (select 1 from uni360_private.corrective_guest_contact
    where incident_id = incident.id and campus_email = email) then
    raise exception 'This report was saved with a different email address.';
  end if;
  return jsonb_build_object(
    'reference', incident.reference, 'estimate', incident.triage->>'priority',
    'category', incident.category, 'linked', incident.merged_into is not null
  );
end;
$$;

create function uni360_private.corrective_claim_guest_reports()
returns void language sql security definer set search_path = '' as $$
  with verified as (
    select a.user_id, a.full_name, lower(u.email) as email
    from auth.users u join public.account a on a.user_id = u.id
    where u.id = auth.uid() and a.is_active and u.email_confirmed_at is not null
      and lower(u.email) ~ '^[^@[:space:]]+@(student[.])?tarc[.]edu[.]my$'
  ), claimed as (
    update public.corrective_incident i set reporter_id = v.user_id, reporter_name = v.full_name
    from verified v, uni360_private.corrective_guest_contact g
    where i.id = g.incident_id and i.reporter_id is null and g.campus_email = v.email
    returning i.id
  )
  delete from uni360_private.corrective_guest_contact g using claimed
    where g.incident_id = claimed.id;
$$;
create function public.corrective_claim_guest_reports()
returns void language sql security invoker set search_path = '' as $$
  select uni360_private.corrective_claim_guest_reports();
$$;
revoke all on function uni360_private.corrective_claim_guest_reports(),
  public.corrective_claim_guest_reports() from public, anon;
grant execute on function uni360_private.corrective_claim_guest_reports(),
  public.corrective_claim_guest_reports() to authenticated;
notify pgrst, 'reload schema';
commit;
