begin;

create or replace function public.check_routine_schedule_duplicates(
  schedule_kind text,
  template_ids uuid[],
  first_date date,
  last_date date
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  titles text[];
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if coalesce(cardinality(template_ids), 0) = 0 or first_date is null or last_date is null then
    return '[]'::jsonb;
  end if;

  select array_agg(d.title) into titles
  from maintenance_api.preventive_task_definition d
  where d.id = any(template_ids) and d.is_active;

  if coalesce(cardinality(titles), 0) = 0 then
    return '[]'::jsonb;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id,
      'schedule_kind', r.schedule_kind,
      'template_titles', r.template_titles,
      'first_date', r.first_date,
      'last_date', r.last_date,
      'published_at', r.published_at,
      'published_count', r.published_count
    ) order by r.published_at desc, r.id desc)
    from uni360_private.routine_draft r
    where r.published_at is not null
      and r.first_date <= check_routine_schedule_duplicates.last_date
      and r.last_date >= check_routine_schedule_duplicates.first_date
      and r.template_titles && titles
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.check_routine_schedule_duplicates(text, uuid[], date, date) from public, anon, authenticated;
grant execute on function public.check_routine_schedule_duplicates(text, uuid[], date, date) to authenticated;

notify pgrst, 'reload schema';
commit;
