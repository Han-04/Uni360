create function uni360_private.schedule_template_options(schedule_kind text, target_schedule uuid)
returns table(id uuid, title text)
language plpgsql stable security definer set search_path='' as $$
declare
  saved_rules uuid[];
  local_date date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
begin
  if not public.can_manage_workforce() then
    raise exception 'Administrator access required.' using errcode='42501';
  end if;
  case schedule_kind
    when 'patrol' then
      return query
        select d.id,d.title
        from uni360_private.fixed_patrol_config config
        join public.preventive_task_plan p on p.id=config.plan_id
        join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
        where p.is_active and d.is_active
        order by d.title,d.id;
      return;
    when 'campus_cleaning' then
      select uni360_private.saved_cleaning_rule_ids(s.id) into saved_rules
      from uni360_private.saved_cleaning_schedule s where s.is_fixed;
    when 'event' then
      select uni360_private.saved_cleaning_rule_ids(s.id) into saved_rules
      from uni360_private.saved_cleaning_schedule s where s.id=target_schedule and not s.is_fixed;
    when 'weekly' then null;
    when 'monthly' then null;
    else
      raise exception 'Choose a supported schedule type.' using errcode='23514';
  end case;

  return query
    select distinct d.id,d.title
    from public.preventive_schedule s
    join public.preventive_task_plan p on p.id=s.plan_id
    join maintenance_api.preventive_task_definition d on d.id=p.task_definition_id
    where s.is_active and p.is_active and d.is_active
      and (s.ends_on is null or s.ends_on>=local_date or schedule_kind='event')
      and p.facility_id is not null
      and case schedule_kind
        when 'weekly' then s.frequency='weekly' and p.cleaning_event_id is null
        when 'monthly' then s.frequency='monthly' and p.cleaning_event_id is null
          and exists (select from uni360_private.monthly_maintenance_rule r where r.schedule_id=s.id)
        else s.id=any(saved_rules)
      end
      and uni360_private.preventive_facility_active(p.facility_id)
    order by d.title,d.id;
end;
$$;

create function public.schedule_template_options(schedule_kind text, target_schedule uuid default null)
returns table(id uuid, title text)
language sql stable security invoker set search_path='' as $$
  select * from uni360_private.schedule_template_options(schedule_kind,target_schedule);
$$;

revoke all on function uni360_private.schedule_template_options(text,uuid),
  public.schedule_template_options(text,uuid) from public,anon,authenticated;
grant execute on function uni360_private.schedule_template_options(text,uuid),
  public.schedule_template_options(text,uuid) to authenticated;
