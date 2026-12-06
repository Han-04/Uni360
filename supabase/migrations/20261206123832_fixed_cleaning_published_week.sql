begin;

create function public.fixed_cleaning_published_week()
returns jsonb
language sql stable security invoker set search_path = '' as $$
  with malaysia_clock as (
    select (now() at time zone 'Asia/Kuala_Lumpur')::date as today
  ), current_week as (
    select today,date_trunc('week',today::timestamp)::date as monday
    from malaysia_clock
  ), display_week as (
    select s.id,case when extract(isodow from w.today)=7 and exists (
      select from uni360_private.saved_cleaning_draft d
      where d.saved_schedule_id=s.id and d.published_at is not null
        and d.work_date between w.monday+7 and w.monday+12
    ) then w.monday+7 else w.monday end as monday
    from current_week w
    cross join uni360_private.saved_cleaning_schedule s
    where s.is_fixed and (select public.can_manage_workforce())
  )
  select jsonb_build_object(
    'week_start',w.monday,
    'published_dates',coalesce(jsonb_agg(d.work_date order by d.work_date)
      filter (where d.work_date is not null),'[]'::jsonb)
  )
  from display_week w
  left join uni360_private.saved_cleaning_draft d
    on d.saved_schedule_id=w.id and d.published_at is not null
    and d.work_date between w.monday and w.monday+5
  group by w.monday;
$$;

revoke all on function public.fixed_cleaning_published_week() from public,anon,authenticated;
grant execute on function public.fixed_cleaning_published_week() to authenticated;
notify pgrst, 'reload schema';

commit;
