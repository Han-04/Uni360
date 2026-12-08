create function uni360_private.create_guard_account_with_roster(
  administrator_id uuid, guard_id uuid, employee_number text, guard_name text,
  guard_phone text, start_hour integer, workdays integer
) returns void language plpgsql security definer set search_path='' as $$
begin
  if not exists (
    select from public.account
    where user_id=administrator_id and role='administrator' and is_active
  ) then
    raise exception 'An active administrator account is required.' using errcode='42501';
  end if;
  if start_hour is null or start_hour not in (0,8,16)
    or workdays is null or workdays not between 1 and 127 then
    raise exception 'Choose a valid shift and one to five workdays.' using errcode='23514';
  end if;
  if bit_count(workdays::bit(7))>5 then
    raise exception 'A guard can work at most 35 hours per week.' using errcode='23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360,2);
  insert into public.account(user_id,employee_id,full_name,phone,role)
  values (guard_id,employee_number,guard_name,guard_phone,'worker');

  update public.worker_profile set job_role='Security Guard',employment_status='active'
  where worker_id=guard_id;

  insert into uni360_private.fixed_patrol_roster(worker_id,shift_hour,weekdays)
  values (guard_id,start_hour,workdays);
end;
$$;

create function public.create_guard_account_with_roster(
  administrator_id uuid, guard_id uuid, employee_number text, guard_name text,
  guard_phone text, start_hour integer, workdays integer
) returns void language sql security invoker set search_path='' as $$
  select uni360_private.create_guard_account_with_roster(
    administrator_id,guard_id,employee_number,guard_name,guard_phone,start_hour,workdays);
$$;

revoke all on function public.create_guard_account_with_roster(uuid,uuid,text,text,text,integer,integer),
  uni360_private.create_guard_account_with_roster(uuid,uuid,text,text,text,integer,integer)
  from public,anon,authenticated;
grant execute on function public.create_guard_account_with_roster(uuid,uuid,text,text,text,integer,integer),
  uni360_private.create_guard_account_with_roster(uuid,uuid,text,text,text,integer,integer)
  to service_role;
