begin;

create or replace function uni360_private.plan_campus_cleaning(snapshot jsonb)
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
    predecessor uuid, paired_duration int not null default 0, completed_at int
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
  -- When both floor tasks have the same eligible workers and time window,
  -- reserve enough space to do them consecutively on the same route.
  update pg_temp.campus_tasks s set paired_duration=m.duration
  from pg_temp.campus_tasks m
  where m.predecessor=s.id and m.cutoff=s.cutoff and m.eligible=s.eligible
    and m.equipment is null and s.equipment is null;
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
        ) free where upper(free)-lower(free)>=t.duration+t.paired_duration order by lower(free) limit 1) available
        where t.completed_at is null and t.eligible ? staff.id::text
          and (t.predecessor is null or previous.completed_at is not null)
          and (t.equipment is null or coalesce((snapshot->'equipment'->>t.equipment)::int,0)>0)
          and t.duration+t.paired_duration+travel.walk<=budget
          and greatest(cursor_minute,t.earliest)+t.duration+t.paired_duration<=least(upper(slot),t.cutoff)
        order by (t.predecessor is not null and previous.completed_at=cursor_minute and t.facility_id=previous_space) desc nulls last,
          available.starts>cursor_minute+15,t.cutoff,travel.walk,t.path,available.starts,t.id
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

commit;
