-- Reuse the worker action's ownership, status, date and row-lock checks.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.worker_work_order_action(uuid,text,integer,boolean,text,text)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  marker constant text := '    when ''submit'' then';
  remove_photo constant text := $branch$    when 'remove_photo' then
      if evidence_path is null or evidence_path !~ (
        '^' || order_row.worker_id || '/' || target_order ||
        '/(camera-)?[0-9a-f]{32}[.](jpg|png|webp)$'
      ) then
        raise exception 'Choose a photo you attached to this work order.' using errcode = '23514';
      end if;
      delete from maintenance_api.preventive_work_evidence
      where work_order_id = target_order and path = evidence_path;
$branch$;
begin
  if length(original) - length(replace(original, marker, '')) <> length(marker) then
    raise exception 'Expected one submission branch in %.', target;
  end if;
  execute replace(original, marker, remove_photo || marker);
end;
$migration$;
