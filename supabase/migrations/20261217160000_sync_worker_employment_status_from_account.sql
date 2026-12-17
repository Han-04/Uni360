-- Keep worker_profile.employment_status automatically synced with public.account.is_active
-- so Workforce Management always reflects Account Management's Active / Inactive status.
begin;

-- 1. Backfill all existing worker profiles from account.is_active.
update public.worker_profile w
set employment_status = case when a.is_active then 'active' else 'inactive' end
from public.account a
where a.user_id = w.worker_id
  and a.role = 'worker'
  and w.employment_status is distinct from (case when a.is_active then 'active' else 'inactive' end);

-- 2. Trigger on public.account to keep worker_profile.employment_status synced on insert / status change.
create or replace function uni360_private.sync_worker_employment_status_from_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.role = 'worker' then
    update public.worker_profile
    set employment_status = case when new.is_active then 'active' else 'inactive' end
    where worker_id = new.user_id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_sync_worker_employment_status on public.account;
drop trigger if exists zz_sync_worker_employment_status on public.account;
create trigger zz_sync_worker_employment_status
after insert or update of is_active, role on public.account
for each row
execute function uni360_private.sync_worker_employment_status_from_account();

-- 3. Ensure workforce_directory directly reflects account.is_active.
create or replace function uni360_private.workforce_directory(
  search_text text, start_at integer, job_role_filter text
)
returns table (worker_id uuid, full_name text, employee_id text,
  job_role text, employment_status text, profile_photo_path text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  return query
    select
      w.worker_id,
      a.full_name,
      a.employee_id,
      w.job_role,
      case when a.is_active then 'active' else 'inactive' end as employment_status,
      a.profile_photo_path
    from public.worker_profile w
    join public.account a on a.user_id = w.worker_id
    where a.role = 'worker'
      and (job_role_filter is null or lower(btrim(w.job_role)) = lower(btrim(job_role_filter)))
      and (
        strpos(lower(a.full_name), lower(left(coalesce(search_text, ''), 120))) > 0 or
        strpos(lower(a.employee_id), lower(left(coalesce(search_text, ''), 120))) > 0
      )
    order by a.full_name, w.worker_id
    limit 26 offset greatest(coalesce(start_at, 0), 0);
end;
$$;

notify pgrst, 'reload schema';
commit;
