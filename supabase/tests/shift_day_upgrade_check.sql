\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean, label text)
returns void language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;
select pg_temp.assert_true(
  (select count(*) = 2 from public.ponds
   where farm_id = 'f9000000-0000-0000-0000-000000000002'
     and lower(btrim(name)) = 'case pond'),
  'Existing case/space variants survive the upgrade'
);
select set_config('request.jwt.claim.sub',
  'f9000000-0000-0000-0000-000000000001', true);
set local role authenticated;
do $$
begin
  begin
    perform public.create_pond_with_initial_costs(
      jsonb_build_object(
        'farm_id', 'f9000000-0000-0000-0000-000000000002',
        'name', 'CASE POND', 'species', 'VANNAMEI',
        'purchased_pl', 0,
        'boundary_geojson',
        '{"type":"Polygon","coordinates":[[[81.004,16],[81.005,16],[81.005,16.001],[81.004,16]]]}'::jsonb
      ), null, null
    );
    raise exception 'New active case variant was accepted';
  exception when unique_violation then null;
  end;
end $$;
rollback;

delete from public.ponds
where farm_id = 'f9000000-0000-0000-0000-000000000002';
delete from public.farms
where id = 'f9000000-0000-0000-0000-000000000002';
delete from auth.users
where id = 'f9000000-0000-0000-0000-000000000001';
