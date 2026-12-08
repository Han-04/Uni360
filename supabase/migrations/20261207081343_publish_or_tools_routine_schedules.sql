-- Keep the existing work-order validators and the normal draft history.
do $migration$
declare
  source text;
  patch record;
begin
  source := pg_get_functiondef('uni360_private.publish_cleaning_optimizer(date,uuid[],text,jsonb,uuid[])'::regprocedure);
  source := replace(source,
    'FUNCTION uni360_private.publish_cleaning_optimizer(work_date date, building_ids uuid[], reviewed_revision text, assignments jsonb, rule_ids uuid[])',
    'FUNCTION uni360_private.publish_maintenance_optimizer(work_date date, reviewed_revision text, assignments jsonb, schedule_kind text)');
  if strpos(source,'FUNCTION uni360_private.publish_maintenance_optimizer(')=0 then
    raise exception 'Unexpected optimizer publishing signature';
  end if;
  execute replace(source,
    'snapshot := uni360_private.cleaning_optimizer_input(work_date,building_ids,rule_ids);',
    'select input into snapshot from public.maintenance_optimizer_inputs(schedule_kind,work_date,work_date) input;');

  for patch in select * from (values
    ('public.store_saved_cleaning_draft(uuid,date,jsonb)', 'Fixed campus drafts are generated automatically.'),
    ('public.publish_saved_cleaning_draft(uuid)', 'Fixed campus drafts are published automatically.')
  ) as changes(signature,old_message)
  loop
    source := pg_get_functiondef(patch.signature::regprocedure);
    if strpos(source,patch.old_message)=0 then raise exception 'Unexpected fixed draft guard'; end if;
    execute regexp_replace(source,
      'if not uni360_private.is_campus_cleaning_runner\(\) and exists \([^;]+'
      || replace(patch.old_message,'.','\.') || ''' using errcode=''42501''; end if;', '');
  end loop;
end;
$migration$;

revoke all on function uni360_private.publish_maintenance_optimizer(date,text,jsonb,text) from public,anon,authenticated;

create or replace function public.patrol_optimizer_input(target_week date)
returns jsonb language sql stable security invoker set search_path='' as $$
  with source as materialized (select uni360_private.patrol_optimizer_input(target_week) as snapshot)
  select snapshot||jsonb_build_object('revision',md5(snapshot::text)) from source;
$$;

-- Check the reviewed rota and breaks against the same input used by CP-SAT.
create function uni360_private.validate_patrol_optimizer_draft(target_week date, reviewed jsonb)
returns void language plpgsql security invoker set search_path='' as $$
declare
  snapshot jsonb := public.patrol_optimizer_input(target_week);
begin
  if snapshot->>'revision' is distinct from reviewed->>'revision' then
    raise exception 'The patrol roster or bookings changed. Generate a new draft.' using errcode='23514';
  end if;
  if jsonb_typeof(reviewed->'assignments') is distinct from 'array'
    or jsonb_typeof(reviewed->'breaks') is distinct from 'array'
    or not coalesce((snapshot->>'route_ready')::boolean,false) then
    raise exception 'Save an active patrol route and generate a new draft.' using errcode='23514';
  end if;

  if exists (
    with duties as (
      select * from jsonb_to_recordset(snapshot->'duties')
        d(worker_id uuid,first_round int,on_leave boolean,free_hours int,patrol_limit int)
      where not d.on_leave and d.free_hours<>0
    ), breaks as (
      select * from jsonb_to_recordset(reviewed->'breaks') b(worker_id uuid,first_round int,round int)
    ), rounds as (
      select * from jsonb_to_recordset(reviewed->'assignments') r(worker_id uuid,round int)
    )
    select 1 from duties d left join breaks b using(worker_id,first_round)
      group by d.worker_id,d.first_round having count(b.round)<>1
    union all
    select 1 from breaks b left join duties d using(worker_id,first_round)
      where d.worker_id is null or b.round is null or b.round not between d.first_round and d.first_round+7
        or (d.free_hours & (1<<(b.round-d.first_round)))=0
    union all
    select 1 from rounds r left join duties d on d.worker_id=r.worker_id
      and r.round between d.first_round and d.first_round+7
      left join breaks b on b.worker_id=d.worker_id and b.first_round=d.first_round
      where d.worker_id is null or r.round=b.round
        or (d.free_hours & (1<<(r.round-d.first_round)))=0
    union all
    select 1 from rounds r group by r.round having count(*)>1
    union all
    select 1 from rounds r join duties d on d.worker_id=r.worker_id
      and r.round between d.first_round and d.first_round+7
      group by d.worker_id,d.first_round,d.patrol_limit having count(*)>least(4,d.patrol_limit)
    union all
    select 1 from rounds a join rounds b on a.worker_id=b.worker_id and b.round=a.round+1 and a.round/8=b.round/8
  ) then
    raise exception 'The patrol assignments or breaks are invalid. Generate a new draft.' using errcode='23514';
  end if;
end;
$$;
revoke all on function uni360_private.validate_patrol_optimizer_draft(date,jsonb) from public,anon,authenticated;

-- Reuse the roster, work-order, checkpoint and notification writes from the
-- weekly publisher, substituting the validated CP-SAT choices.
do $migration$
declare
  source text := pg_get_functiondef('uni360_private.run_fixed_patrol_week(date)'::regprocedure);
  patch record;
begin
  for patch in select * from (values
    ('FUNCTION uni360_private.run_fixed_patrol_week(target_week date)',
      'FUNCTION uni360_private.publish_patrol_optimizer_week(target_week date, reviewed jsonb)'),
    ('if not uni360_private.is_campus_cleaning_runner() then','if not public.can_manage_workforce() then'),
    ('Database scheduler access required.','Administrator access required.'),
    ('  select * into config from uni360_private.fixed_patrol_config c where c.enabled;',
      '  perform uni360_private.validate_patrol_optimizer_draft(target_week,reviewed);
  select * into config from uni360_private.fixed_patrol_config;'),
    ('  guards jsonb;',''),
    ('      update uni360_private.fixed_patrol_duty d set break_start=shift_starts+make_interval(hours=>b.break_hour)
      from uni360_private.plan_fixed_patrol_shift(guards) b
      where d.monday=target_week and d.starts=shift_starts and d.worker_id=b.worker_id;',
      '      update uni360_private.fixed_patrol_duty d set break_start=shift_starts+make_interval(hours=>b.round-b.first_round)
      from jsonb_to_recordset(reviewed->''breaks'') b(worker_id uuid, first_round int, round int)
      where b.first_round=day_index*24+shift_hour*8
        and d.monday=target_week and d.starts=shift_starts and d.worker_id=b.worker_id;'),
    ('          select * into chosen from uni360_private.fixed_patrol_candidates(target_week,round_starts,current_template) limit 1;',
      '          select a.worker_id into chosen
          from jsonb_to_recordset(reviewed->''assignments'') a(worker_id uuid,round int)
          where a.round=day_index*24+shift_hour*8+round_hour;')
  ) as changes(old_text,new_text)
  loop
    if strpos(source,patch.old_text)=0 then raise exception 'Unexpected patrol publisher definition: %',patch.old_text; end if;
    source := replace(source,patch.old_text,patch.new_text);
  end loop;
  source := regexp_replace(source,
    '      select coalesce\(jsonb_agg\(jsonb_build_object\(''id'',d.worker_id,''free_hours'',[^;]+into guards[^;]+;',
    '');
  if strpos(source,'into guards')>0 then raise exception 'Unexpected patrol break query'; end if;
  execute source;
end;
$migration$;
revoke all on function uni360_private.publish_patrol_optimizer_week(date,jsonb) from public,anon,authenticated;

create function uni360_private.publish_routine_assignments(draft jsonb)
returns integer language plpgsql security definer set search_path='' as $$
declare
  kind text := draft->>'schedule_kind';
  day jsonb;
  planned_day date;
  fixed_id uuid;
  stored jsonb;
  published integer := 0;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(360,2);
  if kind='patrol' then
    return uni360_private.publish_patrol_optimizer_week((draft->>'week')::date,draft);
  end if;
  if kind is null or kind not in ('campus_cleaning','weekly','monthly')
    or jsonb_typeof(draft->'days') is distinct from 'array'
    or jsonb_array_length(draft->'days') not between 1 and 31
    or (select count(distinct daily->>'date') from jsonb_array_elements(draft->'days') daily)<>jsonb_array_length(draft->'days') then
    raise exception 'Generate a valid routine draft before publishing.' using errcode='23514';
  end if;
  if kind='campus_cleaning' then
    select id into strict fixed_id from uni360_private.saved_cleaning_schedule where is_fixed;
  end if;
  for day in select * from jsonb_array_elements(draft->'days')
  loop
    planned_day := (day->>'date')::date;
    if jsonb_typeof(day->'assignments') is distinct from 'array'
      or planned_day is null or not isfinite(planned_day) or planned_day<(now() at time zone 'Asia/Kuala_Lumpur')::date then
      raise exception 'The routine draft contains an invalid work date or assignments.' using errcode='23514';
    end if;
    if jsonb_array_length(day->'assignments')=0 then continue; end if;
    if kind='campus_cleaning' then
      if extract(isodow from planned_day)=7 or exists (
        select from uni360_private.saved_cleaning_draft d where d.saved_schedule_id=fixed_id
          and d.work_date=planned_day and d.published_at is not null
      ) then raise exception 'Select an unpublished Monday–Saturday cleaning date.' using errcode='23514'; end if;
      stored := public.store_saved_cleaning_draft(fixed_id,planned_day,day);
      published := published+public.publish_saved_cleaning_draft((stored->>'id')::uuid);
    else
      published := published+uni360_private.publish_maintenance_optimizer(
        planned_day,day->>'revision',day->'assignments',kind);
    end if;
  end loop;
  return published;
end;
$$;

create function public.publish_routine_assignments(draft jsonb)
returns integer language sql security invoker set search_path='' as $$
  select uni360_private.publish_routine_assignments(draft);
$$;
revoke all on function uni360_private.publish_routine_assignments(jsonb),public.publish_routine_assignments(jsonb)
  from public,anon,authenticated;
grant execute on function uni360_private.publish_routine_assignments(jsonb),public.publish_routine_assignments(jsonb)
  to authenticated;
