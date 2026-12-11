begin;

create table uni360_private.reporter_deletion_history (
  id bigint generated always as identity primary key,
  reporter_id uuid not null,
  reporter_name text not null,
  campus_id text not null,
  deleted_by uuid,
  deleted_by_name text,
  deleted_at timestamptz not null default clock_timestamp()
);
alter table uni360_private.reporter_deletion_history enable row level security;
revoke all on uni360_private.reporter_deletion_history from public, anon, authenticated;

create function uni360_private.record_reporter_deletion() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into uni360_private.reporter_deletion_history
    (reporter_id, reporter_name, campus_id, deleted_by, deleted_by_name)
  values (old.user_id, old.full_name, old.employee_id, auth.uid(),
    (select full_name from public.account where user_id = auth.uid()));
  return old;
end;
$$;
revoke all on function uni360_private.record_reporter_deletion() from public, anon, authenticated;

create trigger reporter_deletion_history before delete on public.account
  for each row when (old.role = 'reporter')
  execute function uni360_private.record_reporter_deletion();

create function public.admin_delete_reporter(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  perform public.delete_reporter_account(target);
end;
$$;

create function public.admin_reporter_deletion_history(page_offset integer)
returns table (
  reporter_name text, campus_id text, deleted_by_name text, deleted_at timestamptz
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return query select h.reporter_name, h.campus_id, h.deleted_by_name, h.deleted_at
    from uni360_private.reporter_deletion_history h order by h.id desc
    limit 21 offset greatest(0, page_offset);
end;
$$;

revoke all on function public.admin_delete_reporter(uuid),
  public.admin_reporter_deletion_history(integer) from public, anon, authenticated;
grant execute on function public.admin_delete_reporter(uuid),
  public.admin_reporter_deletion_history(integer) to authenticated;

commit;
