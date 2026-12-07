-- Give each event its own work-order identity, even when the template,
-- facility and occurrence match a fixed round.
alter table public.preventive_task_plan
  add column cleaning_event_id uuid references uni360_private.saved_cleaning_schedule(id),
  add column allow_event_overlap boolean not null default false,
  add constraint preventive_task_plan_event_overlap_check
    check (not allow_event_overlap or cleaning_event_id is not null);

alter table public.preventive_task_plan
  drop constraint preventive_task_plan_facility_id_task_definition_id_key;
create unique index preventive_task_plan_regular_location_template
  on public.preventive_task_plan(facility_id,task_definition_id)
  where cleaning_event_id is null;
create unique index preventive_task_plan_event_location_template
  on public.preventive_task_plan(cleaning_event_id,facility_id,task_definition_id)
  where cleaning_event_id is not null;

-- Amend the current versions of the scheduling functions, including the
-- optimizer's shift, draft and publication checks from earlier migrations.
do $migration$
declare
  change record;
  definition text;
begin
  for change in select * from (values
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)',
      'on conflict (facility_id, task_definition_id)', 'on conflict (facility_id, task_definition_id) where cleaning_event_id is null'),
    ('public.save_preventive_facility_schedule(uuid,uuid,text,date,date,time[],uuid)',
      'task_definition_id = target_template for update', 'task_definition_id = target_template and cleaning_event_id is null for update'),
    ('uni360_private.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[])',
      'on conflict (facility_id,task_definition_id)', 'on conflict (facility_id,task_definition_id) where cleaning_event_id is null'),
    ('uni360_private.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[])',
      'where p.facility_id = any(target_facilities)', 'where p.cleaning_event_id is null and p.facility_id = any(target_facilities)'),
    ('uni360_private.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time)',
      'on conflict (facility_id,task_definition_id)', 'on conflict (facility_id,task_definition_id) where cleaning_event_id is null'),
    ('uni360_private.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time)',
      'join public.preventive_task_plan p on p.facility_id=g.facility_id',
      'join public.preventive_task_plan p on p.facility_id=g.facility_id and p.cleaning_event_id is null'),
    ('uni360_private.save_alternating_floor_cleaning(date,uuid[],uuid,uuid,time)',
      'where p.id=s.plan_id', 'where p.id=s.plan_id and p.cleaning_event_id is null'),
    ('public.create_saved_cleaning_schedule(date,jsonb,jsonb)', 'join public.preventive_task_plan p on p.task_definition_id',
      'join public.preventive_task_plan p on p.cleaning_event_id is null and p.task_definition_id'),
    ('uni360_private.auto_schedule_range(uuid[],uuid,text,date,date,time[],integer,jsonb,text[])',
      'p.task_definition_id = target_template', 'p.task_definition_id = target_template and p.cleaning_event_id is null'),
    ('uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])',
      's.id as schedule_id,p.id as plan_id', 's.id as schedule_id,p.allow_event_overlap,p.id as plan_id'),
    ('uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])',
      ') order by t.occurrence,t.schedule_id)', ') || case when t.allow_event_overlap then jsonb_build_object(''allow_space_overlap'',true) else ''{}''::jsonb end order by t.occurrence,t.schedule_id)'),
    ('uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])',
      'join tree f on f.id=t.facility_id', 'join tree f on f.id=t.facility_id
      join public.preventive_task_plan space_plan on space_plan.id=o.plan_id and not space_plan.allow_event_overlap'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      't.facility_id,t.building_id,t.level_id,t.equipment,w.capacity,w.busy',
      't.facility_id,t.building_id,t.level_id,t.equipment,w.capacity,w.busy,coalesce(t.allow_space_overlap,false) as allow_space_overlap'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      'earliest integer,cutoff integer,equipment text,template_id uuid)', 'earliest integer,cutoff integer,equipment text,template_id uuid,allow_space_overlap boolean)'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      'where b.facility_id=t.facility_id', 'where not coalesce(t.allow_space_overlap,false) and b.facility_id=t.facility_id'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      'a(task_id uuid,facility_id uuid,starts int,ends int)', 'a(task_id uuid,facility_id uuid,starts int,ends int,allow_space_overlap boolean)'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      'b(task_id uuid,facility_id uuid,starts int,ends int)', 'b(task_id uuid,facility_id uuid,starts int,ends int,allow_space_overlap boolean)'),
    ('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
      'on a.task_id<b.task_id and a.facility_id=b.facility_id',
      'on a.task_id<b.task_id and not a.allow_space_overlap and not b.allow_space_overlap and a.facility_id=b.facility_id')
  ) as patches(signature,old_text,new_text)
  loop
    definition := pg_get_functiondef(change.signature::regprocedure);
    if position(change.old_text in definition)=0 then
      raise exception 'Unexpected definition for %: %',change.signature,change.old_text;
    end if;
    execute replace(definition,change.old_text,change.new_text);
  end loop;
end;
$migration$;

