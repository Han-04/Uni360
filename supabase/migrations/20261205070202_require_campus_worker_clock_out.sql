-- Use the same validated GPS fix for both worker attendance actions.
do $migration$
declare
  target constant regprocedure :=
    'uni360_private.staff_campus_clock(text,double precision,double precision,double precision,timestamptz)'::regprocedure;
  original constant text := pg_get_functiondef(target);
  old_condition constant text := $old$action = 'verify' or (action = 'in' and staff_role = 'worker')$old$;
  new_condition constant text := $new$action = 'verify' or (action in ('in', 'out') and staff_role = 'worker')$new$;
begin
  if length(original) - length(replace(original, old_condition, '')) <> length(old_condition) then
    raise exception 'Expected one worker location check in %.', target;
  end if;
  execute replace(original, old_condition, new_condition);
end;
$migration$;
