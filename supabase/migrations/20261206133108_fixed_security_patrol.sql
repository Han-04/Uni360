begin;

create table uni360_private.fixed_patrol_config (
  singleton boolean primary key default true check (singleton),
  plan_id uuid not null references public.preventive_task_plan(id),
  checkpoints uuid[] not null check (cardinality(checkpoints)>0),
  enabled boolean not null default false
);
create table uni360_private.fixed_patrol_roster (
  worker_id uuid primary key references public.worker_profile(worker_id),
  shift_hour integer not null check (shift_hour in (0,8,16)),
  weekdays integer not null check (weekdays between 0 and 127 and bit_count(weekdays::bit(7))<=5)
);
create table uni360_private.fixed_patrol_week (
  monday date primary key check (extract(isodow from monday)=1),
  plan_id uuid not null references public.preventive_task_plan(id),
  published_at timestamptz not null default clock_timestamp()
);
create table uni360_private.fixed_patrol_duty (
  monday date not null references uni360_private.fixed_patrol_week(monday),
  worker_id uuid not null references public.worker_profile(worker_id),
  work_date date not null,
  starts timestamptz not null,
  ends timestamptz not null,
  break_start timestamptz,
  on_leave boolean not null,
  primary key (monday,worker_id,work_date)
);
create index fixed_patrol_duty_start on uni360_private.fixed_patrol_duty(monday,starts);
create table uni360_private.fixed_patrol_round (
  starts timestamptz primary key,
  monday date not null references uni360_private.fixed_patrol_week(monday),
  work_order_id uuid unique references public.preventive_work_order(id),
  reason text
);
create index fixed_patrol_round_week on uni360_private.fixed_patrol_round(monday,starts);

alter table uni360_private.fixed_patrol_config enable row level security;
alter table uni360_private.fixed_patrol_roster enable row level security;
alter table uni360_private.fixed_patrol_week enable row level security;
alter table uni360_private.fixed_patrol_duty enable row level security;
alter table uni360_private.fixed_patrol_round enable row level security;

create function uni360_private.fixed_patrol_template()
returns uuid language sql stable security invoker set search_path = '' as $$
  select d.id from maintenance_api.preventive_task_definition d
  where d.is_active and lower(btrim(d.title))='security patrol'
  order by d.id limit 1;
$$;

create function uni360_private.fixed_patrol_guard(guard_id uuid, template_id uuid)
returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (
    select from public.worker_profile w
    join public.account a on a.user_id=w.worker_id
    join maintenance_api.preventive_task_definition d on d.id=template_id
    where w.worker_id=guard_id and a.is_active and a.role='worker' and d.is_active
      and lower(btrim(w.employment_status))='active'
      and lower(btrim(w.job_role))=coalesce(nullif(lower(btrim(d.required_job_role)),''),'security guard')
      and (d.required_skill_id is null or exists (
        select from maintenance_api.worker_skill s
        where s.worker_id=w.worker_id and s.skill_id=d.required_skill_id
      ))
  );
$$;

create function uni360_private.fixed_patrol_hour_free(
  guard_id uuid, slot_start timestamptz, ignored_order uuid default null
)
returns boolean language sql stable security invoker set search_path = '' as $$
  select not exists (
    select from maintenance_api.worker_availability v where v.worker_id=guard_id
      and (lower(btrim(v.availability_status))='unavailable' or lower(btrim(v.leave_status))='approved')
      and v.shift_start<slot_start+interval '1 hour' and v.shift_end>slot_start
  ) and not exists (
    select from public.preventive_work_order o where o.worker_id=guard_id and o.cancelled_at is null
      and o.id is distinct from ignored_order
      and o.scheduled_for<slot_start+interval '1 hour' and o.due_at>slot_start
  ) and not exists (
    select from public.corrective_incident i where i.worker_id=guard_id
      and i.status in ('assigned','acknowledged','checked_in','in_progress')
      and i.due_at>slot_start and i.due_at-interval '1 hour'<slot_start+interval '1 hour'
  );
$$;

