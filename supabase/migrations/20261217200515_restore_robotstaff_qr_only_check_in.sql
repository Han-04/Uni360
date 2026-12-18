-- Keep RobotStaff 01–10 eligible for QR-only check-in after employment status sync.
create or replace function uni360_private.corrective_demo_qr_only()
returns boolean
language sql stable security invoker
set search_path = ''
as $$
  select exists (
    select 1
    from public.account a
    join public.worker_profile w on w.worker_id = a.user_id
    where a.user_id = auth.uid()
      and a.role = 'worker'
      and a.is_active
      and a.employee_id ~ '^ROBOTSTAFF-(0[1-9]|10)$'
  );
$$;

revoke all on function uni360_private.corrective_demo_qr_only() from public, anon, authenticated;
