create or replace function uni360_private.staff_on_duty(staff uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.account a
    where a.user_id = staff and a.is_active and a.role = 'worker'
      and a.employee_id ~ '^ROBOTSTAFF-(0[1-9]|10)$'
  ) or exists (
    select 1 from uni360_private.staff_attendance
    where staff_id = staff and work_day = (now() at time zone 'Asia/Kuala_Lumpur')::date
      and clock_out is null
  );
$$;
revoke all on function uni360_private.staff_on_duty(uuid) from public, anon, authenticated;
