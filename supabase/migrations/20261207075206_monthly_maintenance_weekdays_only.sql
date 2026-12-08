-- Service dates follow their calendar day where possible. A weekend is
-- brought forward to Friday, unless that would leave the service month.
create function uni360_private.monthly_maintenance_service_date(service_month date, anchor date)
returns date language sql immutable strict security invoker set search_path='' as $$
  with month_start as (
    select date_trunc('month',service_month::timestamp)::date as first_day
  ), calendar as (
    select first_day + least(extract(day from anchor)::int,
      extract(day from first_day+interval '1 month'-interval '1 day')::int)-1 as due
    from month_start
  )
  select case extract(isodow from due)
    when 6 then due+case when extract(day from due)=1 then 2 else -1 end
    when 7 then due+case when extract(day from due)<=2 then 1 else -2 end
    else due
  end from calendar;
$$;
revoke all on function uni360_private.monthly_maintenance_service_date(date,date) from public,anon,authenticated;
grant execute on function uni360_private.monthly_maintenance_service_date(date,date) to authenticated;

do $change$
declare
  patch record;
  source text;
begin
  for patch in select * from (values
    ('uni360_private.generate_monthly_maintenance(date)',
      'work_date>=s.starts_on',
      'work_date>=uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on)'),
    ('uni360_private.generate_monthly_maintenance(date)',
      'extract(day from work_date)=extract(day from s.starts_on)',
      'work_date=uni360_private.monthly_maintenance_service_date(work_date,s.starts_on)'),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)',
      'where requested is null and p.is_active',
      'left join uni360_private.monthly_maintenance_rule monthly on monthly.schedule_id=s.id
      where requested is null and p.is_active'),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)',
      'work_date >= s.starts_on',
      'work_date >= case when monthly.schedule_id is not null
          then uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on) else s.starts_on end'),
    ('uni360_private.assign_preventive_day(date,uuid,jsonb,jsonb,jsonb)',
      'or (s.frequency = ''monthly'' and case when s.fixed_monthly_interval',
      'or (s.frequency = ''monthly'' and case
            when monthly.schedule_id is not null then work_date=uni360_private.monthly_maintenance_service_date(work_date,s.starts_on)
            when s.fixed_monthly_interval'),
    ('public.monthly_maintenance_rules(uuid,integer)',
      'select f.path,s.starts_on,s.local_time',
      'select f.path,uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on) as starts_on,s.local_time'),
    ('public.monthly_maintenance_rules(uuid,integer)',
      'order by s.starts_on,s.local_time',
      'order by uni360_private.monthly_maintenance_service_date(s.starts_on,s.starts_on),s.local_time')
  ) as changes(signature,old_text,new_text)
  loop
    source := pg_get_functiondef(patch.signature::regprocedure);
    if strpos(source,patch.old_text)=0 then
      raise exception 'Unexpected routine definition for %: %',patch.signature,patch.old_text;
    end if;
    execute replace(source,patch.old_text,patch.new_text);
  end loop;
end;
$change$;

select pg_catalog.pg_advisory_xact_lock(360,2);
with weekend_orders as (
  select o.id, o.occurrence_at as old_occurrence,
    (uni360_private.monthly_maintenance_service_date(
       (o.occurrence_at at time zone 'Asia/Kuala_Lumpur')::date,s.starts_on
     )+s.local_time) at time zone 'Asia/Kuala_Lumpur' as next_occurrence
  from public.preventive_work_order o
  join uni360_private.monthly_maintenance_rule l on l.schedule_id=o.schedule_id
  join public.preventive_schedule s on s.id=l.schedule_id and s.frequency='monthly'
  where o.cancelled_at is null and o.worker_id is null and o.status='assigned'
    and o.occurrence_at>now()
    and extract(isodow from o.occurrence_at at time zone 'Asia/Kuala_Lumpur')>5
)
update public.preventive_work_order o
set occurrence_at=w.next_occurrence,
    scheduled_for=w.next_occurrence+(o.scheduled_for-w.old_occurrence),
    due_at=w.next_occurrence+(o.due_at-w.old_occurrence)
from weekend_orders w where w.id=o.id and w.next_occurrence>now();