create function uni360_private.create_event_cleaning_schedule(
  event_name text,event_date date,schedule_templates jsonb,allow_overlap boolean
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  conflicts jsonb;
  new_schedule uuid;
  saved_count integer;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  if nullif(btrim(event_name),'') is null or char_length(btrim(event_name))>120
    or event_date is null or not isfinite(event_date)
    or event_date<(now() at time zone 'Asia/Kuala_Lumpur')::date
    or jsonb_typeof(schedule_templates) is distinct from 'array' then
    raise exception 'Choose an event name, date, and cleaning tasks.' using errcode='23514';
  end if;
  if jsonb_array_length(schedule_templates)=0 or exists (
    select from jsonb_to_recordset(schedule_templates) t(template_id uuid)
    group by t.template_id having count(*)>1
  ) then
    raise exception 'Choose each event template once.' using errcode='23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360,2);
  if exists (
    select from jsonb_to_recordset(schedule_templates) t(template_id uuid,facility_ids uuid[],start_times time[])
    left join maintenance_api.preventive_task_definition d on d.id=t.template_id and d.is_active
    where d.id is null or coalesce(cardinality(d.cleaning_space_types),0)=0
      or d.duration_minutes is null or d.duration_minutes not between 1 and 480
      or coalesce(cardinality(t.facility_ids),0)=0 or coalesce(cardinality(t.start_times),0)=0
      or exists (select from unnest(t.start_times) starts where starts is null or starts>=time '24:00')
      or exists (
        select from unnest(t.facility_ids) loc(id)
        left join public.preventive_facility f on f.id=loc.id
        where not uni360_private.preventive_facility_active(loc.id)
          or not coalesce(uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(d.cleaning_space_types),false)
      )
  ) then
    raise exception 'Choose an active cleaning checklist, matching locations, and valid start times.' using errcode='23514';
  end if;

  if not coalesce(allow_overlap,false) then
    select jsonb_agg(to_jsonb(c) order by c.event_start,c.fixed_start,c.event_task,c.fixed_task)
    into conflicts
    from (
      select d.title as event_task, t.starts as event_start,
        t.starts+make_interval(mins=>d.duration_minutes) as event_end,
        fixed.title as fixed_task, r.local_time as fixed_start,
        r.local_time+make_interval(mins=>coalesce(r.duration_minutes,fixed.duration_minutes)) as fixed_end,
        count(distinct p.facility_id) as location_count
      from uni360_private.saved_cleaning_schedule s
      join uni360_private.saved_cleaning_rule l on l.saved_schedule_id=s.id
      join public.preventive_schedule r on r.id=l.rule_id
      join public.preventive_task_plan p on p.id=r.plan_id and p.is_active
      join maintenance_api.preventive_task_definition fixed on fixed.id=p.task_definition_id and fixed.is_active
      join jsonb_to_recordset(schedule_templates) item(template_id uuid,facility_ids uuid[],start_times time[])
        on p.facility_id=any(item.facility_ids)
      join maintenance_api.preventive_task_definition d on d.id=item.template_id
      cross join lateral unnest(item.start_times) t(starts)
      where s.is_fixed and r.is_active and event_date>=r.starts_on and (r.ends_on is null or r.ends_on>=event_date)
        and (r.frequency='daily' or (r.frequency='every_two_days' and mod(event_date-r.starts_on,2)=0))
        and event_date+t.starts < event_date+r.local_time+make_interval(mins=>coalesce(r.duration_minutes,fixed.duration_minutes))
        and event_date+r.local_time < event_date+t.starts+make_interval(mins=>d.duration_minutes)
      group by 1,2,3,4,5,6
    ) c;
    if conflicts is not null then
      return jsonb_build_object('conflicts',conflicts);
    end if;
  end if;

  insert into uni360_private.saved_cleaning_schedule(name,starts_on)
  values (btrim(event_name),event_date) returning id into new_schedule;

  with plans as (
    insert into public.preventive_task_plan(task_definition_id,facility_id,cleaning_event_id,allow_event_overlap)
    select distinct t.template_id, loc.id, new_schedule, coalesce(allow_overlap,false)
    from jsonb_to_recordset(schedule_templates) t(template_id uuid,facility_ids uuid[])
    cross join lateral unnest(t.facility_ids) loc(id)
    returning id,task_definition_id
  ), rules as (
    insert into public.preventive_schedule(plan_id,frequency,starts_on,ends_on,local_time,duration_minutes)
    select distinct p.id,'daily',event_date,event_date,slot.starts,d.duration_minutes
    from plans p
    join jsonb_to_recordset(schedule_templates) t(template_id uuid,start_times time[]) on t.template_id=p.task_definition_id
    join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
    cross join lateral unnest(t.start_times) slot(starts)
    returning id
  )
  insert into uni360_private.saved_cleaning_rule(saved_schedule_id,rule_id)
  select new_schedule,id from rules;
  get diagnostics saved_count = row_count;
  return jsonb_build_object('id',new_schedule,'name',btrim(event_name),'count',saved_count);
end;
$$;

create function public.create_event_cleaning_schedule(
  event_name text,event_date date,schedule_templates jsonb,allow_overlap boolean
) returns jsonb language sql security invoker set search_path = '' as $$
  select uni360_private.create_event_cleaning_schedule(event_name,event_date,schedule_templates,allow_overlap);
$$;

-- Keep existing clients working while they still call the three-argument RPC.
create or replace function public.create_event_cleaning_schedule(
  event_name text,event_date date,schedule_templates jsonb
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  result jsonb := public.create_event_cleaning_schedule(event_name,event_date,schedule_templates,false);
begin
  if result ? 'conflicts' then
    raise exception 'The event overlaps fixed cleaning. Open the latest admin app to review the conflicting times.'
      using errcode='23514';
  end if;
  return result;
end;
$$;

revoke all on function public.create_event_cleaning_schedule(text,date,jsonb,boolean),
  uni360_private.create_event_cleaning_schedule(text,date,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.create_event_cleaning_schedule(text,date,jsonb,boolean),
  uni360_private.create_event_cleaning_schedule(text,date,jsonb,boolean) to authenticated;
