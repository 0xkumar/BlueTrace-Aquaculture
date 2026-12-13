\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean, label text) returns void
language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;

insert into auth.users(id, phone, raw_user_meta_data) values
  ('c1000000-0000-0000-0000-000000000001', '+919700000021',
   '{"full_name":"Cycle cost owner"}'),
  ('c1000000-0000-0000-0000-000000000002', '+919700000022',
   '{"full_name":"Unrelated user"}');
insert into public.farms(id, name, owner_user_id) values
  ('c2000000-0000-0000-0000-000000000001', 'Cycle Cost Farm',
   'c1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub',
  'c1000000-0000-0000-0000-000000000001', true);
set local role authenticated;

select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'c3000000-0000-0000-0000-000000000001',
    'farm_id', 'c2000000-0000-0000-0000-000000000001',
    'name', 'Existing Cost Pond', 'species', 'VANNAMEI',
    'purchased_pl', 0, 'check_tray_count', 4,
    'planned_total_seed', 12000, 'planned_stocking_date', current_date,
    'hatchery_name', 'Named Hatchery',
    'boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ), 100, 20
);
insert into public.manual_expenses(
  pond_id, expense_date, category, description, amount, entered_by
) values (
  'c3000000-0000-0000-0000-000000000001', current_date,
  'PL purchase', 'Extra purchased PL', 77,
  'c1000000-0000-0000-0000-000000000001'
);
select public.start_quick_cycle_with_costs(
  'c3000000-0000-0000-0000-000000000001', 125.50, null
);
select pg_temp.assert_true(
  (select count(*) = 3 and sum(amount) = 222.50
   from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000001'),
  'Existing setup price corrected without changing transport or extra PL');
select pg_temp.assert_true(
  (select count(*) = 1 and min(amount) = 77
   from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000001'
     and description = 'Extra purchased PL'),
  'Unrelated expense remains untouched');
select pg_temp.assert_true(
  (select count(*) = 1 from public.pond_seed_stockings
   where pond_id = 'c3000000-0000-0000-0000-000000000001'
     and request_key = 'c3000000-0000-0000-0000-000000000001'),
  'Cycle started with the setup cost change');

-- A lost response can cause the client to retry; costs and stocking stay once.
select public.start_quick_cycle_with_costs(
  'c3000000-0000-0000-0000-000000000001', 999, 999
);
select pg_temp.assert_true(
  (select count(*) = 3 and sum(amount) = 222.50
   from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000001'),
  'Retry cannot duplicate or change setup costs');

select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'c3000000-0000-0000-0000-000000000002',
    'farm_id', 'c2000000-0000-0000-0000-000000000001',
    'name', 'New Cost Pond', 'species', 'VANNAMEI',
    'purchased_pl', 0, 'check_tray_count', 4,
    'planned_total_seed', 12000, 'planned_stocking_date', current_date,
    'hatchery_name', 'Named Hatchery',
    'boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ), null, null
);
select public.start_quick_cycle_with_costs(
  'c3000000-0000-0000-0000-000000000002', 500, 50
);
select pg_temp.assert_true(
  (select count(*) = 2 and sum(amount) = 550
   from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000002'),
  'Both missing setup costs are added once');
select pg_temp.assert_true(
  (select other_expenses = 550 and total_expenditure = 550
   from public.get_pond_financials('c3000000-0000-0000-0000-000000000002')),
  'New setup costs appear in pond economics');

select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'c3000000-0000-0000-0000-000000000003',
    'farm_id', 'c2000000-0000-0000-0000-000000000001',
    'name', 'Rejected Cost Pond', 'species', 'VANNAMEI',
    'purchased_pl', 0, 'check_tray_count', 4,
    'planned_total_seed', 12000, 'planned_stocking_date', current_date,
    'hatchery_name', 'Named Hatchery',
    'boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ), null, null
);
do $$
begin
  begin
    perform public.start_quick_cycle_with_costs(
      'c3000000-0000-0000-0000-000000000003', -1, 50
    );
    raise exception 'Negative setup cost was accepted';
  exception when sqlstate '22023' then
    null;
  end;
end $$;
select pg_temp.assert_true(
  (select count(*) = 0 from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000003')
  and (select count(*) = 0 from public.pond_seed_stockings
       where pond_id = 'c3000000-0000-0000-0000-000000000003'),
  'Invalid price leaves costs and cycle unchanged');

select set_config('request.jwt.claim.sub',
  'c1000000-0000-0000-0000-000000000002', true);
do $$
begin
  begin
    perform public.start_quick_cycle_with_costs(
      'c3000000-0000-0000-0000-000000000003', 100, 50
    );
    raise exception 'Unrelated user started a cycle';
  exception when sqlstate '42501' then
    null;
  end;
end $$;
select pg_temp.assert_true(
  (select count(*) = 0 from public.manual_expenses
   where pond_id = 'c3000000-0000-0000-0000-000000000003')
  and (select count(*) = 0 from public.pond_seed_stockings
       where pond_id = 'c3000000-0000-0000-0000-000000000003'),
  'Unauthorized request leaves costs and cycle unchanged');
rollback;
