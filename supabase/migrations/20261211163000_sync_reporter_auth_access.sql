begin;

create table uni360_private.reporter_auth_suspension (
  user_id uuid primary key references auth.users(id) on delete cascade,
  prior_ban_until timestamptz
);
alter table uni360_private.reporter_auth_suspension enable row level security;
revoke all on uni360_private.reporter_auth_suspension from public, anon, authenticated;

create function uni360_private.sync_reporter_auth_access() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  suspension_until constant timestamptz := '9999-12-31 00:00:00+00';
begin
  if not new.is_active then
    perform 1 from auth.users where id = new.user_id for update;
    insert into uni360_private.reporter_auth_suspension(user_id, prior_ban_until)
      select id, banned_until from auth.users where id = new.user_id
      on conflict (user_id) do nothing;
    update auth.users set banned_until = suspension_until
      where id = new.user_id and (banned_until is null or banned_until < suspension_until);
    delete from auth.refresh_tokens where user_id = new.user_id::text;
    delete from auth.sessions where user_id = new.user_id;
  else
    update auth.users u set banned_until = s.prior_ban_until
      from uni360_private.reporter_auth_suspension s
      where u.id = new.user_id and s.user_id = u.id and u.banned_until = suspension_until;
    delete from uni360_private.reporter_auth_suspension where user_id = new.user_id;
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.sync_reporter_auth_access() from public, anon, authenticated;

create trigger sync_reporter_auth_access after insert or update of is_active on public.account
  for each row when (new.role = 'reporter')
  execute function uni360_private.sync_reporter_auth_access();

-- Synchronize reporters disabled before this migration.
update public.account set is_active = false where role = 'reporter' and not is_active;

commit;
