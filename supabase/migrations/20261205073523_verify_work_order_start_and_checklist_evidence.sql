begin;

do $migration$
declare
  action_target constant regprocedure :=
    'uni360_private.worker_work_order_action(uuid,text,integer,boolean,text,text)'::regprocedure;
  campus_target constant regprocedure :=
    'uni360_private.preventive_campus_action(uuid,text,double precision,double precision,double precision,timestamptz,text,text)'::regprocedure;
  actions text := pg_get_functiondef(action_target);
  campus text := pg_get_functiondef(campus_target);
  marker text;
  patches constant text[][] := array[
    array[$old$  -- Use the same lock as Corrective dispatch and check-in before locking the
  -- work-order row. This makes simultaneous starts see the other reservation.
  if action = 'start' then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;
  select * into order_row$old$,
          $new$  select * into order_row$new$],
    array[$old$  if action = 'start' and order_row.status in ('assigned', 'in_progress') then
    update public.preventive_work_order
      set status = 'in_progress', started_at = coalesce(started_at, now()) where id = target_order;
    return 'in_progress';
  end if;$old$,
          $new$  if action = 'start' then
    raise exception 'Verify your campus location to start the task.' using errcode = '23514';
  end if;$new$],
    array[$old$      update public.preventive_work_order
        set checked_items = array($old$,
          $new$      if item_checked and not exists (
        select 1 from maintenance_api.preventive_work_evidence e
        where e.work_order_id = target_order and e.checklist_item_index = item_index
      ) then
        raise exception 'Please provide the evidence.' using errcode = '23514';
      end if;
      update public.preventive_work_order
        set checked_items = array($new$],
    array[$old$  order_row public.preventive_work_order%rowtype;$old$,
          $new$  order_row public.preventive_work_order%rowtype;
  removed_index integer;$new$],
    array[$old$      delete from maintenance_api.preventive_work_evidence
      where work_order_id = target_order and path = evidence_path;$old$,
          $new$      delete from maintenance_api.preventive_work_evidence
      where work_order_id = target_order and path = evidence_path
      returning checklist_item_index into removed_index;
      if removed_index is not null and not exists (
        select 1 from maintenance_api.preventive_work_evidence e
        where e.work_order_id = target_order and e.checklist_item_index = removed_index
      ) then
        update public.preventive_work_order
        set checked_items = array_remove(checked_items, removed_index)
        where id = target_order and removed_index = any(checked_items);
      end if;$new$]
  ];
  patch text[];
  start_guard constant text := $old$  if action = 'submit' and order_row.status = 'submitted' then return 'submitted'; end if;$old$;
  verified_start constant text := $new$  if action = 'start' and order_row.status in ('assigned', 'in_progress') then
    perform uni360_private.require_tar_umt_fix(latitude, longitude, accuracy, fix_at);
    update public.preventive_work_order
    set status = 'in_progress', started_at = coalesce(started_at, now()), location_verified_at = now()
    where id = target_order;
    return 'in_progress';
  end if;
$new$;
begin
  foreach patch slice 1 in array patches loop
    marker := patch[1];
    if length(actions) - length(replace(actions, marker, '')) <> length(marker) then
      raise exception 'Expected one worker action matching % in %.', marker, action_target;
    end if;
    actions := replace(actions, marker, patch[2]);
  end loop;
  execute actions;

  marker := '  select * into order_row from public.preventive_work_order o';
  if length(campus) - length(replace(campus, marker, '')) <> length(marker)
      or length(campus) - length(replace(campus, start_guard, '')) <> length(start_guard) then
    raise exception 'Expected one start insertion point in %.', campus_target;
  end if;
  -- Keep the same advisory-lock order as Corrective and work-order assignment.
  campus := replace(campus, marker,
    '  if action = ''start'' then perform pg_catalog.pg_advisory_xact_lock(360, 2); end if;' || chr(10) || marker);
  execute replace(campus, start_guard, verified_start || start_guard);
end;
$migration$;

create or replace function uni360_private.require_preventive_submission_evidence()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'submitted' and new.status = 'in_progress' then
    new.location_verified_at := null;
  end if;
  if new.status = 'submitted' and old.status is distinct from new.status then
    if new.location_verified_at is distinct from now() then
      raise exception 'Verify your campus location before submitting.' using errcode = '23514';
    end if;
    if exists (
      select 1 from generate_series(0, cardinality(new.checklist) - 1) as step(item_index)
      where not exists (
        select 1 from maintenance_api.preventive_work_evidence e
        where e.work_order_id = new.id and e.checklist_item_index = step.item_index
      )
    ) then
      raise exception 'Attach a photo or video to each checklist item before submitting.' using errcode = '23514';
    end if;
    if not exists (
      select 1 from maintenance_api.preventive_work_evidence e
      where e.work_order_id = new.id and split_part(e.path, '/', 3) like 'camera-%'
    ) then
      raise exception 'Capture an evidence photo or video with the in-app camera before submitting.' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

commit;
