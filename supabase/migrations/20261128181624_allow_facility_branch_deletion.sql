begin;

grant delete on public.preventive_facility to authenticated;

create policy facility_delete on public.preventive_facility
  for delete to authenticated using (
    parent_id is not null
    and uni360_private.preventive_manage_zone(uni360_private.facility_access_zone(id))
  );

create function public.delete_preventive_facility_branch(
  target_facility uuid, expected_facilities uuid[]
) returns integer
language plpgsql security invoker set search_path = '' as $$
declare
  branch_ids uuid[];
  deleted_count integer;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator is required.' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 1);

  with recursive branch(id) as (
    select id from public.preventive_facility
    where id = target_facility and parent_id is not null
      and facility_type in ('floor', 'room', 'asset')
    union
    select child.id from public.preventive_facility child
    join branch on child.parent_id = branch.id
  )
  select array_agg(id order by id) into branch_ids from branch;

  if branch_ids is null or branch_ids is distinct from array(
    select distinct id from unnest(expected_facilities) as reviewed(id) order by id
  ) then
    raise exception 'This location has changed or is unavailable. Refresh Facilities and try again.'
      using errcode = '22023';
  end if;

  delete from public.preventive_facility where id = any(branch_ids);
  get diagnostics deleted_count = row_count;

  if deleted_count <> cardinality(branch_ids) then
    raise exception 'Administrator access is required for every location in this selection.'
      using errcode = '42501';
  end if;
  return deleted_count;
exception when foreign_key_violation then
  raise exception 'A location in this selection is linked to schedules, work history or another facility record.'
    using errcode = '23503';
end;
$$;

revoke all on function public.delete_preventive_facility_branch(uuid, uuid[]) from public, anon;
grant execute on function public.delete_preventive_facility_branch(uuid, uuid[]) to authenticated;

notify pgrst, 'reload schema';

commit;
