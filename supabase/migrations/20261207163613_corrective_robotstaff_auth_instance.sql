update auth.users u
set instance_id = '00000000-0000-0000-0000-000000000000'::uuid, updated_at = now()
from public.account a
where a.user_id = u.id and a.role = 'worker'
  and a.employee_id in ('ROBOTSTAFF-01','ROBOTSTAFF-02','ROBOTSTAFF-03','ROBOTSTAFF-04','ROBOTSTAFF-05')
  and u.instance_id is null;
