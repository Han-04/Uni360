begin;

alter table uni360_private.reporter_deletion_history
  add column previous_active boolean,
  add column restored_at timestamptz,
  add column restored_by_name text;

create unique index reporter_one_pending_removal
on uni360_private.reporter_deletion_history (reporter_id)
where previous_active is not null and restored_at is null;

create or replace function public.delete_reporter_account(target uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  reporter public.account%rowtype;
begin
  select * into reporter from public.account where user_id = target and role = 'reporter' for update;
  if not found then raise exception 'Reporter account not found.'; end if;
  insert into uni360_private.reporter_deletion_history
    (reporter_id, reporter_name, campus_id, previous_active, deleted_by, deleted_by_name)
  values (target, reporter.full_name, reporter.employee_id, reporter.is_active, auth.uid(),
    (select full_name from public.account where user_id = auth.uid()))
  on conflict (reporter_id) where previous_active is not null and restored_at is null do nothing;
  update public.account set is_active = false where user_id = target and is_active;
end;
$$;

create or replace function public.list_reporter_accounts(
  search_text text, page_number integer, active_filter boolean, sort_order text
) returns jsonb
language sql stable security definer set search_path = '' as $$
  with page as (
    select a.user_id, a.employee_id, a.full_name, a.phone, a.is_active, a.created_at, u.email
    from public.account a join auth.users u on u.id = a.user_id
    where a.role = 'reporter'
      and not exists (select 1 from uni360_private.reporter_deletion_history h
        where h.reporter_id = a.user_id and h.previous_active is not null and h.restored_at is null)
      and (active_filter is null or a.is_active = active_filter)
      and (coalesce(search_text, '') = '' or
        strpos(lower(a.full_name), lower(search_text)) > 0 or
        strpos(lower(a.employee_id), lower(search_text)) > 0 or
        strpos(lower(u.email), lower(search_text)) > 0)
    order by
      case when sort_order = 'name_desc' then lower(a.full_name) end desc,
      case when sort_order = 'oldest' then a.created_at end,
      case when sort_order = 'newest' then a.created_at end desc,
      lower(a.full_name), a.user_id
    limit 21 offset (greatest(0, least(page_number, 10000)) * 20)
  ), numbered as (
    select page.*, row_number() over (
      order by
        case when sort_order = 'name_desc' then lower(full_name) end desc,
        case when sort_order = 'oldest' then created_at end,
        case when sort_order = 'newest' then created_at end desc,
        lower(full_name), user_id
    ) as position
    from page
  )
  select jsonb_build_object(
    'rows', coalesce(jsonb_agg(to_jsonb(n) - 'position' order by position)
      filter (where position <= 20), '[]'::jsonb),
    'hasNext', count(*) > 20
  ) from numbered n;
$$;

create function uni360_private.reject_activation_of_removed_reporter() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.is_active and exists (
    select 1 from uni360_private.reporter_deletion_history h
    where h.reporter_id = new.user_id and h.previous_active is not null and h.restored_at is null
  ) then
    raise exception 'Restore this reporter from History first.';
  end if;
  return new;
end;
$$;
revoke all on function uni360_private.reject_activation_of_removed_reporter() from public, anon, authenticated;
create trigger reporter_restore_before_activation before update of is_active on public.account
  for each row when (new.role = 'reporter')
  execute function uni360_private.reject_activation_of_removed_reporter();

create function public.admin_restore_reporter(removal_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare
  entry uni360_private.reporter_deletion_history%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  select * into entry from uni360_private.reporter_deletion_history where id = removal_id;
  if not found or entry.previous_active is null then
    raise exception 'This reporter account cannot be restored.';
  end if;
  if entry.restored_at is not null then return; end if;
  perform 1 from public.account where user_id = entry.reporter_id and role = 'reporter' for update;
  if not found then raise exception 'This reporter account cannot be restored.'; end if;
  update uni360_private.reporter_deletion_history set restored_at = clock_timestamp(),
    restored_by_name = (select full_name from public.account where user_id = auth.uid())
    where id = removal_id and restored_at is null;
  if not found then return; end if;
  update public.account set is_active = entry.previous_active where user_id = entry.reporter_id;
end;
$$;

create function public.admin_reporter_history(
  page_offset integer, search_text text, sort_order text, status_filter text
)
returns table (
  id bigint, reporter_name text, campus_id text, deleted_by_name text, deleted_at timestamptz,
  restored_at timestamptz, restored_by_name text, can_restore boolean
)
language plpgsql stable security definer set search_path = '' as $$
declare
  phrase text := lower(btrim(left(coalesce(search_text, ''), 120)));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  return query
    select h.id, h.reporter_name, h.campus_id, h.deleted_by_name, h.deleted_at,
      h.restored_at, h.restored_by_name, h.previous_active is not null and h.restored_at is null
    from uni360_private.reporter_deletion_history h
    where (phrase = '' or strpos(lower(h.reporter_name), phrase) > 0
      or strpos(lower(h.campus_id), phrase) > 0
      or strpos(lower(coalesce(h.deleted_by_name, '')), phrase) > 0)
      and case status_filter
        when 'removed' then h.restored_at is null
        when 'restored' then h.restored_at is not null
        else true
      end
    order by case when sort_order = 'oldest' then h.id end asc, h.id desc
    limit 21 offset greatest(0, page_offset);
end;
$$;
revoke all on function public.admin_restore_reporter(bigint),
  public.admin_reporter_history(integer,text,text,text) from public, anon, authenticated;
grant execute on function public.admin_restore_reporter(bigint),
  public.admin_reporter_history(integer,text,text,text) to authenticated;

commit;
