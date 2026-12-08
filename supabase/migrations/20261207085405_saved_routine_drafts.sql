create table uni360_private.routine_draft (
  id uuid primary key default gen_random_uuid(),
  schedule_kind text not null check (schedule_kind in ('campus_cleaning','weekly','monthly','patrol')),
  template_titles text[] not null check (cardinality(template_titles)>0),
  first_date date not null,
  last_date date not null,
  generated_at timestamptz not null default now(),
  published_at timestamptz,
  published_count integer,
  payload jsonb not null check (jsonb_typeof(payload)='object'),
  check (isfinite(first_date) and isfinite(last_date) and last_date-first_date between 0 and 30)
);

create index routine_draft_generated_idx on uni360_private.routine_draft(generated_at desc,id desc);
alter table uni360_private.routine_draft enable row level security;
create policy routine_draft_admin_read on uni360_private.routine_draft for select to authenticated
  using ((select public.can_manage_workforce()));
create policy routine_draft_admin_insert on uni360_private.routine_draft for insert to authenticated
  with check ((select public.can_manage_workforce()) and published_at is null and published_count is null);
revoke all on uni360_private.routine_draft from public,anon,authenticated;
grant select,insert on uni360_private.routine_draft to authenticated;

create function public.save_routine_draft(start_date date,end_date date,selected_templates uuid[],draft jsonb)
returns uuid language plpgsql security invoker set search_path='' as $$
declare
  kind text := draft->>'schedule_kind';
  titles text[];
  saved_id uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  if kind is null or kind not in ('campus_cleaning','weekly','monthly','patrol')
    or not coalesce(isfinite(start_date) and isfinite(end_date) and end_date-start_date between 0 and 30,false)
    or coalesce(cardinality(selected_templates),0)=0 then
    raise exception 'Choose a routine, its templates and a valid date range.' using errcode='23514';
  end if;
  select array_agg(o.title order by o.title,o.id) into titles
  from public.schedule_template_options(kind) o where o.id=any(selected_templates);
  if coalesce(cardinality(titles),0)<>cardinality(selected_templates) then
    raise exception 'Some selected templates are no longer available. Reload the schedule and try again.' using errcode='23514';
  end if;
  insert into uni360_private.routine_draft(schedule_kind,template_titles,first_date,last_date,payload)
  values(kind,titles,start_date,end_date,draft)
  returning id into saved_id;
  return saved_id;
end;
$$;

create function public.list_routine_drafts(page_number integer)
returns table(id uuid,schedule_kind text,template_titles text[],first_date date,last_date date,
  generated_at timestamptz,published_at timestamptz)
language sql stable security invoker set search_path='' as $$
  select d.id,d.schedule_kind,d.template_titles,d.first_date,d.last_date,d.generated_at,d.published_at
  from uni360_private.routine_draft d order by d.generated_at desc,d.id desc
  limit 16 offset greatest(page_number,0)::bigint*15;
$$;

create function public.get_routine_draft(target_draft uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object('payload',d.payload,'published_at',d.published_at)
  from uni360_private.routine_draft d where d.id=target_draft;
$$;

create function uni360_private.publish_saved_routine_draft(target_draft uuid)
returns integer language plpgsql security definer set search_path='' as $$
declare
  saved uni360_private.routine_draft;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  select * into saved from uni360_private.routine_draft d where d.id=target_draft for update;
  if not found then
    raise exception 'This routine draft could not be found.' using errcode='23514';
  end if;
  if saved.published_at is not null then
    return saved.published_count;
  end if;
  saved.published_count := uni360_private.publish_routine_assignments(saved.payload);
  update uni360_private.routine_draft d
    set published_at=clock_timestamp(),published_count=saved.published_count where d.id=target_draft;
  return saved.published_count;
end;
$$;

create function public.publish_saved_routine_draft(target_draft uuid)
returns integer language sql security invoker set search_path='' as $$
  select uni360_private.publish_saved_routine_draft(target_draft);
$$;

revoke all on function public.save_routine_draft(date,date,uuid[],jsonb),public.list_routine_drafts(integer),
  public.get_routine_draft(uuid),uni360_private.publish_saved_routine_draft(uuid),
  public.publish_saved_routine_draft(uuid) from public,anon,authenticated;
grant execute on function public.save_routine_draft(date,date,uuid[],jsonb),public.list_routine_drafts(integer),
  public.get_routine_draft(uuid),uni360_private.publish_saved_routine_draft(uuid),
  public.publish_saved_routine_draft(uuid) to authenticated;