-- A bit in free_hours represents an available hour of this shift. Give each
-- guard a free break slot, preserving coverage where there are fewer options.
create function uni360_private.plan_fixed_patrol_shift(guards jsonb)
returns table(worker_id uuid, break_hour integer)
language plpgsql immutable set search_path = '' as $$
declare
  guard record;
  options jsonb := guards;
  chosen integer;
begin
  for guard in select g.* from jsonb_to_recordset(guards) g(id uuid,free_hours integer)
    order by bit_count(g.free_hours::bit(8)),g.id
  loop
    select h into chosen from generate_series(0,7) h
    where (guard.free_hours & (1<<h))<>0
    order by (select count(*) from jsonb_to_recordset(options) o(free_hours integer)
        where (o.free_hours & (1<<h))<>0) desc,abs(h-4),h
    limit 1;
    if chosen is not null then
      options := (select jsonb_agg(case when x->>'id'=guard.id::text
        then jsonb_set(x,'{free_hours}',to_jsonb((x->>'free_hours')::integer & ~(1<<chosen)))
        else x end) from jsonb_array_elements(options) x);
    end if;
    worker_id := guard.id;
    break_hour := chosen;
    return next;
  end loop;
end;
$$;

create function uni360_private.fixed_patrol_candidates(
  target_week date, slot_start timestamptz, template_id uuid, ignored_order uuid default null,
  excluded_worker uuid default null
)
returns setof uuid language sql stable security invoker set search_path = '' as $$
  select d.worker_id
  from uni360_private.fixed_patrol_duty d
  where d.monday=target_week and d.starts<=slot_start and d.ends>=slot_start+interval '1 hour'
    and not d.on_leave and d.break_start is not null and d.break_start<>slot_start
    and d.worker_id is distinct from excluded_worker
    and uni360_private.fixed_patrol_guard(d.worker_id,template_id)
    and uni360_private.fixed_patrol_hour_free(d.worker_id,slot_start,ignored_order)
    and (
      select coalesce(sum(extract(epoch from (least(o.due_at,d.ends)-greatest(o.scheduled_for,d.starts)))/60),0)
      from public.preventive_work_order o
      where o.worker_id=d.worker_id and o.cancelled_at is null and o.id is distinct from ignored_order
        and o.scheduled_for<d.ends and o.due_at>d.starts
    )+60<=least(420,(select w.daily_work_limit_minutes from public.worker_profile w where w.worker_id=d.worker_id))
  order by (
    select count(*) from public.preventive_work_order o
    where o.worker_id=d.worker_id and o.cancelled_at is null
      and o.scheduled_for>=d.starts and o.scheduled_for<d.ends
  ),d.worker_id;
$$;

