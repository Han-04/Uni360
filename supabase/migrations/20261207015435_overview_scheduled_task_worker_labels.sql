begin;

create function uni360_private.overview_schedule_worker_labels()
returns table(worker_id uuid,full_name text,employee_id text)
language sql stable security definer set search_path='' as $$
  select a.user_id,a.full_name,a.employee_id
  from public.account a
  where a.role='worker' and (select public.can_manage_workforce());
$$;
revoke all on function uni360_private.overview_schedule_worker_labels()
  from public,anon,authenticated;
grant execute on function uni360_private.overview_schedule_worker_labels()
  to authenticated;

do $migration$
declare
  definition text := pg_get_functiondef('public.admin_overview_scheduled_tasks_page(date,text,integer)'::regprocedure);
  marker constant text := 'left join public.account a on a.user_id=o.worker_id';
begin
  if strpos(definition,marker)=0 then raise exception 'Expected overview worker join.'; end if;
  execute replace(definition,marker,
    'left join uni360_private.overview_schedule_worker_labels() a on a.worker_id=o.worker_id');
end;
$migration$;

commit;
