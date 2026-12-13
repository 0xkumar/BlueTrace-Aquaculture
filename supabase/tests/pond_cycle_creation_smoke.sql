\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean, label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
insert into auth.users(id, phone, raw_user_meta_data) values
 ('d1000000-0000-0000-0000-000000000001', '+919700000031', '{"full_name":"Pond cycle owner"}'),
 ('d1000000-0000-0000-0000-000000000002', '+919700000032', '{"full_name":"Other owner"}');
insert into public.farms(id, name, owner_user_id) values
 ('d2000000-0000-0000-0000-000000000001', 'Persistent Pond Farm', 'd1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub', 'd1000000-0000-0000-0000-000000000001', true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id', 'd3000000-0000-0000-0000-000000000001',
 'farm_id', 'd2000000-0000-0000-0000-000000000001', 'name', 'Permanent Pond',
 'species', 'VANNAMEI', 'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
), null, null);
select pg_temp.assert_true((select count(*) = 0 from public.pond_crop_cycles
 where pond_id = 'd3000000-0000-0000-0000-000000000001'), 'Pond save creates no crop');
select pg_temp.assert_true((select count(*) = 0 from public.pond_seed_stockings
 where pond_id = 'd3000000-0000-0000-0000-000000000001'), 'Pond save creates no stocking');
-- Six inputs are stored under the existing pond, with crop-level retry identity.
select public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
 'd4000000-0000-0000-0000-000000000001', 12000, current_date - 100,
 date_trunc('month', current_date - 100)::date, 3, 'First Hatchery', 'VANNAMEI');
select public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
 'd4000000-0000-0000-0000-000000000001', 12000, current_date - 100,
 date_trunc('month', current_date - 100)::date, 3, 'First Hatchery', 'VANNAMEI');
select pg_temp.assert_true((select count(*) = 1 from public.pond_seed_stockings
 where pond_id = 'd3000000-0000-0000-0000-000000000001'), 'Identical retry stocks once');
do $$ begin
 begin
  perform public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
   'd4000000-0000-0000-0000-000000000002', 20000, current_date,
   date_trunc('month', current_date)::date, 4, 'Next Hatchery', 'TIGER');
  raise exception 'FAILED: second running cycle accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
   'd4000000-0000-0000-0000-000000000001', 12001, current_date - 100,
   date_trunc('month', current_date - 100)::date, 3, 'First Hatchery', 'VANNAMEI');
  raise exception 'FAILED: changed retry accepted';
 exception when sqlstate '22023' then null; end;
end $$;
insert into public.manual_expenses(pond_id, expense_date, category, description, amount, entered_by)
 values('d3000000-0000-0000-0000-000000000001', current_date - 90, 'Transportation', 'Old crop cost', 123,
 'd1000000-0000-0000-0000-000000000001');
select public.close_pond_cycle('d3000000-0000-0000-0000-000000000001');
-- Advance the test fixture to a previously closed crop without waiting a day.
reset role;
update public.ponds set closed_at = now() - interval '10 days'
 where id = 'd3000000-0000-0000-0000-000000000001';
update public.pond_crop_cycles set closed_at = now() - interval '10 days'
 where id = 'd4000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
 'd4000000-0000-0000-0000-000000000002', 20000, current_date,
 date_trunc('month', current_date)::date, 5, 'Next Hatchery', 'TIGER');
select pg_temp.assert_true((select count(*) = 1 from public.ponds
 where farm_id = 'd2000000-0000-0000-0000-000000000001'), 'Same physical pond reused');
select pg_temp.assert_true((select count(*) = 2 from public.pond_crop_cycles
 where pond_id = 'd3000000-0000-0000-0000-000000000001'), 'Both crops preserved');
select pg_temp.assert_true((select purchased_pl = 20000 and bonus_pl = 0 and species = 'TIGER'
 and check_tray_count = 5 from public.ponds
 where id = 'd3000000-0000-0000-0000-000000000001'), 'Current PL and trays reset for new crop');
select pg_temp.assert_true((select batch_month = date_trunc('month', current_date)::date
 and hatchery_name = 'Next Hatchery' from public.pond_crop_cycles
 where id = 'd4000000-0000-0000-0000-000000000002'), 'Batch grouping and hatchery saved');
select pg_temp.assert_true((select other_expenses = 123 from public.get_pond_financials(
 'd3000000-0000-0000-0000-000000000001')), 'Old expense remains in lifetime history');
select pg_temp.assert_true((select total_expenditure = 0 and transportation_cost = 0
 from public.get_pond_cycle_financials('d3000000-0000-0000-0000-000000000001')), 'New crop excludes old costs');
select set_config('request.jwt.claim.sub', 'd1000000-0000-0000-0000-000000000002', true);
do $$ begin
 begin
  perform public.create_pond_cycle('d3000000-0000-0000-0000-000000000001',
   'd4000000-0000-0000-0000-000000000003', 20000, current_date,
   date_trunc('month', current_date)::date, 5, 'Other Hatchery', 'TIGER');
  raise exception 'FAILED: other owner started crop';
 exception when insufficient_privilege then null; end;
 begin
  perform public.get_pond_cycle_financials('d3000000-0000-0000-0000-000000000001');
  raise exception 'FAILED: financial data leaked';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
