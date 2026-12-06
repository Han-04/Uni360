begin;

alter table public.worker_profile add column fixed_shift text
  constraint worker_profile_fixed_cleaner_shift check (
    fixed_shift is null or (
      fixed_shift in ('morning','afternoon') and coalesce(lower(btrim(job_role))='cleaner',false)
    )
  );

comment on column public.worker_profile.fixed_shift is
  'Default daily Malaysia-time shift for cleaners. Dated availability takes precedence.';

create or replace view maintenance_api.worker_profile with (security_invoker=true) as
  select * from public.worker_profile;

-- Compute dated and default windows once. Each template shares one eligibility
-- calculation across all its scheduled spaces and times.
CREATE OR REPLACE FUNCTION uni360_private.cleaning_optimizer_input(work_date date, building_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  ), dated_windows as materialized (
    select v.worker_id,v.shift_start,v.shift_end
    from maintenance_api.worker_availability v
    where v.shift_start<tomorrow and v.shift_end>origin
      and lower(btrim(v.availability_status))='available'
      and lower(btrim(v.leave_status)) in ('none','rejected')
  ), available_windows as materialized (
    select worker_id,shift_start,shift_end from dated_windows
    union all
    select w.worker_id,
      (work_date+slot.starts) at time zone 'Asia/Kuala_Lumpur',
      (work_date+slot.ends) at time zone 'Asia/Kuala_Lumpur'
    from public.worker_profile w
    cross join (values
      ('morning',time '08:00',time '12:00'),
      ('morning',time '13:00',time '16:00'),
      ('afternoon',time '14:00',time '18:00'),
      ('afternoon',time '19:00',time '22:00')
    ) slot(shift,starts,ends)
    where w.fixed_shift=slot.shift and not exists (
      select 1 from dated_windows v where v.worker_id=w.worker_id
    )
  ), staff as materialized (
    select w.worker_id as id,a.full_name as name,lower(btrim(w.job_role)) as role,
      least(480,w.daily_work_limit_minutes) as capacity
    from public.worker_profile w join public.account a on a.user_id=w.worker_id
    where a.is_active and a.role='worker' and lower(btrim(w.employment_status))='active'
      and (work_date <> today or uni360_private.staff_on_duty(w.worker_id))
      and exists (select 1 from available_windows v where v.worker_id=w.worker_id)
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
      d.id as template_id,d.title,d.required_job_role,d.required_skill_id,d.cleaning_certification,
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
  ), requirements as (
    select distinct template_id,required_job_role,required_skill_id,cleaning_certification from windows
  ), template_eligibility as materialized (
    select w.template_id,
      array(select s.id from staff s
        where s.role=coalesce(nullif(lower(btrim(w.required_job_role)),''),'cleaner')
          and (w.required_skill_id is null or exists (select 1 from maintenance_api.worker_skill k
            where k.worker_id=s.id and k.skill_id=w.required_skill_id))
          and (nullif(btrim(w.cleaning_certification),'') is null or exists (
            select 1 from maintenance_api.worker_certification c where c.worker_id=s.id and c.verified
              and lower(btrim(c.certification_name))=lower(btrim(w.cleaning_certification))))
        order by s.id) as eligible
    from requirements w
  ), tasks as (
    select w.*,existing.id as existing_id,e.eligible
    from windows w join template_eligibility e on e.template_id=w.template_id
    left join public.preventive_work_order existing
      on existing.plan_id=w.plan_id and existing.occurrence_at=w.occurrence
    where existing.id is null or (existing.worker_id is null and existing.cancelled_at is null and existing.status='assigned')
  )
  select jsonb_build_object(
    'date',work_date,'origin',origin,
    'tasks',(select coalesce(jsonb_agg(jsonb_build_object(
      'id',t.schedule_id,'existing_id',t.existing_id,'template_id',t.template_id,'plan_id',t.plan_id,'facility_id',t.facility_id,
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
      ) order by v.shift_start,v.shift_end),'[]'::jsonb) from available_windows v
        where v.worker_id=s.id),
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
$function$;

notify pgrst, 'reload schema';

commit;
