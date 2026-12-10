create or replace function public.corrective_admin_options(target uuid)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select uni360_private.corrective_admin_options(target)
    || jsonb_build_object('gps_tracked', uni360_private.corrective_report_map(target) is not null);
$$;
