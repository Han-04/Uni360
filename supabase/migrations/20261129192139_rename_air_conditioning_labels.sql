begin;

update public.preventive_facility
set name = regexp_replace(name, 'Air-conditioning', 'Air-conditioner', 'gi'),
    metadata = case
      when metadata->>'facility_type_label' ilike '%Air-conditioning%' then
        jsonb_set(metadata, '{facility_type_label}', to_jsonb(
          regexp_replace(metadata->>'facility_type_label', 'Air-conditioning', 'Air-conditioner', 'gi')
        ))
      else metadata
    end
where name ilike '%Air-conditioning%' or metadata->>'facility_type_label' ilike '%Air-conditioning%';

update maintenance_api.preventive_task_definition
set title = regexp_replace(title, 'Air-conditioning', 'Air-conditioner', 'gi'),
    category = regexp_replace(category, 'Air-conditioning', 'Air-conditioner', 'gi')
where title ilike '%Air-conditioning%' or category ilike '%Air-conditioning%';

update maintenance_api.preventive_task_category
set name = regexp_replace(name, 'Air-conditioning', 'Air-conditioner', 'gi')
where name ilike '%Air-conditioning%';

commit;
