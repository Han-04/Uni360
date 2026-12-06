begin;

-- One command per date lets each planning transaction use its own database
-- timeout and commit independently. The weekly run opens at 23:50 Malaysia time.
create function uni360_private.run_campus_cleaning_weekday(day_offset integer)
returns integer language plpgsql set search_path = '' as $$
declare
  work_day date := date_trunc('week',now() at time zone 'UTC')::date+7+day_offset;
begin
  if not uni360_private.is_campus_cleaning_runner() or day_offset not between 0 and 5 then
    raise exception 'Database scheduler access required.' using errcode='42501';
  end if;
  return uni360_private.generate_and_publish_campus_cleaning(work_day);
exception when check_violation or data_exception then
  insert into uni360_private.campus_cleaning_run(work_date,error_message)
  values (work_day,sqlerrm) on conflict(work_date) do update
    set finished_at=excluded.finished_at,error_message=excluded.error_message;
  return 0;
end;
$$;
revoke all on function uni360_private.run_campus_cleaning_weekday(integer) from public,anon,authenticated;

select cron.schedule('uni360-weekly-campus-cleaning','50 15 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(0)');
select cron.schedule('uni360-weekly-campus-cleaning-tuesday','52 15 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(1)');
select cron.schedule('uni360-weekly-campus-cleaning-wednesday','54 15 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(2)');
select cron.schedule('uni360-weekly-campus-cleaning-thursday','56 15 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(3)');
select cron.schedule('uni360-weekly-campus-cleaning-friday','58 15 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(4)');
select cron.schedule('uni360-weekly-campus-cleaning-saturday','0 16 * * 0',
  'select uni360_private.run_campus_cleaning_weekday(5)');

drop procedure uni360_private.run_weekly_campus_cleaning();
commit;
