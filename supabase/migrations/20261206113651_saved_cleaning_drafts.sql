begin;

create table uni360_private.saved_cleaning_schedule (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  starts_on date,
  saved_at timestamptz not null default now(),
  is_legacy boolean not null default false
);
create unique index saved_cleaning_legacy_row on uni360_private.saved_cleaning_schedule(is_legacy) where is_legacy;

create table uni360_private.saved_cleaning_rule (
  saved_schedule_id uuid references uni360_private.saved_cleaning_schedule(id) on delete cascade,
  rule_id uuid references public.preventive_schedule(id) on delete cascade,
  primary key (saved_schedule_id,rule_id)
);
create index saved_cleaning_rule_by_rule on uni360_private.saved_cleaning_rule(rule_id);

create table uni360_private.saved_cleaning_draft (
  saved_schedule_id uuid references uni360_private.saved_cleaning_schedule(id) on delete cascade,
  work_date date,
  id uuid not null unique default gen_random_uuid(),
  generated_at timestamptz not null default clock_timestamp(),
  published_at timestamptz,
  summary jsonb not null,
  payload jsonb not null,
  primary key (saved_schedule_id,work_date)
);
create index saved_cleaning_draft_latest
  on uni360_private.saved_cleaning_draft(saved_schedule_id,generated_at desc);

alter table uni360_private.saved_cleaning_schedule enable row level security;
alter table uni360_private.saved_cleaning_rule enable row level security;
alter table uni360_private.saved_cleaning_draft enable row level security;
create policy manage_saved_cleaning_schedules on uni360_private.saved_cleaning_schedule
  for all to authenticated using ((select public.can_manage_workforce()))
  with check ((select public.can_manage_workforce()));
create policy manage_saved_cleaning_rules on uni360_private.saved_cleaning_rule
  for all to authenticated using ((select public.can_manage_workforce()))
  with check ((select public.can_manage_workforce()));
create policy manage_saved_cleaning_drafts on uni360_private.saved_cleaning_draft
  for all to authenticated using ((select public.can_manage_workforce()))
  with check ((select public.can_manage_workforce()));
revoke all on uni360_private.saved_cleaning_schedule,uni360_private.saved_cleaning_rule,
  uni360_private.saved_cleaning_draft from public,anon,authenticated;
grant select,insert on uni360_private.saved_cleaning_schedule,uni360_private.saved_cleaning_rule to authenticated;
grant select,insert,update on uni360_private.saved_cleaning_draft to authenticated;

insert into uni360_private.saved_cleaning_schedule(name,is_legacy) values ('Existing cleaning schedules',true);

-- Add exact rule scoping to the existing builder and publisher. Both use the
-- same rule set and revision. Existing callers still use their original APIs.
do $migration$
declare
  input_definition text := pg_get_functiondef('uni360_private.cleaning_optimizer_input(date,uuid[])'::regprocedure);
  publish_definition text := pg_get_functiondef(
    'uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb)'::regprocedure);
begin
  if position('where p.is_active and d.is_active and s.is_active' in input_definition)=0
     or position('snapshot := uni360_private.cleaning_optimizer_input(work_date,building_ids);' in publish_definition)=0 then
    raise exception 'Unexpected cleaning optimizer definitions.';
  end if;
  execute replace(replace(input_definition,'building_ids uuid[])','building_ids uuid[], rule_ids uuid[])'),
    'where p.is_active and d.is_active and s.is_active',
    'where p.is_active and d.is_active and s.is_active and (rule_ids is null or s.id=any(rule_ids))');
  execute replace(replace(publish_definition,'assignments jsonb)','assignments jsonb, rule_ids uuid[])'),
    'snapshot := uni360_private.cleaning_optimizer_input(work_date,building_ids);',
    'snapshot := uni360_private.cleaning_optimizer_input(work_date,building_ids,rule_ids);');
end;
$migration$;

create or replace function uni360_private.cleaning_optimizer_input(work_date date,building_ids uuid[])
returns jsonb language sql stable security invoker set search_path = '' as $$
  select uni360_private.cleaning_optimizer_input(work_date,building_ids,null);
$$;

create or replace function uni360_private.publish_cleaning_optimizer(
  work_date date,building_ids uuid[],reviewed_revision text,assignments jsonb
)
returns integer language sql security invoker set search_path = '' as $$
  select uni360_private.publish_cleaning_optimizer(work_date,building_ids,reviewed_revision,assignments,null);
$$;

create function uni360_private.saved_cleaning_rule_ids(target_schedule uuid)
returns uuid[] language sql stable security invoker set search_path = '' as $$
  select case when s.is_legacy then array(
    select r.id from public.preventive_schedule r
    join public.preventive_task_plan p on p.id=r.plan_id
    join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
    where r.is_active and p.is_active and d.is_active and cardinality(d.cleaning_space_types)>0
      and (r.ends_on is null or r.ends_on>=(now() at time zone 'Asia/Kuala_Lumpur')::date)
      and not exists (select 1 from uni360_private.saved_cleaning_rule linked where linked.rule_id=r.id)
    order by r.id
  ) else array(
    select l.rule_id from uni360_private.saved_cleaning_rule l
    where l.saved_schedule_id=s.id order by l.rule_id
  ) end
  from uni360_private.saved_cleaning_schedule s where s.id=target_schedule;
