begin;

alter table uni360_data.maintenance_template
  add column cleaning_space_types text[] not null default '{}'
    check (cleaning_space_types <@ array['room','toilet','corridor','stairs','lecture_hall']::text[]),
  add column cleaning_certification text,
  add column cleaning_equipment text;

create or replace view maintenance_api.preventive_task_definition
with (security_invoker = true) as
select id, title, instructions, category, required_job_role, required_skill_id, checklist, is_active,
  duration_minutes, record_kind, cleaning_space_types, cleaning_certification, cleaning_equipment
from uni360_data.maintenance_template where record_kind = 'preventive_task_definition';

grant select (cleaning_space_types, cleaning_certification, cleaning_equipment),
  insert (cleaning_space_types, cleaning_certification, cleaning_equipment),
  update (cleaning_space_types, cleaning_certification, cleaning_equipment)
on maintenance_api.preventive_task_definition, uni360_data.maintenance_template to authenticated;

update uni360_data.maintenance_template
set cleaning_space_types = array['toilet'], duration_minutes = 45
where record_kind = 'preventive_task_definition' and lower(btrim(title)) = 'toilet cleaning';

insert into maintenance_api.preventive_task_definition
  (title,category,instructions,checklist,required_job_role,duration_minutes,cleaning_space_types)
select seed.title,'Cleaning',seed.instructions,seed.checklist,'Cleaner',10,
  array['room','corridor','stairs','lecture_hall']
from (values
  ('Sweep floor', 'Sweep the floor of the space assigned on this work order.',
    array['Sweep the assigned surface, including accessible edges and corners.',
          'Collect and dispose of the swept debris.']),
  ('Mop floor', 'Mop the floor of the space assigned on this work order.',
    array['Place wet-floor signs before mopping.',
          'Mop the assigned surface and remove the signs once the surface is dry.'])
) seed(title,instructions,checklist)
where not exists (select 1 from maintenance_api.preventive_task_definition d
  where lower(btrim(d.title))=lower(seed.title) and d.is_active);

create function uni360_private.cleaning_space_type(kind text, metadata jsonb)
returns text language sql immutable set search_path = '' as $$
  select case
    when kind = 'building' and lower(btrim(metadata->>'facility_type_label')) = 'lecture hall' then 'lecture_hall'
    when kind <> 'room' then null
    when metadata->>'room_type' = 'toilet' or lower(btrim(metadata->>'facility_type_label')) = 'toilet' then 'toilet'
    when lower(btrim(metadata->>'facility_type_label')) = 'corridor' then 'corridor'
    when lower(btrim(metadata->>'facility_type_label')) in ('stairs','stair','stairwell','staircase') then 'stairs'
    when lower(btrim(metadata->>'facility_type_label')) = 'lecture hall' then 'lecture_hall'
    else 'room'
  end;
$$;
revoke all on function uni360_private.cleaning_space_type(text, jsonb) from public, anon, authenticated;

create table uni360_private.cleaning_equipment_capacity (
  name text primary key check (name = lower(btrim(name)) and name <> ''),
  quantity integer not null check (quantity between 1 and 1000)
);
alter table uni360_private.cleaning_equipment_capacity enable row level security;
revoke all on uni360_private.cleaning_equipment_capacity from public, anon, authenticated;

