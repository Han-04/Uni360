-- Allow camera evidence on in-progress orders before the separate campus check.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.worker_work_order_action(uuid,text,integer,boolean,text,text)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  legacy_pattern constant text := $pattern$/[0-9a-f]{32}\.(jpg|png|webp)$$pattern$;
  evidence_pattern constant text :=
    $pattern$/([0-9a-f]{32}\.(jpg|png|webp)|camera-[0-9a-f]{32}\.(jpg|png|webp|mp4))$$pattern$;
begin
  if length(original) - length(replace(original, legacy_pattern, '')) <> length(legacy_pattern) then
    raise exception 'Expected one evidence path check in %.', target;
  end if;
  execute replace(
    replace(
      replace(original, legacy_pattern, evidence_pattern),
      'Upload a photo for this work order before attaching it.',
      'Upload a photo or video for this work order before attaching it.'
    ),
    'Upload at least one evidence photo before submitting.',
    'Attach at least one evidence photo or video before submitting.'
  );
end;
$migration$;
