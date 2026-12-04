create function public.corrective_submit_public_report(payload jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  receipt bigint;
  incident public.corrective_incident%rowtype;
begin
  receipt := uni360_private.corrective_public_report(payload);
  select * into strict incident from public.corrective_incident where reference = receipt;
  return jsonb_build_object(
    'reference', incident.reference, 'estimate', incident.triage->>'priority',
    'category', incident.triage->>'category', 'linked', incident.merged_into is not null
  );
end;
$$;
revoke all on function public.corrective_submit_public_report(jsonb),
  public.corrective_public_report(jsonb) from public, anon, authenticated;
grant execute on function public.corrective_submit_public_report(jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
