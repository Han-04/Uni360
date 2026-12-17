-- Allow super administrators to list and manage both administrator and worker accounts,
-- while regular administrators remain restricted to worker accounts only.
begin;

drop function if exists public.list_managed_accounts(text, integer, boolean);
drop function if exists uni360_private.list_managed_accounts(text, integer, boolean);

create or replace function uni360_private.list_managed_accounts(
  search_text text,
  page_number integer,
  active_filter boolean,
  role_filter text default null
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  page_size constant integer := 15;
  actor_role public.account_role;
  target_role public.account_role;
  requested text := lower(nullif(btrim(coalesce(role_filter, '')), ''));
  term text := lower(left(btrim(coalesce(search_text, '')), 120));
  first_row integer := case when page_number between 0 and 10000 then page_number * page_size else 0 end;
begin
  select a.role into actor_role
  from public.account a
  where a.user_id = (select auth.uid()) and a.is_active;

  if actor_role = 'super_administrator' then
    if requested = 'worker' then
      target_role := 'worker';
    elsif requested is null or requested = 'administrator' then
      target_role := 'administrator';
    else
      raise exception 'Invalid account role filter.' using errcode = '22023';
    end if;
  elsif actor_role = 'administrator' then
    if requested is not null and requested <> 'worker' then
      raise exception 'Only super administrators can manage administrator accounts.' using errcode = '42501';
    end if;
    target_role := 'worker';
  else
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  return (
    with page as (
      select a.user_id, a.employee_id, a.full_name, a.phone, a.is_active,
        case when target_role = 'worker' then a.profile_photo_path end as profile_photo_path
      from public.account a
      where a.role = target_role and (active_filter is null or a.is_active = active_filter)
        and (strpos(lower(a.full_name), term) > 0 or strpos(lower(a.employee_id), term) > 0)
      order by a.full_name, a.user_id
      offset first_row limit (page_size + 1)
    )
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(to_jsonb(p) order by p.full_name, p.user_id)
        from (select * from page order by full_name, user_id limit page_size) p), '[]'::jsonb),
      'hasNext', (select count(*) > page_size from page)
    )
  );
end;
$$;

create or replace function public.list_managed_accounts(
  search_text text,
  page_number integer,
  active_filter boolean,
  role_filter text default null
)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select uni360_private.list_managed_accounts(search_text, page_number, active_filter, role_filter);
$$;

revoke all on function
  uni360_private.list_managed_accounts(text, integer, boolean, text),
  public.list_managed_accounts(text, integer, boolean, text)
  from public, anon, authenticated;
grant execute on function
  uni360_private.list_managed_accounts(text, integer, boolean, text),
  public.list_managed_accounts(text, integer, boolean, text)
  to authenticated;

-- Allow super administrators as well as administrators to create security guard accounts with a roster.
create or replace function uni360_private.create_guard_account_with_roster(
  administrator_id uuid, guard_id uuid, employee_number text, guard_name text,
  guard_phone text, start_hour integer, workdays integer
) returns void language plpgsql security definer set search_path='' as $$
begin
  if not exists (
    select from public.account
    where user_id=administrator_id and role in ('administrator', 'super_administrator') and is_active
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

commit;
