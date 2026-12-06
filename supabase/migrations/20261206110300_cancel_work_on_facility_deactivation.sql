begin;

create index preventive_work_order_target_by_facility
  on uni360_data.maintenance_scope(facility_id,work_order_id)
  where record_kind='preventive_work_order_target';

create function uni360_private.cancel_open_work_for_deactivated_facility()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- Share the publishing lock so a concurrent draft cannot leave open work
  -- behind when the facility and its work orders are updated.
  perform pg_catalog.pg_advisory_xact_lock(360,2);

  with recursive branch(id) as (
    select new.id
    union all
    select f.id from public.preventive_facility f join branch b on f.parent_id=b.id
  )
  update public.preventive_work_order o
  set cancelled_at=statement_timestamp()
  where o.cancelled_at is null
    and o.status in ('assigned','in_progress')
    and o.id in (
      select target.work_order_id
      from branch b
      join maintenance_api.preventive_work_order_target target on target.facility_id=b.id
    );

  return new;
end;
$$;

revoke all on function uni360_private.cancel_open_work_for_deactivated_facility()
  from public, anon, authenticated;

create trigger cancel_open_work_for_deactivated_facility
after update of is_active on public.preventive_facility
for each row
when (old.is_active and not new.is_active)
execute function uni360_private.cancel_open_work_for_deactivated_facility();

commit;
