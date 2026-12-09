begin;

set local lock_timeout = '8s';

create or replace function uni360_private.corrective_configure_site(target uuid, payload jsonb)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  site maintenance_api.corrective_site%rowtype;
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.preventive_facility where id = target and facility_type <> 'asset'
  ) then
    raise exception 'This facility is unavailable.' using errcode = '23514';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  insert into uni360_data.maintenance_scope as scope (
    record_kind, site_facility_id, latitude, longitude, radius_m, qr_token
  ) values (
    'corrective_site', target, (payload->>'latitude')::double precision,
    (payload->>'longitude')::double precision, (payload->>'radius_m')::integer,
    pg_catalog.gen_random_uuid()
  )
  on conflict (site_facility_id) do update set
    latitude = excluded.latitude,
    longitude = excluded.longitude,
    radius_m = excluded.radius_m,
    qr_token = case when coalesce((payload->>'rotate')::boolean, false)
      then excluded.qr_token else scope.qr_token end
  returning site_facility_id, latitude, longitude, radius_m, qr_token, record_kind
  into site;
  return to_jsonb(site);
end;
$$;

create function uni360_private.corrective_list_sites()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(to_jsonb(s) || jsonb_build_object(
      'label', coalesce(uni360_private.preventive_facility_path(f.id), f.name),
      'active', uni360_private.preventive_facility_active(f.id)
    ))
    from maintenance_api.corrective_site s
    join public.preventive_facility f on f.id = s.facility_id
  ), '[]'::jsonb);
end;
$$;

create function uni360_private.corrective_delete_site(target uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.can_manage_workforce() then
    raise exception 'An active administrator account is required.' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(360, 2);
  delete from maintenance_api.corrective_site where facility_id = target;
end;
$$;

create function public.corrective_list_sites()
returns jsonb
language sql stable security invoker set search_path = ''
as $$ select uni360_private.corrective_list_sites(); $$;

create function public.corrective_delete_site(target uuid)
returns void
language sql security invoker set search_path = ''
as $$ select uni360_private.corrective_delete_site(target); $$;

revoke all on function uni360_private.corrective_list_sites(),
  uni360_private.corrective_delete_site(uuid), public.corrective_list_sites(),
  public.corrective_delete_site(uuid) from public, anon;
grant execute on function uni360_private.corrective_list_sites(),
  uni360_private.corrective_delete_site(uuid), public.corrective_list_sites(),
  public.corrective_delete_site(uuid) to authenticated;

commit;
