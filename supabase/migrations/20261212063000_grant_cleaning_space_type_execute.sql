-- Restore execute permission on uni360_private.cleaning_space_type(text, jsonb)
-- for authenticated users so Auto Schedule Task location pickers
-- (preventive_picker_locations / cleaning_schedule_locations) can call it.
begin;

grant execute on function uni360_private.cleaning_space_type(text, jsonb)
  to authenticated;

commit;
