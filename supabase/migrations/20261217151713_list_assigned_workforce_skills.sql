create function uni360_private.assigned_workforce_skills()
returns table(skill_id uuid, skill_name text)
language sql stable security definer set search_path = '' as $$
  select s.skill_id, s.skill_name
  from public.skill s
  where (select public.can_manage_workforce())
    and exists (
      select 1 from maintenance_api.worker_skill ws
      join maintenance_api.worker_profile w on w.worker_id = ws.worker_id
      join public.account a on a.user_id = w.worker_id
      where ws.skill_id = s.skill_id and a.is_active and a.role = 'worker'
    );
$$;

create function public.assigned_workforce_skills()
returns table(skill_id uuid, skill_name text)
language sql stable security invoker set search_path = '' as $$
  select * from uni360_private.assigned_workforce_skills();
$$;
revoke all on function uni360_private.assigned_workforce_skills(), public.assigned_workforce_skills() from public, anon;
grant execute on function uni360_private.assigned_workforce_skills(), public.assigned_workforce_skills() to authenticated;
