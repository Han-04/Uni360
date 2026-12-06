begin;

alter table uni360_private.saved_cleaning_schedule add column is_fixed boolean not null default false;
create unique index saved_cleaning_fixed_row on uni360_private.saved_cleaning_schedule(is_fixed) where is_fixed;

with fixed as (
  insert into uni360_private.saved_cleaning_schedule(name,is_fixed)
  values ('Daily Campus Cleaning Task',true) returning id
)
insert into uni360_private.saved_cleaning_rule(saved_schedule_id,rule_id)
select fixed.id,r.id
from fixed cross join public.preventive_schedule r
join public.preventive_task_plan p on p.id=r.plan_id
join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
where r.is_active and r.ends_on is null and p.is_active and d.is_active
  and ((d.title in ('Sweep floor','Mop floor') and r.frequency='every_two_days')
    or (d.title='Toilet Cleaning' and r.frequency='daily' and r.local_time in (time '08:00',time '14:00')));

-- The database job runs as the database owner. A PostgREST caller (including
-- one using a JWT role) never inherits these privileges.
create function uni360_private.is_campus_cleaning_runner()
returns boolean language sql stable security invoker set search_path = '' as $$
  select session_user='postgres' and current_setting('role') in ('none','postgres');
$$;
revoke all on function uni360_private.is_campus_cleaning_runner() from public,anon,authenticated;
grant execute on function uni360_private.is_campus_cleaning_runner() to authenticated;

create function uni360_private.protect_fixed_cleaning_rule()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (
    select 1 from uni360_private.saved_cleaning_rule l
    join uni360_private.saved_cleaning_schedule s on s.id=l.saved_schedule_id
    where l.rule_id=old.id and s.is_fixed
  ) then
    raise exception 'This rule belongs to the fixed campus cleaning schedule.' using errcode='23514';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function uni360_private.protect_fixed_cleaning_rule() from public,anon,authenticated;
create trigger protect_fixed_cleaning_rule before update or delete on public.preventive_schedule
for each row execute function uni360_private.protect_fixed_cleaning_rule();

create function public.fixed_campus_cleaning_schedule()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('id',s.id,'name',s.name,'is_fixed',true,
    'work_date',d.work_date,'generated_at',d.generated_at)
  from uni360_private.saved_cleaning_schedule s
  left join lateral (select d.work_date,d.generated_at from uni360_private.saved_cleaning_draft d
    where d.saved_schedule_id=s.id order by d.generated_at desc,d.work_date desc limit 1) d on true
  where s.is_fixed;
$$;

