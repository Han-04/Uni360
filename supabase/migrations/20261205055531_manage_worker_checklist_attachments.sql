-- Keep attachment changes behind the existing worker and work-order lock checks.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.worker_work_order_action(uuid,text,integer,boolean,text,text)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  attach_branch constant text := '    when ''attach'' then';
  old_attachment_actions constant text := $old$      insert into maintenance_api.preventive_work_evidence(path, work_order_id, checklist_item_index)
      values (evidence_path, target_order, item_index) on conflict (path) do nothing;
    when 'remove_photo' then
      if evidence_path is null or evidence_path !~ (
        '^' || order_row.worker_id || '/' || target_order ||
        '/(camera-)?[0-9a-f]{32}[.](jpg|png|webp)$'
      ) then
        raise exception 'Choose a photo you attached to this work order.' using errcode = '23514';
      end if;$old$;
  new_attachment_actions constant text := $new$      if action = 'replace_evidence' then
        -- The existing RPC carries the original attachment path in notes for this action.
        if notes is null or evidence_path = notes or
            (right(evidence_path, 4) = '.mp4') <> (right(notes, 4) = '.mp4') then
          raise exception 'Choose a new capture of the same type.' using errcode = '23514';
        end if;
        update maintenance_api.preventive_work_evidence
        set path = evidence_path
        where work_order_id = target_order and path = notes
          and checklist_item_index is not distinct from item_index;
        if not found then
          raise exception 'This attachment has changed. Refresh the work order and try again.' using errcode = '23514';
        end if;
      else
        insert into maintenance_api.preventive_work_evidence(path, work_order_id, checklist_item_index)
        values (evidence_path, target_order, item_index) on conflict (path) do nothing;
      end if;
    when 'remove_photo', 'remove_evidence' then
      if evidence_path is null or evidence_path !~ (
        '^' || order_row.worker_id || '/' || target_order ||
        '/([0-9a-f]{32}[.](jpg|png|webp)|camera-[0-9a-f]{32}[.](jpg|png|webp|mp4))$'
      ) or (action = 'remove_photo' and right(evidence_path, 4) = '.mp4') then
        raise exception 'Choose an attachment you added to this work order.' using errcode = '23514';
      end if;$new$;
begin
  if length(original) - length(replace(original, attach_branch, '')) <> length(attach_branch)
     or length(original) - length(replace(original, old_attachment_actions, '')) <> length(old_attachment_actions) then
    raise exception 'Expected one set of existing attachment actions in %.', target;
  end if;
  execute replace(
    replace(original, attach_branch, '    when ''attach'', ''replace_evidence'' then'),
    old_attachment_actions,
    new_attachment_actions
  );
end;
$migration$;
