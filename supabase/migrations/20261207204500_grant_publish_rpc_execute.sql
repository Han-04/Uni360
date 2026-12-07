begin;

grant execute on function uni360_private.publish_adhoc_routine_schedule(text, date, date, uuid[], jsonb) to authenticated;
grant execute on function uni360_private.publish_event_schedule_draft(text, date[], uuid[], boolean, jsonb) to authenticated;

notify pgrst, 'reload schema';
commit;