create function uni360_private.save_fixed_patrol_route(checkpoint_ids uuid[], publish_enabled boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  template_id uuid;
  target_plan uuid;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  template_id := uni360_private.fixed_patrol_template();
  if template_id is null or publish_enabled is null or coalesce(cardinality(checkpoint_ids),0)=0
    or (select count(*) from public.preventive_facility f where f.id=any(checkpoint_ids)
      and uni360_private.preventive_facility_active(f.id)
      and exists (select from uni360_private.facility_work_qr q where q.facility_id=f.id))<>cardinality(checkpoint_ids) then
    raise exception 'Choose distinct active checkpoints with facility QR codes.' using errcode='23514';
  end if;
  select c.plan_id into target_plan from uni360_private.fixed_patrol_config c
  join public.preventive_task_plan p on p.id=c.plan_id
  where c.checkpoints=checkpoint_ids and p.task_definition_id=template_id and p.is_active;
  if target_plan is null then
    insert into public.preventive_task_plan(task_definition_id,campaign_name)
    values (template_id,'Fixed Security Patrol') returning id into target_plan;
    insert into maintenance_api.preventive_campaign_target (plan_id,facility_id)
    select target_plan,id from unnest(checkpoint_ids) id;
  end if;
  insert into uni360_private.fixed_patrol_config(singleton,plan_id,checkpoints,enabled)
  values (true,target_plan,checkpoint_ids,publish_enabled)
  on conflict(singleton) do update
    set plan_id=excluded.plan_id,checkpoints=excluded.checkpoints,enabled=excluded.enabled;
end;
$$;

create function uni360_private.save_fixed_patrol_roster(target_worker uuid, start_hour integer, workdays integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  if not uni360_private.fixed_patrol_guard(target_worker,uni360_private.fixed_patrol_template()) then
    raise exception 'Select an eligible security guard.' using errcode='23514';
  end if;
  if start_hour is null or start_hour not in (0,8,16) or workdays is null
     or workdays not between 0 and 127 or bit_count(workdays::bit(7))>5 then
    raise exception 'Choose a valid shift and at most five workdays (35 hours).' using errcode='23514';
  end if;
  insert into uni360_private.fixed_patrol_roster(worker_id,shift_hour,weekdays)
  values (target_worker,start_hour,workdays) on conflict(worker_id) do update
    set shift_hour=excluded.shift_hour,weekdays=excluded.weekdays;
end;
$$;

create function public.save_fixed_patrol_route(checkpoint_ids uuid[], publish_enabled boolean)
returns void language sql security invoker set search_path='' as $$
  select uni360_private.save_fixed_patrol_route(checkpoint_ids,publish_enabled);
$$;

create function public.save_fixed_patrol_roster(target_worker uuid,start_hour integer,workdays integer)
returns void language sql security invoker set search_path='' as $$
  select uni360_private.save_fixed_patrol_roster(target_worker,start_hour,workdays);
$$;

create function uni360_private.fixed_patrol_admin_summary(target_week date)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled',coalesce((select c.enabled from uni360_private.fixed_patrol_config c),false),
    'checkpoints',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,
      'path',uni360_private.preventive_facility_path(f.id),'active',uni360_private.preventive_facility_active(f.id))
      order by selected.position) from uni360_private.fixed_patrol_config c
      cross join lateral unnest(c.checkpoints) with ordinality selected(id,position)
      join public.preventive_facility f on f.id=selected.id),'[]'::jsonb),
    'suggested_checkpoints',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'path',f.name)
      order by route.position) from unnest(array[
        'TARUMT Arena','Block A','Block H','Red Bricks Cafeteria','Block K','Block D','Block P',
        'Block Q','Library','Block UA (Sports Complex)','Hostel Courtyard','Block SD','Block SA','VTAR Institute'
      ]) with ordinality route(name,position)
      join public.preventive_facility f on f.name=route.name and f.parent_id is null and f.is_active
      join uni360_private.facility_work_qr qr on qr.facility_id=f.id),'[]'::jsonb),
    'guards',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'name',a.full_name,
      'shift_hour',r.shift_hour,'weekdays',coalesce(r.weekdays,0)) order by a.full_name,a.user_id)
      from public.account a left join uni360_private.fixed_patrol_roster r on r.worker_id=a.user_id
      where uni360_private.fixed_patrol_guard(a.user_id,uni360_private.fixed_patrol_template())),'[]'::jsonb),
    'week',w.monday,'published_at',w.published_at,
    'rounds',coalesce((select jsonb_agg(jsonb_build_object('starts',p.starts,'worker',a.full_name,
      'reason',case when o.cancelled_at is not null then 'Cancelled'
        when o.worker_id is null then coalesce(p.reason,'Needs a guard') end) order by p.starts)
      from uni360_private.fixed_patrol_round p
      left join public.preventive_work_order o on o.id=p.work_order_id
      left join public.account a on a.user_id=o.worker_id and o.cancelled_at is null
      where p.monday=w.monday),'[]'::jsonb)
  )
  from (select 1) x left join lateral (
    select p.* from uni360_private.fixed_patrol_week p
    where target_week is null or p.monday=target_week order by p.monday desc limit 1
  ) w on true
  where public.can_manage_workforce();
$$;

