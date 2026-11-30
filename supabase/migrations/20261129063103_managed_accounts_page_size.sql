begin;

create or replace function uni360_private.list_managed_accounts(
  search_text text, page_number integer, active_filter boolean
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  page_size constant integer := 15;
  target_role public.account_role;
  term text := lower(left(btrim(coalesce(search_text, '')), 120));
  first_row integer := case when page_number between 0 and 10000 then page_number * page_size else 0 end;
begin
  select case a.role
    when 'super_administrator' then 'administrator'::public.account_role
    when 'administrator' then 'worker'::public.account_role
    end into target_role
  from public.account a where a.user_id = (select auth.uid()) and a.is_active;
  if target_role is null then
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

commit;
