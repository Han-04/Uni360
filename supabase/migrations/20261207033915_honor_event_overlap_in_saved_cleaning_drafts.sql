-- A saved event that explicitly allows all of its rounds to share space
-- can omit location reservations in the solver input. Older optimizer
-- builds still honor worker bookings, shifts and equipment from this
-- snapshot. Keep the original revision for publish-time validation.
create or replace function public.saved_cleaning_optimizer_input(target_schedule uuid,work_date date)
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
declare
  rules uuid[] := uni360_private.saved_cleaning_rule_ids(target_schedule);
  snapshot jsonb;
begin
  if rules is null then
    raise exception 'Saved schedule is unavailable.' using errcode='42501';
  end if;
  snapshot := uni360_private.cleaning_optimizer_input(work_date,uni360_private.cleaning_draft_buildings(),rules);
  if jsonb_array_length(snapshot->'tasks')>0 and not exists (
    select from jsonb_array_elements(snapshot->'tasks') task
    where task->'allow_space_overlap' is distinct from 'true'::jsonb
  ) then
    snapshot := jsonb_set(snapshot,'{space_busy}','[]'::jsonb);
  end if;
  return snapshot;
end;
$$;
