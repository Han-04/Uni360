begin;

alter table uni360_data.maintenance_evidence
  add column checklist_item_index integer,
  add constraint evidence_checklist_item_index_valid check (
    checklist_item_index is null
    or (record_kind = 'preventive_work_evidence' and checklist_item_index >= 0)
  );

create or replace view maintenance_api.preventive_work_evidence
  with (security_invoker = true) as
  select path, work_order_id, created_at, record_kind, checklist_item_index
  from uni360_data.maintenance_evidence
  where record_kind = 'preventive_work_evidence'
  with local check option;

-- Older app versions can still attach evidence without a checklist index.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.worker_work_order_action(uuid,text,integer,boolean,text,text)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  marker constant text := $old$      insert into maintenance_api.preventive_work_evidence(path, work_order_id)
      values (evidence_path, target_order) on conflict (path) do nothing;$old$;
  replacement constant text := $new$      if item_index is not null and (item_index < 0 or item_index >= cardinality(order_row.checklist)) then
        raise exception 'Choose a valid checklist item for the attachment.' using errcode = '23514';
      end if;
      insert into maintenance_api.preventive_work_evidence(path, work_order_id, checklist_item_index)
      values (evidence_path, target_order, item_index) on conflict (path) do nothing;$new$;
begin
  if length(original) - length(replace(original, marker, '')) <> length(marker) then
    raise exception 'Expected one evidence insert in %.', target;
  end if;
  execute replace(original, marker, replacement);
end;
$migration$;

notify pgrst, 'reload schema';

commit;