create function uni360_private.set_cleaning_equipment(equipment_name text, available_units integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  insert into uni360_private.cleaning_equipment_capacity(name, quantity) values (lower(btrim(equipment_name)), available_units)
  on conflict (name) do update set quantity = excluded.quantity;
end;
$$;

create function uni360_private.save_cleaning_schedule(
  target_template uuid, target_facilities uuid[], starts date, ends date, repeats text, start_times time[], work_minutes integer, checklist_override text[]
) returns integer language plpgsql security definer set search_path = '' as $$
declare
  template maintenance_api.preventive_task_definition%rowtype;
  total integer;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  select * into template from maintenance_api.preventive_task_definition where id = target_template and is_active;
  if not found or cardinality(template.cleaning_space_types) = 0 then
    raise exception 'Choose an active cleaning checklist with eligible space types.' using errcode = '23514';
  end if;
  if starts is null or not isfinite(starts) or (ends is not null and (not isfinite(ends) or ends < starts))
    or repeats is null or repeats not in ('daily','weekly','monthly') or coalesce(cardinality(start_times),0) = 0
    or coalesce(cardinality(target_facilities),0) = 0
    or work_minutes is null or work_minutes not between 1 and 480 then
    raise exception 'Choose the spaces, recurrence, and earliest start time.' using errcode = '23514';
  end if;
  if exists (
    select 1 from unnest(target_facilities) t(id) left join public.preventive_facility f on f.id = t.id
    where not uni360_private.preventive_facility_active(t.id)
      or not coalesce(uni360_private.cleaning_space_type(f.facility_type,f.metadata) = any(template.cleaning_space_types), false)
  ) then
    raise exception 'Select only active spaces matching this checklist’s space types.' using errcode = '23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  insert into public.preventive_task_plan(task_definition_id,facility_id)
  select target_template,id from (select distinct unnest(target_facilities) as id) t
  on conflict (facility_id,task_definition_id) do update set is_active = true;
  insert into public.preventive_schedule(plan_id,frequency,starts_on,ends_on,local_time,duration_minutes,checklist_override)
  select p.id,repeats,starts,ends,t.local_time,work_minutes,checklist_override
  from public.preventive_task_plan p
  cross join (select distinct unnest(start_times) as local_time) t
  where p.facility_id = any(target_facilities) and p.task_definition_id = target_template
  on conflict (plan_id,frequency,starts_on,local_time) do update
    set ends_on = excluded.ends_on, duration_minutes = excluded.duration_minutes, checklist_override = excluded.checklist_override, is_active = true;
  get diagnostics total = row_count;
  return total;
end;
$$;

create function uni360_private.cleaning_optimizer_input(work_date date, building_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  origin timestamptz := work_date::timestamp at time zone 'Asia/Kuala_Lumpur';
  tomorrow timestamptz := origin + interval '1 day';
  today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  result jsonb;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  if work_date is null or not isfinite(work_date) or work_date < today or coalesce(cardinality(building_ids),0) = 0 then
    raise exception 'Choose at least one building and a current or future date.' using errcode = '23514';
  end if;
  with recursive tree as (
    select f.id,f.facility_type,f.metadata,f.name as path,f.id as building_id,null::uuid as level_id
    from public.preventive_facility f
    where f.id = any(building_ids) and f.facility_type = 'building' and f.is_active and f.parent_id is null
    union all
    select f.id,f.facility_type,f.metadata,parent.path || ' / ' || f.name,parent.building_id,
      case when f.facility_type = 'floor' then f.id else parent.level_id end
    from tree parent join public.preventive_facility f on f.parent_id=parent.id where f.is_active
  ), staff as (
    select w.worker_id as id,a.full_name as name,lower(btrim(w.job_role)) as role,
      least(480,w.daily_work_limit_minutes) as capacity
    from public.worker_profile w join public.account a on a.user_id=w.worker_id
    where a.is_active and a.role='worker' and lower(btrim(w.employment_status))='active'
      and (work_date <> today or uni360_private.staff_on_duty(w.worker_id))
      and exists (select 1 from maintenance_api.worker_availability v where v.worker_id=w.worker_id
        and lower(btrim(v.availability_status))='available' and v.shift_start<tomorrow and v.shift_end>origin)
      and not exists (select 1 from maintenance_api.worker_leave_request r where r.worker_id=w.worker_id
        and r.status='approved' and work_date between r.starts_on and r.ends_on)
  ), busy as (
    select o.worker_id, o.scheduled_for as starts,o.due_at as ends, true as booked
    from public.preventive_work_order o join staff w on w.id=o.worker_id
    where o.cancelled_at is null and o.scheduled_for<tomorrow and o.due_at>origin
    union all
    select i.worker_id, i.due_at-interval '1 hour',i.due_at,true
    from public.corrective_incident i join staff w on w.id=i.worker_id
    where i.status in ('assigned','acknowledged','checked_in','in_progress')
      and i.due_at>greatest(now(),origin) and i.due_at-interval '1 hour'<tomorrow
    union all
    select v.worker_id,v.shift_start,v.shift_end,false
    from maintenance_api.worker_availability v join staff w on w.id=v.worker_id
    where v.shift_start<tomorrow and v.shift_end>origin
      and (lower(btrim(v.availability_status))='unavailable' or lower(btrim(v.leave_status))='approved')
  ), occurrences as (
    select distinct on (p.id,s.local_time)
      s.id as schedule_id,p.id as plan_id,f.id as facility_id,f.building_id,f.level_id,f.path,
      d.title,d.required_job_role,d.required_skill_id,d.cleaning_certification,
      nullif(lower(btrim(d.cleaning_equipment)),'') as equipment,
      coalesce(s.duration_minutes,d.duration_minutes) as duration,
      (work_date+s.local_time) at time zone 'Asia/Kuala_Lumpur' as occurrence
    from tree f join public.preventive_task_plan p on p.facility_id=f.id
    join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
    join public.preventive_schedule s on s.plan_id=p.id
    where p.is_active and d.is_active and s.is_active
      and uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(d.cleaning_space_types)
      and work_date>=s.starts_on and (s.ends_on is null or work_date<=s.ends_on)
      and (s.frequency='daily'
        or (s.frequency='weekly' and extract(isodow from work_date)=extract(isodow from s.starts_on))
        or (s.frequency='monthly' and case when s.fixed_monthly_interval then mod(work_date-s.starts_on,30)=0
          else extract(day from work_date)=extract(day from s.starts_on) end))
    order by p.id,s.local_time,s.starts_on desc,s.id
  ), windows as (
    select o.*, lead(o.occurrence,1,tomorrow) over (partition by o.plan_id order by o.occurrence) as cutoff
    from occurrences o
  ), tasks as (
    select w.*, existing.id as existing_id,
      array(select s.id from staff s
        where s.role=coalesce(nullif(lower(btrim(w.required_job_role)),''),'cleaner')
          and (w.required_skill_id is null or exists (select 1 from maintenance_api.worker_skill k
            where k.worker_id=s.id and k.skill_id=w.required_skill_id))
          and (nullif(btrim(w.cleaning_certification),'') is null or exists (
            select 1 from maintenance_api.worker_certification c where c.worker_id=s.id and c.verified
              and lower(btrim(c.certification_name))=lower(btrim(w.cleaning_certification))))
        order by s.id) as eligible
    from windows w left join public.preventive_work_order existing
      on existing.plan_id=w.plan_id and existing.occurrence_at=w.occurrence
    where existing.id is null or (existing.worker_id is null and existing.cancelled_at is null and existing.status='assigned')
  )
  select jsonb_build_object(
    'date',work_date,'origin',origin,
    'tasks',(select coalesce(jsonb_agg(jsonb_build_object(
      'id',t.schedule_id,'existing_id',t.existing_id,'plan_id',t.plan_id,'facility_id',t.facility_id,
      'building_id',t.building_id,'level_id',t.level_id,'path',t.path,'title',t.title,
      'earliest',ceil(extract(epoch from t.occurrence-origin)/60)::integer,
      'cutoff',floor(extract(epoch from t.cutoff-origin)/60)::integer,
      'occurrence',t.occurrence,'duration',t.duration,'eligible',t.eligible,'equipment',t.equipment
    ) order by t.occurrence,t.schedule_id),'[]'::jsonb) from tasks t),
    'workers',(select coalesce(jsonb_agg(jsonb_build_object(
      'id',s.id,'name',s.name,'capacity',s.capacity,
      'availability',(select coalesce(jsonb_agg(jsonb_build_array(
        ceil(extract(epoch from greatest(v.shift_start,origin)-origin)/60)::integer,
        floor(extract(epoch from least(v.shift_end,tomorrow)-origin)/60)::integer
      ) order by v.shift_start,v.shift_end),'[]'::jsonb) from maintenance_api.worker_availability v
        where v.worker_id=s.id and lower(btrim(v.availability_status))='available'
          and lower(btrim(v.leave_status)) in ('none','rejected') and v.shift_start<tomorrow and v.shift_end>origin),
      'busy',(select coalesce(jsonb_agg(jsonb_build_array(
        floor(extract(epoch from greatest(b.starts,origin)-origin)/60)::integer,
        ceil(extract(epoch from least(b.ends,tomorrow)-origin)/60)::integer, b.booked
      ) order by b.starts,b.ends,b.booked),'[]'::jsonb) from busy b where b.worker_id=s.id)
    ) order by s.id),'[]'::jsonb) from staff s),
    'equipment',(select coalesce(jsonb_object_agg(e.name,e.quantity),'{}'::jsonb)
      from uni360_private.cleaning_equipment_capacity e),
    'space_busy',(select coalesce(jsonb_agg(jsonb_build_object(
      'facility_id',t.facility_id,
      'start',floor(extract(epoch from greatest(o.scheduled_for,origin)-origin)/60)::integer,
      'end',ceil(extract(epoch from least(o.due_at,tomorrow)-origin)/60)::integer)
      order by o.id,t.facility_id),'[]'::jsonb) from public.preventive_work_order o
      join maintenance_api.preventive_work_order_target t on t.work_order_id=o.id
      join tree f on f.id=t.facility_id
      where o.worker_id is not null and o.cancelled_at is null and o.scheduled_for<tomorrow and o.due_at>origin),
    'equipment_busy',(select coalesce(jsonb_agg(jsonb_build_object(
      'name',lower(btrim(d.cleaning_equipment)),
      'start',floor(extract(epoch from greatest(o.scheduled_for,origin)-origin)/60)::integer,
      'end',ceil(extract(epoch from least(o.due_at,tomorrow)-origin)/60)::integer)
      order by o.id),'[]'::jsonb) from public.preventive_work_order o
      join public.preventive_task_plan p on p.id=o.plan_id
      join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
      where o.worker_id is not null and o.cancelled_at is null and nullif(btrim(d.cleaning_equipment),'') is not null
        and o.scheduled_for<tomorrow and o.due_at>origin)
  ) into result;
  return result || jsonb_build_object('revision',md5(result::text),
    'now_minute',case when work_date=today then ceil(extract(epoch from now()-origin)/60)::integer else 0 end);
end;
$$;

create function uni360_private.publish_cleaning_optimizer(
  work_date date, building_ids uuid[], reviewed_revision text, assignments jsonb
) returns integer language plpgsql security definer set search_path = '' as $$
declare
  snapshot jsonb;
  origin timestamptz;
  verified jsonb;
  assignment record;
  published integer := 0;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  snapshot := uni360_private.cleaning_optimizer_input(work_date,building_ids);
  if snapshot->>'revision' is distinct from reviewed_revision then
    raise exception 'The scheduling data changed. Generate a new cleaning draft.' using errcode = '23514';
  end if;
  if jsonb_typeof(assignments) is distinct from 'array' or jsonb_array_length(assignments)=0 then
    raise exception 'There are no assignments to publish.' using errcode = '23514';
  end if;
  origin := (snapshot->>'origin')::timestamptz;
  select jsonb_agg(to_jsonb(v)) into verified from (
    select a.task_id,a.worker_id,a.starts,a.starts+t.duration as ends,t.existing_id,t.occurrence,
      t.facility_id,t.building_id,t.level_id,t.equipment,w.capacity,w.busy
    from jsonb_to_recordset(assignments) a(task_id uuid,worker_id uuid,starts integer)
    join jsonb_to_recordset(snapshot->'tasks') t(id uuid,existing_id uuid,occurrence timestamptz,
      facility_id uuid,building_id uuid,level_id uuid,eligible uuid[],duration integer,
      earliest integer,cutoff integer,equipment text) on t.id=a.task_id and a.worker_id=any(t.eligible)
    join jsonb_to_recordset(snapshot->'workers') w(id uuid,capacity integer,availability jsonb,busy jsonb)
      on w.id=a.worker_id
    where a.starts>=greatest(t.earliest,(snapshot->>'now_minute')::integer)
      and a.starts+t.duration<=t.cutoff
      and (a.starts>=780 or a.starts+t.duration<=720)
      and exists (select 1 from jsonb_array_elements(w.availability) slot
        where (slot->>0)::int<=a.starts and (slot->>1)::int>=a.starts+t.duration)
      and not exists (select 1 from jsonb_array_elements(w.busy) slot
        where (slot->>0)::int<a.starts+t.duration and (slot->>1)::int>a.starts)
      and not exists (select 1 from jsonb_to_recordset(snapshot->'space_busy') b(facility_id uuid,"start" int,"end" int)
        where b.facility_id=t.facility_id and b."start"<a.starts+t.duration and b."end">a.starts)
  ) v;
  if coalesce(jsonb_array_length(verified),0)<>jsonb_array_length(assignments)
    or (select count(distinct j->>'task_id') from jsonb_array_elements(verified) j)<>jsonb_array_length(assignments) then
    raise exception 'An assignment is no longer valid. Generate a new cleaning draft.' using errcode = '23514';
  end if;
  if exists (
    with ordered as (
      select r.*,lag(ends) over route as prior_end,lag(facility_id) over route as prior_space,
        lag(level_id) over route as prior_level,lag(building_id) over route as prior_building
      from jsonb_to_recordset(verified) r(task_id uuid,worker_id uuid,starts int,ends int,capacity int,
        busy jsonb,facility_id uuid,building_id uuid,level_id uuid)
      window route as (partition by worker_id order by starts,task_id)
    ), travel as (
      select *,case when prior_end is null or prior_space=facility_id then 0
        when prior_building<>building_id then 15 when prior_level is distinct from level_id then 10 else 5 end as minutes
      from ordered
    )
    select 1 from travel where prior_end+minutes>starts
      or (minutes>0 and not exists (
        select 1 from generate_series(prior_end, starts-minutes) departure
        where (departure>=780 or departure+minutes<=720)
          and not exists (select 1 from jsonb_array_elements(travel.busy) slot
            where (slot->>0)::int<departure+minutes and (slot->>1)::int>departure)
      ))
    union all
    select 1 from travel
    group by worker_id,capacity,busy
    having sum(ends-starts+minutes)+coalesce((
      select sum((slot->>1)::integer-(slot->>0)::integer)
      from jsonb_array_elements(travel.busy) slot where (slot->>2)::boolean
    ),0)>capacity
  ) or exists (
    select 1 from jsonb_to_recordset(verified) a(task_id uuid,facility_id uuid,starts int,ends int)
    join jsonb_to_recordset(verified) b(task_id uuid,facility_id uuid,starts int,ends int)
      on a.task_id<b.task_id and a.facility_id=b.facility_id and a.starts<b.ends and a.ends>b.starts
  ) then
    raise exception 'The draft exceeds capacity, overlaps, or leaves insufficient travel time.' using errcode = '23514';
  end if;
  if exists (
    with proposed as (
      select equipment,starts,ends from jsonb_to_recordset(verified) a(equipment text,starts int,ends int)
      where equipment is not null
    ), reservations as (
      select * from proposed
      union all select name,"start","end" from jsonb_to_recordset(snapshot->'equipment_busy') b(name text,"start" int,"end" int)
    )
    select 1 from proposed p cross join lateral generate_series(p.starts,p.ends-1) minutes
    where (select count(*) from reservations r where r.equipment=p.equipment and minutes>=r.starts and minutes<r.ends)
      > coalesce((snapshot->'equipment'->>p.equipment)::integer,0)
  ) then
    raise exception 'The draft exceeds available cleaning equipment.' using errcode = '23514';
  end if;
  for assignment in select * from jsonb_to_recordset(verified) a(task_id uuid,worker_id uuid,existing_id uuid,
    occurrence timestamptz,starts integer,ends integer)
  loop
    if assignment.existing_id is null then
      insert into public.preventive_work_order(schedule_id,worker_id,occurrence_at,scheduled_for,due_at)
      values (assignment.task_id,assignment.worker_id,assignment.occurrence,
        origin+make_interval(mins=>assignment.starts),origin+make_interval(mins=>assignment.ends));
    else
      update public.preventive_work_order
      set worker_id=assignment.worker_id, schedule_id=assignment.task_id,
        scheduled_for=origin+make_interval(mins=>assignment.starts),due_at=origin+make_interval(mins=>assignment.ends)
      where id=assignment.existing_id and worker_id is null and cancelled_at is null and status='assigned';
      if not found then
        raise exception 'An assignment changed. Generate a new cleaning draft.' using errcode = '23514';
      end if;
    end if;
    published := published+1;
  end loop;
  return published;
end;
$$;

create function public.set_cleaning_equipment(equipment_name text, available_units integer)
returns void language sql set search_path = ''
as $$ select uni360_private.set_cleaning_equipment(equipment_name,available_units); $$;
create function public.save_cleaning_schedule(target_template uuid,target_facilities uuid[],starts date,ends date,repeats text,start_times time[],work_minutes integer,checklist_override text[])
returns integer language sql set search_path = ''
as $$ select uni360_private.save_cleaning_schedule(target_template,target_facilities,starts,ends,repeats,start_times,work_minutes,checklist_override); $$;
create function public.cleaning_optimizer_input(work_date date,building_ids uuid[])
returns jsonb language sql stable set search_path = ''
as $$ select uni360_private.cleaning_optimizer_input(work_date,building_ids); $$;
create function public.publish_cleaning_optimizer(work_date date,building_ids uuid[],reviewed_revision text,assignments jsonb)
returns integer language sql set search_path = ''
as $$ select uni360_private.publish_cleaning_optimizer(work_date,building_ids,reviewed_revision,assignments); $$;

revoke all on function public.set_cleaning_equipment(text,integer),uni360_private.set_cleaning_equipment(text,integer),
  public.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[]),uni360_private.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[]),
  public.cleaning_optimizer_input(date,uuid[]),uni360_private.cleaning_optimizer_input(date,uuid[]),
  public.publish_cleaning_optimizer(date,uuid[],text,jsonb),uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb)
