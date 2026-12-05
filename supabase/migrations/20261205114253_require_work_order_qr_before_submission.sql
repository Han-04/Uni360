begin;

create function uni360_private.require_work_order_qr_before_submission()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'submitted' and old.status is distinct from new.status and exists (
    select 1
    from uni360_private.work_order_qr_checkpoints(new.id) checkpoint
    where not exists (
      select 1 from uni360_private.work_order_qr_scan scan
      where scan.work_order_id = new.id and scan.worker_id = new.worker_id
        and scan.facility_id = checkpoint.facility_id
    )
  ) then
    if new.requires_patrol_route then
      raise exception 'Scan every patrol checkpoint QR before submitting.' using errcode = '23514';
    end if;
    raise exception 'Scan the required facility QR before submitting.' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke all on function uni360_private.require_work_order_qr_before_submission()
from public, anon, authenticated;

create trigger require_facility_qr_before_submission
before update of status on public.preventive_work_order
for each row execute function uni360_private.require_work_order_qr_before_submission();

commit;