$$;

create function uni360_private.cleaning_draft_buildings()
returns uuid[] language sql stable security invoker set search_path = '' as $$
  select array(select f.id from public.preventive_facility f
    where f.parent_id is null and f.facility_type='building' and f.is_active order by f.id);
$$;

create function public.create_saved_cleaning_schedule(
  starts_on date,schedule_templates jsonb,alternating_floor_schedule jsonb default null
)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  saved_count integer;
  new_schedule uuid;
  title text;
begin
  saved_count := public.save_daily_cleaning_schedules(starts_on,schedule_templates,alternating_floor_schedule);

  select string_agg(d.title,' + ' order by d.title,d.id) into title
  from maintenance_api.preventive_task_definition d
  where d.id in (select item.template_id from jsonb_to_recordset(schedule_templates) item(template_id uuid))
     or d.id::text in (alternating_floor_schedule->>'sweep_template',alternating_floor_schedule->>'mop_template');

  insert into uni360_private.saved_cleaning_schedule(name,starts_on)
  values (title,starts_on) returning id into new_schedule;

  insert into uni360_private.saved_cleaning_rule(saved_schedule_id,rule_id)
  select new_schedule,r.id
  from jsonb_to_recordset(schedule_templates) item(template_id uuid,facility_ids uuid[],start_times time[])
  join public.preventive_task_plan p on p.task_definition_id=item.template_id and p.facility_id=any(item.facility_ids)
  join public.preventive_schedule r on r.plan_id=p.id and r.frequency='daily'
    and r.starts_on=$1 and r.local_time=any(item.start_times);

  if alternating_floor_schedule is not null then
    insert into uni360_private.saved_cleaning_rule(saved_schedule_id,rule_id)
    select new_schedule,r.id
    from jsonb_to_record(alternating_floor_schedule) item(facility_ids uuid[],sweep_template uuid,
      mop_template uuid,earliest_start time)
    join public.preventive_task_plan p on p.task_definition_id in (item.sweep_template,item.mop_template)
      and p.facility_id=any(item.facility_ids)
    join public.preventive_schedule r on r.plan_id=p.id and r.frequency='every_two_days'
      and r.starts_on in ($1,$1+1) and r.local_time=item.earliest_start and r.is_active
      and r.ends_on is null;
  end if;

  if (select count(*) from uni360_private.saved_cleaning_rule l where l.saved_schedule_id=new_schedule)
      <> saved_count then
    raise exception 'Could not identify all saved cleaning rules.' using errcode='23514';
  end if;
  return jsonb_build_object('id',new_schedule,'count',saved_count,'name',title);
end;
$$;