create function public.fixed_patrol_admin_summary(target_week date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
  select uni360_private.fixed_patrol_admin_summary(target_week);
$$;

create function uni360_private.my_fixed_patrol_week()
returns jsonb language sql stable security definer set search_path='' as $$
  with clock as (
    select (now() at time zone 'Asia/Kuala_Lumpur')::date today
  ), schedule as (
    select w.monday from uni360_private.fixed_patrol_week w cross join clock c
    where w.monday=date_trunc('week',c.today::timestamp)::date
      or (extract(isodow from c.today)=7 and w.monday=c.today+1)
    order by w.monday desc limit 1
  )
  select jsonb_build_object('week',s.monday,'days',(
    select jsonb_agg(jsonb_build_object('date',s.monday+offset_day,
      'starts',d.starts,'ends',d.ends,'break_starts',d.break_start,
      'status',case when d.on_leave then 'On leave'
        when d.starts is null then 'Day off' else 'On duty' end)
      order by offset_day)
    from generate_series(0,6) offset_day left join uni360_private.fixed_patrol_duty d
      on d.monday=s.monday and d.work_date=s.monday+offset_day and d.worker_id=auth.uid()
  ))
  from schedule s where exists (
    select from uni360_private.fixed_patrol_roster r where r.worker_id=auth.uid()
  ) or exists (
    select from uni360_private.fixed_patrol_duty d where d.monday=s.monday and d.worker_id=auth.uid()
  );
$$;

create function public.my_fixed_patrol_week()
returns jsonb language sql stable security invoker set search_path='' as $$
  select uni360_private.my_fixed_patrol_week();
$$;

create function uni360_private.run_fixed_patrol_week(target_week date)
returns integer language plpgsql set search_path='' as $$
declare
  config uni360_private.fixed_patrol_config%rowtype;
  week_plan uuid;
  current_template uuid;
  day_index integer;
  work_day date;
  shift_hour integer;
  shift_starts timestamptz;
  round_hour integer;
  round_starts timestamptz;
  guards jsonb;
  chosen uuid;
  target_rule uuid;
  new_order uuid;
  targets_valid boolean;
  published integer := 0;
begin
  if not uni360_private.is_campus_cleaning_runner() then
    raise exception 'Database scheduler access required.' using errcode='42501';
  end if;
  if target_week is null or extract(isodow from target_week)<>1
     or target_week<=(now() at time zone 'Asia/Kuala_Lumpur')::date then
    raise exception 'Choose an upcoming Monday.' using errcode='23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  select * into config from uni360_private.fixed_patrol_config c where c.enabled;
  if not found or exists (select from uni360_private.fixed_patrol_week w where w.monday=target_week) then
    return 0;
  end if;
  week_plan := config.plan_id;
  select p.task_definition_id into strict current_template from public.preventive_task_plan p where p.id=week_plan;
  select p.is_active and d.is_active and not exists (
    select from unnest(config.checkpoints) id where not uni360_private.preventive_facility_active(id)
  ) into targets_valid from public.preventive_task_plan p
  join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id where p.id=week_plan;

  insert into uni360_private.fixed_patrol_week(monday,plan_id) values (target_week,week_plan);
  insert into uni360_private.fixed_patrol_duty(monday,worker_id,work_date,starts,ends,on_leave)
  select target_week,r.worker_id,target_week+n,shift.starts,shift.starts+interval '8 hours',exists (
    select from maintenance_api.worker_availability v where v.worker_id=r.worker_id
      and lower(btrim(v.leave_status))='approved'
      and v.shift_start<shift.starts+interval '8 hours' and v.shift_end>shift.starts
  )
  from uni360_private.fixed_patrol_roster r cross join generate_series(0,6) n
  cross join lateral (select ((target_week+n)::timestamp+make_interval(hours=>r.shift_hour))
    at time zone 'Asia/Kuala_Lumpur' as starts) shift
  where (r.weekdays & (1<<n))<>0 and uni360_private.fixed_patrol_guard(r.worker_id,current_template);

  for day_index in 0..6 loop
    work_day := target_week+day_index;
    for shift_hour in 0..2 loop
      shift_starts := (work_day::timestamp+make_interval(hours=>shift_hour*8)) at time zone 'Asia/Kuala_Lumpur';
      select coalesce(jsonb_agg(jsonb_build_object('id',d.worker_id,'free_hours',coalesce((
        select sum(1<<hour) from generate_series(0,7) hour
        where uni360_private.fixed_patrol_hour_free(d.worker_id,shift_starts+make_interval(hours=>hour))
      ),0))),'[]'::jsonb) into guards
      from uni360_private.fixed_patrol_duty d where d.monday=target_week
        and d.starts=shift_starts and not d.on_leave;

      update uni360_private.fixed_patrol_duty d set break_start=shift_starts+make_interval(hours=>b.break_hour)
      from uni360_private.plan_fixed_patrol_shift(guards) b
      where d.monday=target_week and d.starts=shift_starts and d.worker_id=b.worker_id;

      for round_hour in 0..7 loop
        round_starts := shift_starts+make_interval(hours=>round_hour);
        chosen := null;
        new_order := null;
        if targets_valid then
          select * into chosen from uni360_private.fixed_patrol_candidates(target_week,round_starts,current_template) limit 1;
        end if;
        if chosen is not null then
          insert into public.preventive_schedule as s (plan_id,frequency,starts_on,ends_on,local_time,duration_minutes)
          values (week_plan,'daily',work_day,work_day,(round_starts at time zone 'Asia/Kuala_Lumpur')::time,60)
          on conflict(plan_id,frequency,starts_on,local_time) do update set ends_on=excluded.ends_on
          returning id into target_rule;
          begin
            insert into public.preventive_work_order(schedule_id,worker_id,occurrence_at,scheduled_for,due_at)
            values (target_rule,chosen,round_starts,round_starts,round_starts+interval '1 hour') returning id into new_order;
            insert into uni360_private.work_order_checkpoint_order(work_order_id,facilities)
            values (new_order,config.checkpoints);
            published := published+1;
          exception when check_violation or exclusion_violation then
            new_order := null;
          end;
        end if;
        insert into uni360_private.fixed_patrol_round(starts,monday,work_order_id,reason)
        values (round_starts,target_week,new_order,case when new_order is not null then null
          when not coalesce(targets_valid,false) then 'Route has an inactive checkpoint or template'
          else 'No eligible guard available' end);
      end loop;
    end loop;
  end loop;

  insert into maintenance_api.preventive_notification(recipient_id,title,message)
  select distinct d.worker_id,'Weekly security roster',
    'Your roster for the week of '||to_char(target_week,'DD Mon YYYY')||' is available in My tasks.'
  from uni360_private.fixed_patrol_duty d where d.monday=target_week;
  if published<168 then
    insert into maintenance_api.preventive_notification(recipient_id,title,message)
    select a.user_id,'Security patrol coverage gaps',
      (168-published)||' rounds need attention for the week of '||to_char(target_week,'DD Mon YYYY')||'. Open Fixed Security Patrol.'
    from public.account a where a.is_active and a.role in ('administrator','super_administrator');
  end if;
  return published;
end;
$$;

-- Only a fixed patrol backed by its published duty roster may work through
-- the standard noon lunch window. Other preventive work keeps its rule.
create or replace function uni360_private.protect_preventive_lunch() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  patrol_week date;
  template_id uuid;
begin
  if tg_op='UPDATE' and (new.worker_id,new.scheduled_for,new.due_at,new.cancelled_at,new.schedule_id)
    is not distinct from (old.worker_id,old.scheduled_for,old.due_at,old.cancelled_at,old.schedule_id) then
    return new;
  end if;
  if new.worker_id is null or new.cancelled_at is not null then return new; end if;
  select w.monday,p.task_definition_id into patrol_week,template_id
  from public.preventive_schedule s join public.preventive_task_plan p on p.id=s.plan_id
  left join uni360_private.fixed_patrol_week w on w.plan_id=p.id and
    (new.occurrence_at at time zone 'Asia/Kuala_Lumpur')::date between w.monday and w.monday+6
  where s.id=new.schedule_id and p.campaign_name='Fixed Security Patrol'
    and exists (select from uni360_private.fixed_patrol_week owned where owned.plan_id=p.id);
  if found then
    if patrol_week is null or new.scheduled_for<>new.occurrence_at
      or new.due_at<>new.scheduled_for+interval '1 hour' or not exists (
        select from uni360_private.fixed_patrol_candidates(patrol_week,new.scheduled_for,template_id,new.id) g(id)
        where g.id=new.worker_id
      ) then
      raise exception 'Fixed patrol needs an eligible on-duty guard outside their scheduled break.' using errcode='23514';
    end if;
  elsif uni360_private.preventive_overlaps_lunch(new.scheduled_for,new.due_at) then
    raise exception 'Preventive assignments must fit outside lunch (12:00 PM to 1:00 PM Malaysia time).'
      using errcode='23514';
  end if;
  return new;
end;
$$;

alter function uni360_private.leave_replacement(uuid,uuid) rename to standard_leave_replacement;
create function uni360_private.leave_replacement(target_order uuid,absent_worker uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select case when r.work_order_id is not null then (
    select * from uni360_private.fixed_patrol_candidates(r.monday,o.scheduled_for,p.task_definition_id,o.id,absent_worker)
    where o.scheduled_for>=now() limit 1
  ) else uni360_private.standard_leave_replacement(target_order,absent_worker) end
  from public.preventive_work_order o join public.preventive_task_plan p on p.id=o.plan_id
  left join uni360_private.fixed_patrol_round r on r.work_order_id=o.id where o.id=target_order;
$$;

create function uni360_private.notify_fixed_patrol_gap()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if old.worker_id is not null and (new.worker_id is null or new.cancelled_at is not null)
    and old.cancelled_at is null and new.scheduled_for>=now()
    and exists (select from uni360_private.fixed_patrol_round r where r.work_order_id=new.id) then
    insert into maintenance_api.preventive_notification(recipient_id,work_order_id,title,message)
    select a.user_id,new.id,'Security patrol coverage gap',
      to_char(new.scheduled_for at time zone 'Asia/Kuala_Lumpur','DD Mon YYYY HH24:MI')||' Malaysia time needs coverage.'
    from public.account a where a.is_active and a.role in ('administrator','super_administrator');
  end if;
  return new;
end;
$$;
create trigger notify_fixed_patrol_gap after update of worker_id,cancelled_at
on public.preventive_work_order for each row execute function uni360_private.notify_fixed_patrol_gap();

revoke all on function uni360_private.fixed_patrol_template(),
  uni360_private.fixed_patrol_guard(uuid,uuid),uni360_private.fixed_patrol_hour_free(uuid,timestamptz,uuid),
  uni360_private.plan_fixed_patrol_shift(jsonb),
  uni360_private.fixed_patrol_candidates(date,timestamptz,uuid,uuid,uuid),
  uni360_private.run_fixed_patrol_week(date),uni360_private.notify_fixed_patrol_gap(),
  uni360_private.standard_leave_replacement(uuid,uuid),uni360_private.leave_replacement(uuid,uuid),
  uni360_private.fixed_patrol_admin_summary(date),uni360_private.my_fixed_patrol_week(),
  public.fixed_patrol_admin_summary(date),public.my_fixed_patrol_week(),
  uni360_private.save_fixed_patrol_route(uuid[],boolean),uni360_private.save_fixed_patrol_roster(uuid,integer,integer),
  public.save_fixed_patrol_route(uuid[],boolean),public.save_fixed_patrol_roster(uuid,integer,integer)
  from public,anon,authenticated;
grant execute on function uni360_private.fixed_patrol_admin_summary(date),uni360_private.my_fixed_patrol_week(),
  public.fixed_patrol_admin_summary(date),public.my_fixed_patrol_week(),
  uni360_private.save_fixed_patrol_route(uuid[],boolean),uni360_private.save_fixed_patrol_roster(uuid,integer,integer),
  public.save_fixed_patrol_route(uuid[],boolean),public.save_fixed_patrol_roster(uuid,integer,integer)
  to authenticated;

-- Sunday 00:00 UTC is Sunday 08:00 in Kuala Lumpur.
select cron.schedule('uni360-fixed-security-patrol','0 0 * * 0',
  $job$select uni360_private.run_fixed_patrol_week(
    date_trunc('week',now() at time zone 'Asia/Kuala_Lumpur')::date+7
  )$job$);
notify pgrst,'reload schema';
commit;
