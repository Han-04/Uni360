-- Allow active administrators to edit and delete preventive task categories.
begin;

grant update, delete on maintenance_api.preventive_task_category to authenticated;

drop policy if exists task_category_update on maintenance_api.preventive_task_category;
create policy task_category_update on maintenance_api.preventive_task_category
  for update to authenticated
  using (public.can_manage_workforce())
  with check (public.can_manage_workforce());

drop policy if exists task_category_delete on maintenance_api.preventive_task_category;
create policy task_category_delete on maintenance_api.preventive_task_category
  for delete to authenticated
  using (public.can_manage_workforce());

create or replace function public.update_preventive_task_category(
  old_name text,
  new_name text,
  checklist text[]
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cleaned_old text := btrim(coalesce(old_name, ''));
  cleaned_new text := btrim(coalesce(new_name, ''));
  target_id uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if cleaned_old = '' or length(cleaned_new) < 1 or length(cleaned_new) > 120 then
    raise exception 'Enter a valid category name.' using errcode = '23514';
  end if;

  select id into target_id
  from maintenance_api.preventive_task_category
  where lower(btrim(name)) = lower(cleaned_old)
  limit 1;

  if target_id is null then
    raise exception 'Category not found.' using errcode = '23514';
  end if;

  if lower(cleaned_new) <> lower(cleaned_old) and exists (
    select 1 from maintenance_api.preventive_task_category
    where lower(btrim(name)) = lower(cleaned_new) and id <> target_id
  ) then
    raise exception 'A task category with this name already exists.' using errcode = '23505';
  end if;

  update maintenance_api.preventive_task_category
  set name = cleaned_new,
      default_checklist = coalesce(checklist, array[]::text[])
  where id = target_id;

  if cleaned_new <> cleaned_old then
    update maintenance_api.preventive_task_definition
    set category = cleaned_new
    where lower(btrim(category)) = lower(cleaned_old);
  end if;
end;
$$;

create or replace function public.delete_preventive_task_category(
  target_name text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cleaned text := btrim(coalesce(target_name, ''));
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if cleaned = '' then
    raise exception 'Choose a category to remove.' using errcode = '23514';
  end if;
  if exists (
    select 1 from maintenance_api.preventive_task_definition
    where is_active and lower(btrim(category)) = lower(cleaned)
  ) then
    raise exception 'This category is used by existing task templates and cannot be removed.' using errcode = '23514';
  end if;

  delete from maintenance_api.preventive_task_category
  where lower(btrim(name)) = lower(cleaned);
end;
$$;

revoke all on function
  public.update_preventive_task_category(text, text, text[]),
  public.delete_preventive_task_category(text)
  from public, anon, authenticated;

grant execute on function
  public.update_preventive_task_category(text, text, text[]),
  public.delete_preventive_task_category(text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
