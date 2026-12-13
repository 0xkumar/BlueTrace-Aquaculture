\set ON_ERROR_STOP on
-- The prior exact-name constraint permitted two active names that differ only
-- in case/space. The forward migration must preserve both rows and succeed.
insert into auth.users(id, phone, raw_user_meta_data) values (
  'f9000000-0000-0000-0000-000000000001', '+919600000099',
  '{"full_name":"Name Upgrade Farmer"}'
);
insert into public.farms(id, name, owner_user_id, timezone) values (
  'f9000000-0000-0000-0000-000000000002', 'Name Upgrade Farm',
  'f9000000-0000-0000-0000-000000000001', 'UTC'
);
insert into public.ponds(
  id, farm_id, name, species, purchased_pl, boundary_geojson, created_by
) values
  ('f9000000-0000-0000-0000-000000000003',
   'f9000000-0000-0000-0000-000000000002', 'Case Pond',
   'VANNAMEI', 0,
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb,
   'f9000000-0000-0000-0000-000000000001'),
  ('f9000000-0000-0000-0000-000000000004',
   'f9000000-0000-0000-0000-000000000002', ' case pond ',
   'VANNAMEI', 0,
   '{"type":"Polygon","coordinates":[[[81.002,16],[81.003,16],[81.003,16.001],[81.002,16]]]}'::jsonb,
   'f9000000-0000-0000-0000-000000000001');
