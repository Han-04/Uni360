-- Allow active administrators (for workers) and super administrators (for workers & administrators)
-- to activate or deactivate managed accounts directly via RPC without requiring an Edge Function redeploy.
begin;

create or replace function public.set_managed_account_active(
  target_user uuid,
  target_role text,
  next_active boolean
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text;
  actor_active boolean;
  normalized_role text := lower(btrim(coalesce(target_role, '')));
  updated_id uuid;
begin
  select a.role::text, a.is_active
  into actor_role, actor_active
  from public.account a
  where a.user_id = auth.uid();

  if not coalesce(actor_active, false)
     or actor_role not in ('administrator', 'super_administrator') then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  if normalized_role not in ('worker', 'administrator') then
    raise exception 'Invalid target role.' using errcode = '23514';
  end if;

  if normalized_role = 'administrator' and actor_role <> 'super_administrator' then
    raise exception 'Only super administrators can manage administrator accounts.' using errcode = '42501';
  end if;

  update public.account
  set is_active = coalesce(next_active, false)
  where user_id = target_user
    and role::text = normalized_role
  returning user_id into updated_id;

  if updated_id is null then
    raise exception 'Account not found in your scope.' using errcode = '23514';
  end if;
end;
$$;

revoke all on function public.set_managed_account_active(uuid, text, boolean)
  from public, anon, authenticated;
grant execute on function public.set_managed_account_active(uuid, text, boolean)
  to authenticated;

notify pgrst, 'reload schema';
commit;