from public,anon,authenticated;
grant execute on function public.set_cleaning_equipment(text,integer),uni360_private.set_cleaning_equipment(text,integer),
  public.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[]),uni360_private.save_cleaning_schedule(uuid,uuid[],date,date,text,time[],integer,text[]),
  public.cleaning_optimizer_input(date,uuid[]),uni360_private.cleaning_optimizer_input(date,uuid[]),
  public.publish_cleaning_optimizer(date,uuid[],text,jsonb),uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb)
to authenticated;

grant execute on function uni360_private.cleaning_space_type(text,jsonb) to authenticated;

create function public.cleaning_schedule_locations(
  space_types text[], search_text text, building_name text, page_number integer
) returns jsonb language sql stable set search_path = '' as $$
  with locations as materialized (
    select l.* from uni360_private.active_preventive_locations(false,false) l
    join public.preventive_facility f on f.id=l.id
    where public.can_manage_workforce()
      and uni360_private.cleaning_space_type(f.facility_type,f.metadata)=any(space_types)
  ), matching as materialized (
    select * from locations l where (building_name='' or l.building=building_name)
      and strpos(lower(l.path),lower(btrim(search_text)))>0
  )
  select jsonb_build_object(
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.path,p.id) from (
      select * from matching order by path,id
      limit case when page_number is null then null else 50 end
      offset greatest(0,page_number)::bigint*50
    ) p),'[]'::jsonb),
    'total',(select count(*) from matching),
    'buildings',coalesce((select jsonb_agg(building order by building)
      from (select distinct building from locations) b),'[]'::jsonb)
  );
$$;
revoke all on function public.cleaning_schedule_locations(text[],text,text,integer) from public,anon,authenticated;
grant execute on function public.cleaning_schedule_locations(text[],text,text,integer) to authenticated;

notify pgrst, 'reload schema';
commit;