create function public.saved_cleaning_schedules(page_number integer)
returns table(id uuid,name text,starts_on date,work_date date,generated_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select s.id,s.name,s.starts_on,d.work_date,d.generated_at
  from uni360_private.saved_cleaning_schedule s
  left join lateral (select d.work_date,d.generated_at from uni360_private.saved_cleaning_draft d
    where d.saved_schedule_id=s.id order by d.generated_at desc,d.id limit 1) d on true
  order by s.is_legacy desc,s.saved_at desc,s.id
  limit 16 offset greatest(page_number,0)::bigint*15;
$$;

create function public.saved_cleaning_schedule_rules(target_schedule uuid,page_number integer)
returns table(title text,facility_path text,frequency text,starts_on date,ends_on date,local_time time,is_active boolean)
language sql stable security invoker set search_path = '' as $$
  with scope as materialized (select uni360_private.saved_cleaning_rule_ids(target_schedule) as ids),
  locations as materialized (select * from uni360_private.active_preventive_locations(false,false))
  select d.title,coalesce(l.path,f.name),r.frequency,r.starts_on,r.ends_on,r.local_time,
    r.is_active and p.is_active and d.is_active and l.id is not null
  from scope join public.preventive_schedule r on r.id=any(scope.ids)
  join public.preventive_task_plan p on p.id=r.plan_id
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
  left join public.preventive_facility f on f.id=p.facility_id
  left join locations l on l.id=f.id
  order by d.title,coalesce(l.path,f.name),r.starts_on,r.local_time,r.id
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

create function public.saved_cleaning_optimizer_input(target_schedule uuid,work_date date)
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
declare
  rules uuid[] := uni360_private.saved_cleaning_rule_ids(target_schedule);
begin
  if rules is null then
    raise exception 'Saved schedule is unavailable.' using errcode='42501';
  end if;
  return uni360_private.cleaning_optimizer_input(work_date,uni360_private.cleaning_draft_buildings(),rules);
end;
$$;

create function uni360_private.saved_cleaning_draft_summary(d uni360_private.saved_cleaning_draft)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select d.summary || jsonb_build_object('id',d.id,'work_date',d.work_date,
    'generated_at',d.generated_at,'published_at',d.published_at);
$$;

create function public.saved_cleaning_draft(target_schedule uuid,work_date date)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select uni360_private.saved_cleaning_draft_summary(d)
  from uni360_private.saved_cleaning_draft d where d.saved_schedule_id=target_schedule and d.work_date=$2;
$$;

create function public.store_saved_cleaning_draft(target_schedule uuid,work_date date,result jsonb)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  totals jsonb;
  stored uni360_private.saved_cleaning_draft;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  if not exists (select 1 from uni360_private.saved_cleaning_schedule s where s.id=target_schedule)
    or work_date is null or not isfinite(work_date)
    or nullif(result->>'revision','') is null
    or jsonb_typeof(result->'assignments') is distinct from 'array'
    or jsonb_typeof(result->'unassigned') is distinct from 'array' then
    raise exception 'Invalid saved cleaning draft.' using errcode='23514';
  end if;
  select jsonb_build_object(
    'assignments',jsonb_array_length(result->'assignments'),
    'unassigned',jsonb_array_length(result->'unassigned'),
    'travel',coalesce(sum(w.travel),0),
    'workers',coalesce(jsonb_agg(to_jsonb(w) order by w.worker_name,w.worker_id),'[]'::jsonb)
  ) into totals
  from (
    select a.worker_id,min(a.worker_name) worker_name,count(*) tasks,coalesce(sum(a.travel),0) travel
    from jsonb_to_recordset(result->'assignments') a(worker_id uuid,worker_name text,travel int)
    group by a.worker_id
  ) w;
  insert into uni360_private.saved_cleaning_draft(saved_schedule_id,work_date,summary,payload)
  values (target_schedule,work_date,totals,result)
  on conflict on constraint saved_cleaning_draft_pkey do update
    set id=excluded.id,generated_at=excluded.generated_at,published_at=null,
      summary=excluded.summary,payload=excluded.payload
  returning * into stored;
  return uni360_private.saved_cleaning_draft_summary(stored);
end;
$$;

create function public.saved_cleaning_draft_rows(target_draft uuid,target_worker uuid,page_number integer)
returns setof jsonb language sql stable security invoker set search_path = '' as $$
  select item.row
  from uni360_private.saved_cleaning_draft d
  cross join lateral jsonb_array_elements(d.payload->(case when target_worker is null then 'unassigned'
    else 'assignments' end)) with ordinality item(row,position)
  where d.id=target_draft and (target_worker is null or item.row->>'worker_id'=target_worker::text)
  order by case when target_worker is not null then (item.row->>'starts')::integer end,item.position
  limit 26 offset greatest(page_number,0)::bigint*25;
$$;

create function public.publish_saved_cleaning_draft(target_draft uuid)
returns integer language plpgsql security invoker set search_path = '' as $$
declare
  draft uni360_private.saved_cleaning_draft;
  published integer;
begin
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select * into draft from uni360_private.saved_cleaning_draft d where d.id=target_draft for update;
  if not found or draft.published_at is not null then
    raise exception 'Open the latest unpublished draft.' using errcode='23514';
  end if;
  published := uni360_private.publish_cleaning_optimizer(draft.work_date,uni360_private.cleaning_draft_buildings(),
    draft.payload->>'revision',draft.payload->'assignments',uni360_private.saved_cleaning_rule_ids(draft.saved_schedule_id));
  update uni360_private.saved_cleaning_draft set published_at=clock_timestamp() where id=target_draft;
  return published;
end;
$$;

revoke all on function uni360_private.cleaning_optimizer_input(date,uuid[],uuid[]),
  uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[]),
  uni360_private.saved_cleaning_rule_ids(uuid),uni360_private.cleaning_draft_buildings(),
  uni360_private.saved_cleaning_draft_summary(uni360_private.saved_cleaning_draft),
  public.create_saved_cleaning_schedule(date,jsonb,jsonb),public.saved_cleaning_schedules(integer),
  public.saved_cleaning_schedule_rules(uuid,integer),public.saved_cleaning_optimizer_input(uuid,date),
  public.saved_cleaning_draft(uuid,date),public.store_saved_cleaning_draft(uuid,date,jsonb),
  public.saved_cleaning_draft_rows(uuid,uuid,integer),public.publish_saved_cleaning_draft(uuid)
  from public,anon,authenticated;
grant execute on function uni360_private.cleaning_optimizer_input(date,uuid[],uuid[]),
  uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[]),
  uni360_private.saved_cleaning_rule_ids(uuid),uni360_private.cleaning_draft_buildings(),
  uni360_private.saved_cleaning_draft_summary(uni360_private.saved_cleaning_draft),
  public.create_saved_cleaning_schedule(date,jsonb,jsonb),public.saved_cleaning_schedules(integer),
  public.saved_cleaning_schedule_rules(uuid,integer),public.saved_cleaning_optimizer_input(uuid,date),
  public.saved_cleaning_draft(uuid,date),public.store_saved_cleaning_draft(uuid,date,jsonb),
  public.saved_cleaning_draft_rows(uuid,uuid,integer),public.publish_saved_cleaning_draft(uuid)
  to authenticated;

notify pgrst, 'reload schema';
commit;
