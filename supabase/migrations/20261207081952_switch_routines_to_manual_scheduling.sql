-- The admin reviews named assignments before publishing.
do $migration$
declare
  source text := pg_get_functiondef('uni360_private.patrol_optimizer_input(date)'::regprocedure);
  field constant text := 'select d.worker_id,d.first_round,';
begin
  if strpos(source,field)=0 then raise exception 'Unexpected patrol input definition'; end if;
  execute replace(source,field,field||
    '(select a.full_name from public.account a where a.user_id=d.worker_id) as worker_name,');
end;
$migration$;

-- Retain the existing job definitions for a reversible cutover.
select pg_catalog.pg_advisory_xact_lock(360,2);
select cron.alter_job(jobid,active=>false)
from cron.job
where active and (jobname like 'uni360-weekly-campus-cleaning%'
  or jobname in ('uni360-fixed-security-patrol','uni360-monthly-arena-maintenance'));
update uni360_private.fixed_patrol_config set enabled=false where enabled;
