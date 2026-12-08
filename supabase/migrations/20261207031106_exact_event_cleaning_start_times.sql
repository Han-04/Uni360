-- Event occurrences have exactly one possible start. Both the optimizer and
-- the publish-time validator already enforce the occurrence window.
do $migration$
declare
  definition text := pg_get_functiondef('uni360_private.cleaning_optimizer_input(date,uuid[],uuid[])'::regprocedure);
  occurrence_columns constant text := 's.id as schedule_id,p.allow_event_overlap,p.id as plan_id';
  flexible_cutoff constant text := 'lead(o.occurrence,1,tomorrow) over (partition by o.plan_id order by o.occurrence) as cutoff';
begin
  if position(occurrence_columns in definition)=0 or position(flexible_cutoff in definition)=0 then
    raise exception 'Unexpected cleaning optimizer definition';
  end if;
  definition := replace(definition,occurrence_columns,$columns$
s.id as schedule_id,p.allow_event_overlap,p.id as plan_id,
      (p.cleaning_event_id is not null or (s.starts_on=s.ends_on and exists (
        select 1 from uni360_private.saved_cleaning_rule link
        join uni360_private.saved_cleaning_schedule saved on saved.id=link.saved_schedule_id
        where link.rule_id=s.id and not saved.is_fixed
      ))) as exact_start$columns$);
  definition := replace(definition,flexible_cutoff,$cutoff$
case when o.exact_start then least(tomorrow,o.occurrence+make_interval(mins=>o.duration))
      else lead(o.occurrence,1,tomorrow) over (partition by o.plan_id order by o.occurrence)
      end as cutoff$cutoff$);
  execute definition;
end;
$migration$;
