-- Backfill metadata.facility_type_label on campus asset facilities (such as TARUMT Arena
-- Air-conditioner, Fan, and Lift assets) so Space category filtering matches them properly.
begin;

update public.preventive_facility
set metadata = jsonb_set(
  coalesce(metadata, '{}'::jsonb),
  '{facility_type_label}',
  to_jsonb(
    case
      when name ilike '%air-condition%' or name ilike '%air condition%' then 'Air-conditioner'
      when name ilike '%lift%' then 'Lift'
      when name ilike '%fan%' then 'Fan'
      else btrim(name)
    end
  ),
  true
)
where facility_type = 'asset'
  and nullif(btrim(coalesce(metadata->>'facility_type_label', '')), '') is null
  and (
    name ilike '%air-condition%'
    or name ilike '%air condition%'
    or name ilike '%lift%'
    or name ilike '%fan%'
  );

commit;