create or replace function public.saved_cleaning_schedules(page_number integer)
returns table(id uuid,name text,starts_on date,work_date date,generated_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select s.id,s.name,s.starts_on,d.work_date,d.generated_at
  from uni360_private.saved_cleaning_schedule s
  left join lateral (select d.work_date,d.generated_at from uni360_private.saved_cleaning_draft d
    where d.saved_schedule_id=s.id order by d.generated_at desc,d.id limit 1) d on true
  where not s.is_fixed
    and (not s.is_legacy or cardinality(uni360_private.saved_cleaning_rule_ids(s.id))>0)
  order by s.is_legacy desc,s.saved_at desc,s.id
  limit 16 offset greatest(page_number,0)::bigint*15;
$$;

create function public.create_event_cleaning_schedule(event_name text,event_date date,schedule_templates jsonb)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  item record;
  new_schedule uuid;
  duration int;
  saved_count int := 0;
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
  insert into uni360_private.saved_cleaning_schedule(name,starts_on)
  values (btrim(event_name),event_date) returning id into new_schedule;
  for item in select * from jsonb_to_recordset(schedule_templates)
    t(template_id uuid,facility_ids uuid[],start_times time[])
  loop
    if exists (
      select 1 from uni360_private.saved_cleaning_schedule s
      join uni360_private.saved_cleaning_rule l on l.saved_schedule_id=s.id
      join public.preventive_schedule r on r.id=l.rule_id
      join public.preventive_task_plan p on p.id=r.plan_id
      where s.is_fixed and p.task_definition_id=item.template_id
        and p.facility_id=any(item.facility_ids) and r.local_time=any(item.start_times)
        and r.is_active and event_date>=r.starts_on and (r.ends_on is null or r.ends_on>=event_date)
        and (r.frequency='daily' or mod(event_date-r.starts_on,2)=0)
    ) then
      raise exception 'A selected location already has that fixed cleaning time. Choose a different time.'
        using errcode='23514';
    end if;
    select d.duration_minutes into duration from maintenance_api.preventive_task_definition d
      where d.is_active and d.id=item.template_id;
    saved_count := saved_count + public.save_cleaning_schedule(item.template_id,item.facility_ids,
      event_date,event_date,'daily',item.start_times,duration,null);
    insert into uni360_private.saved_cleaning_rule(saved_schedule_id,rule_id)
    select new_schedule,r.id from public.preventive_schedule r join public.preventive_task_plan p on p.id=r.plan_id
    where p.task_definition_id=item.template_id and p.facility_id=any(item.facility_ids)
      and r.starts_on=event_date and r.ends_on=event_date and r.frequency='daily' and r.local_time=any(item.start_times);
  end loop;
  return jsonb_build_object('id',new_schedule,'name',btrim(event_name),'count',saved_count);
end;
$$;

revoke all on function public.fixed_campus_cleaning_schedule(),public.create_event_cleaning_schedule(text,date,jsonb)
  from public,anon,authenticated;
grant execute on function public.fixed_campus_cleaning_schedule(),public.create_event_cleaning_schedule(text,date,jsonb)
  to authenticated;

-- Keep the existing snapshot revision, validation and publishing rules.
do $migration$
declare
  signature text;
  definition text;
  admin_check constant text := 'if not public.can_manage_workforce() then';
  found_marker constant text := 'if not found or draft.published_at is not null then';
begin
  foreach signature in array array[
    'uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])',
    'uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])',
    'public.store_saved_cleaning_draft(uuid,date,jsonb)'
  ] loop
    definition := pg_get_functiondef(signature::regprocedure);
    if position(admin_check in definition)=0 then raise exception 'Unexpected administrator guard in %',signature; end if;
    definition := replace(definition,admin_check,
      'if not public.can_manage_workforce() and not uni360_private.is_campus_cleaning_runner() then');
    if signature='public.store_saved_cleaning_draft(uuid,date,jsonb)' then
      definition := replace(definition,'  select jsonb_build_object(',
        '  if not uni360_private.is_campus_cleaning_runner() and exists (
            select from uni360_private.saved_cleaning_schedule s where s.id=target_schedule and s.is_fixed
          ) then raise exception ''Fixed campus drafts are generated automatically.'' using errcode=''42501''; end if;
          select jsonb_build_object(');
    end if;
    execute definition;
  end loop;
  definition := pg_get_functiondef('public.publish_saved_cleaning_draft(uuid)'::regprocedure);
  if position(found_marker in definition)=0 then raise exception 'Unexpected saved draft publish guard'; end if;
  execute replace(definition,found_marker,
    'if not uni360_private.is_campus_cleaning_runner() and exists (
        select from uni360_private.saved_cleaning_schedule s where s.id=draft.saved_schedule_id and s.is_fixed
      ) then raise exception ''Fixed campus drafts are published automatically.'' using errcode=''42501''; end if;
      ' || found_marker);
end;
$migration$;

create table uni360_private.campus_cleaning_run (
  work_date date primary key,
  finished_at timestamptz not null default clock_timestamp(),
  published_count integer not null default 0,
  error_message text
);
alter table uni360_private.campus_cleaning_run enable row level security;
revoke all on uni360_private.campus_cleaning_run from public,anon,authenticated;

-- Build feasible routes inside the database job's transaction. Breaks, booked
-- time and occupied locations use minute ranges. The first toilet round has
-- the earliest deadline, and nearby work follows in the same route.
create function uni360_private.plan_campus_cleaning(snapshot jsonb)
returns jsonb language plpgsql set search_path = '' as $$
declare
  staff record;
  slot int4range;
  worker_busy int4multirange;
  worker_windows int4multirange;
  budget integer;
  cursor_minute integer;
  previous_space uuid;
  previous_building uuid;
  previous_level uuid;
  job record;
  assignments jsonb;
  skipped jsonb;
begin
  create temporary table campus_tasks (
    id uuid primary key, title text, path text, facility_id uuid, building_id uuid,
    level_id uuid, earliest int, cutoff int, duration int, equipment text, eligible jsonb,
    predecessor uuid, completed_at int
  ) on commit drop;
  create index on pg_temp.campus_tasks (facility_id,earliest);
  create temporary table campus_spaces (
    id uuid primary key, blocks int4multirange not null
  ) on commit drop;
  create temporary table campus_equipment (
    name text primary key, blocks int4multirange not null
  ) on commit drop;
  create temporary table campus_assignments (
    task_id uuid, worker_id uuid, worker_name text, title text, path text, starts int, ends int, travel int
  ) on commit drop;

  insert into pg_temp.campus_tasks(id,title,path,facility_id,building_id,level_id,earliest,cutoff,duration,equipment,eligible)
  select t.id,t.title,t.path,t.facility_id,t.building_id,t.level_id,t.earliest,t.cutoff,t.duration,t.equipment,
    coalesce(snapshot->'template_eligibility'->t.template_id::text,'[]'::jsonb)
  from jsonb_to_recordset(snapshot->'tasks') t(id uuid,title text,path text,facility_id uuid,building_id uuid,
    level_id uuid,earliest int,cutoff int,duration int,equipment text,template_id uuid);

  update pg_temp.campus_tasks m set predecessor=s.id
  from pg_temp.campus_tasks s
  where lower(btrim(m.title))='mop floor' and lower(btrim(s.title))='sweep floor'
    and s.facility_id=m.facility_id and s.earliest=m.earliest;
  insert into pg_temp.campus_spaces
  select b.facility_id,range_agg(int4range(b."start",b."end"))
  from jsonb_to_recordset(snapshot->'space_busy') b(facility_id uuid,"start" int,"end" int)
  group by b.facility_id;
  insert into pg_temp.campus_equipment
  select b.name,range_agg(int4range(b."start",b."end"))
  from jsonb_to_recordset(snapshot->'equipment_busy') b(name text,"start" int,"end" int)
  group by b.name;
  analyze pg_temp.campus_tasks;

  for staff in select w.*
    from jsonb_to_recordset(snapshot->'workers') w(id uuid,name text,capacity int,availability jsonb,busy jsonb)
    order by (w.availability->0->>0)::int,w.id
  loop
    select coalesce(range_agg(int4range((b->>0)::int,(b->>1)::int)),'{}'::int4multirange),
      staff.capacity - coalesce(sum((b->>1)::int-(b->>0)::int) filter(where (b->>2)::boolean),0)
      into worker_busy,budget from jsonb_array_elements(staff.busy) b;
    select coalesce(range_agg(int4range((w->>0)::int,(w->>1)::int)),'{}'::int4multirange)
      into worker_windows from jsonb_array_elements(staff.availability) w;
    worker_windows := worker_windows-worker_busy-int4multirange(int4range(720,780));
    previous_space := null;
    previous_building := null;
    previous_level := null;
    for slot in select * from unnest(worker_windows)
    loop
      cursor_minute := greatest(lower(slot),(snapshot->>'now_minute')::int);
      while cursor_minute<upper(slot) and budget>0 loop
        select t.id,t.facility_id,t.building_id,t.level_id,t.title,t.path,t.duration,t.equipment,
          travel.walk,available.starts into job
        from pg_temp.campus_tasks t
        left join pg_temp.campus_tasks previous on previous.id=t.predecessor
        left join pg_temp.campus_spaces busy on busy.id=t.facility_id
        left join pg_temp.campus_equipment equipment on equipment.name=t.equipment
        cross join lateral (select case
          when previous_space is null or previous_space=t.facility_id then 0
          when previous_building is distinct from t.building_id then 15
          when previous_level is distinct from t.level_id then 10 else 5 end as walk) travel
        cross join lateral (select lower(free) as starts from unnest(
          int4multirange(int4range(greatest(cursor_minute+travel.walk,t.earliest,previous.completed_at),
            greatest(greatest(cursor_minute+travel.walk,t.earliest,previous.completed_at),least(upper(slot),t.cutoff))))
          - coalesce(busy.blocks,'{}'::int4multirange)
          - coalesce(equipment.blocks,'{}'::int4multirange)
        ) free where upper(free)-lower(free)>=t.duration order by lower(free) limit 1) available
        where t.completed_at is null and t.eligible ? staff.id::text
          and (t.predecessor is null or previous.completed_at is not null)
          and (t.equipment is null or coalesce((snapshot->'equipment'->>t.equipment)::int,0)>0)
          and t.duration+travel.walk<=budget
          and greatest(cursor_minute,t.earliest)+t.duration<=least(upper(slot),t.cutoff)
        order by available.starts>cursor_minute+15,t.cutoff,travel.walk,t.path,available.starts,t.id
        limit 1;
        exit when not found;
        cursor_minute := job.starts+job.duration;
        budget := budget-job.duration-job.walk;
        previous_space := job.facility_id;
        previous_building := job.building_id;
        previous_level := job.level_id;
        update pg_temp.campus_tasks set completed_at=cursor_minute where id=job.id;
        insert into pg_temp.campus_spaces values (job.facility_id,int4multirange(int4range(job.starts,cursor_minute)))
          on conflict(id) do update set blocks=campus_spaces.blocks+excluded.blocks;
        if job.equipment is not null then
          insert into pg_temp.campus_equipment values (job.equipment,int4multirange(int4range(job.starts,cursor_minute)))
            on conflict(name) do update set blocks=campus_equipment.blocks+excluded.blocks;
        end if;
        insert into pg_temp.campus_assignments values
          (job.id,staff.id,staff.name,job.title,job.path,job.starts,cursor_minute,job.walk);
      end loop;
    end loop;
  end loop;

  select coalesce(jsonb_agg(to_jsonb(a) order by worker_name,worker_id,starts),'[]'::jsonb)
    into assignments from pg_temp.campus_assignments a;
  select coalesce(jsonb_agg(jsonb_build_object('title',t.title,'path',t.path,'reason',
    case when t.eligible='[]'::jsonb then 'No eligible cleaner for this checklist'
      else 'No available slot within the task window and shift capacity' end) order by t.title,t.path,t.id),'[]'::jsonb)
    into skipped from pg_temp.campus_tasks t where t.completed_at is null;
  drop table pg_temp.campus_tasks,pg_temp.campus_spaces,pg_temp.campus_equipment,pg_temp.campus_assignments;
  return jsonb_build_object('revision',snapshot->'revision','assignments',assignments,'unassigned',skipped,'optimal',false);
end;
$$;

create function uni360_private.generate_and_publish_campus_cleaning(target_date date)
returns integer language plpgsql set search_path = '' as $$
declare
  fixed_id uuid;
  snapshot jsonb;
  result jsonb;
  draft jsonb;
  published integer := 0;
begin
  if not uni360_private.is_campus_cleaning_runner() then
    raise exception 'Database scheduler access required.' using errcode='42501';
  end if;
  if extract(isodow from target_date)=7 then
    raise exception 'Sunday is outside the fixed cleaning week.' using errcode='23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select id into strict fixed_id from uni360_private.saved_cleaning_schedule s where s.is_fixed;
  if exists (select from uni360_private.campus_cleaning_run r
    where r.work_date=target_date and r.error_message is null) then
    return 0;
  end if;
  snapshot := public.saved_cleaning_optimizer_input(fixed_id,target_date);
  result := uni360_private.plan_campus_cleaning(snapshot);
  draft := public.store_saved_cleaning_draft(fixed_id,target_date,result);
  if (draft->>'assignments')::int>0 then
    begin
      published := public.publish_saved_cleaning_draft((draft->>'id')::uuid);
    exception when others then
      -- Keep the generated work for review when validation prevents publishing.
      insert into uni360_private.campus_cleaning_run(work_date,error_message)
      values (target_date,sqlerrm) on conflict(work_date) do update
        set finished_at=excluded.finished_at,published_count=0,error_message=excluded.error_message;
      return 0;
    end;
  end if;
  insert into uni360_private.campus_cleaning_run(work_date,published_count)
  values (target_date,published) on conflict(work_date) do update
    set finished_at=excluded.finished_at,published_count=excluded.published_count,error_message=null;
  return published;
end;
$$;

create procedure uni360_private.run_weekly_campus_cleaning()
language plpgsql as $$
declare
  monday date := date_trunc('week',clock_timestamp() at time zone 'Asia/Kuala_Lumpur')::date+7;
  day_offset integer;
begin
  for day_offset in 0..5 loop
    begin
      perform uni360_private.generate_and_publish_campus_cleaning(monday+day_offset);
    exception when others then
      insert into uni360_private.campus_cleaning_run(work_date,error_message)
      values (monday+day_offset,sqlerrm) on conflict(work_date) do update
        set finished_at=excluded.finished_at,error_message=excluded.error_message;
    end;
    commit;
  end loop;
end;
$$;
revoke all on function uni360_private.plan_campus_cleaning(jsonb),
  uni360_private.generate_and_publish_campus_cleaning(date) from public,anon,authenticated;
revoke all on procedure uni360_private.run_weekly_campus_cleaning() from public,anon,authenticated;

create extension if not exists pg_cron with schema pg_catalog;
-- Supabase's hosted cron uses UTC. 15:50 UTC is 23:50 in Kuala Lumpur.
select cron.schedule('uni360-weekly-campus-cleaning','50 15 * * 0',
  'call uni360_private.run_weekly_campus_cleaning()');

notify pgrst, 'reload schema';
commit;
