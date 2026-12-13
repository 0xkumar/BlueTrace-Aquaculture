\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean, label text) returns void
language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;
create function pg_temp.denied(statement text) returns void
language plpgsql security invoker as $$
begin
  begin
    execute statement;
  exception when others then
    return;
  end;
  raise exception 'Unexpectedly allowed: %', statement;
end $$;

insert into auth.users(id, phone, raw_user_meta_data) values
  ('e1000000-0000-0000-0000-000000000001', '+919700000001',
   '{"full_name":"Cost Farmer"}'),
  ('e1000000-0000-0000-0000-000000000002', '+919700000002',
   '{"full_name":"Other Farmer"}');
insert into public.farms(id, name, owner_user_id) values
  ('e2000000-0000-0000-0000-000000000001', 'Cost Farm',
   'e1000000-0000-0000-0000-000000000001');
insert into public.feed_products(id, brand, product_name) values
  ('e4000000-0000-0000-0000-000000000001', 'Test', 'Feed');
insert into public.feed_prices(feed_product_id, price_per_kg, effective_from, created_by_admin)
values ('e4000000-0000-0000-0000-000000000001', 50, current_date - 1,
        'e1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub',
  'e1000000-0000-0000-0000-000000000001', true);
set local role authenticated;

select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'e3000000-0000-0000-0000-000000000001',
    'farm_id', 'e2000000-0000-0000-0000-000000000001',
    'name', 'Cost Pond',
    'species', 'VANNAMEI',
    'purchased_pl', 0,
    'boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb,
    'check_tray_count', 4,
    'planned_total_seed', 12000,
    'planned_stocking_date', current_date,
    'hatchery_name', 'Named Hatchery'
  ), 15000.50, 750.25
);
select pg_temp.assert_true(
  (select count(*) = 2 and sum(amount) = 15750.75
     from public.manual_expenses
     where pond_id = 'e3000000-0000-0000-0000-000000000001'),
  'Both initial costs are stored in the financial ledger');
select pg_temp.assert_true(
  (select other_expenses = 15750.75 and total_expenditure = 15750.75
     from public.get_pond_financials('e3000000-0000-0000-0000-000000000001')),
  'Initial costs appear in pond financial totals');
select public.start_quick_cycle('e3000000-0000-0000-0000-000000000001');
select public.save_daily_feed_record(
  p_pond_id => 'e3000000-0000-0000-0000-000000000001',
  p_feed_date => current_date,
  p_feed_product_id => 'e4000000-0000-0000-0000-000000000001',
  p_sessions => array[0,0,0,0]::numeric[],
  p_total => 10, p_feeding_time => '08:00',
  p_fasting => false, p_notes => '');
select public.save_daily_feed_record(
  p_pond_id => 'e3000000-0000-0000-0000-000000000001',
  p_feeding_date => current_date,
  p_feed_product_id => 'e4000000-0000-0000-0000-000000000001',
  p_sessions => array[0,0,0,0]::numeric[],
  p_total => 10, p_feeding_time => '08:00',
  p_fasting => false, p_notes => '');
select public.save_daily_feed_record(
  p_pond_id => 'e3000000-0000-0000-0000-000000000001',
  "P_feeding_date" => current_date,
  p_feed_product_id => 'e4000000-0000-0000-0000-000000000001',
  p_sessions => array[0,0,0,0]::numeric[],
  p_total => 10, p_feeding_time => '08:00',
  p_fasting => false, p_notes => '');
select pg_temp.assert_true(
  (select count(*) = 1 and sum(quantity_kg) = 10
     from public.pond_feed_entries
     where pond_id = 'e3000000-0000-0000-0000-000000000001'),
  'Current and older feeding-date names save one daily feed record');

-- A direct RPC caller must not turn a day with feed into a fasting day.
do $$
begin
  begin
    perform public.save_daily_feed_record(
      p_pond_id => 'e3000000-0000-0000-0000-000000000001',
      p_feed_date => current_date,
      p_feed_product_id => null,
      p_sessions => array[0,0,0,0]::numeric[],
      p_total => 0,
      p_feeding_time => '08:00',
      p_fasting => true,
      p_notes => ''
    );
    raise exception 'Fasting with saved feed was unexpectedly allowed';
  exception when sqlstate '22023' then
    if sqlerrm <> 'Remove feed before marking a fasting day' then
      raise;
    end if;
  end;
end $$;
select pg_temp.assert_true(
  (select count(*) = 1 and sum(quantity_kg) = 10
     from public.pond_feed_entries
     where pond_id = 'e3000000-0000-0000-0000-000000000001'),
  'Rejected fasting request preserves the saved feed');
select pg_temp.assert_true(
  (select not fasting from public.pond_feed_day_details
     where pond_id = 'e3000000-0000-0000-0000-000000000001'
       and feed_date = current_date),
  'Rejected fasting request preserves non-fasting day details');
select pg_temp.denied($$select public.create_pond_with_initial_costs(
  '{"farm_id":"e2000000-0000-0000-0000-000000000001",
    "name":"Invalid Cost Pond","species":"VANNAMEI","purchased_pl":0,
    "boundary_geojson":{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}}',
  -1, 10)$$);
select pg_temp.assert_true(
  (select count(*) = 0 from public.ponds where name = 'Invalid Cost Pond'),
  'Invalid amount cannot leave a pond behind');

reset role;
insert into public.farm_members(
  farm_id, user_id, role, can_view_financials, status, joined_at
) values (
  'e2000000-0000-0000-0000-000000000001',
  'e1000000-0000-0000-0000-000000000002',
  'MANAGER', false, 'ACTIVE', now()
);
set local role authenticated;
select set_config('request.jwt.claim.sub',
  'e1000000-0000-0000-0000-000000000002', true);
select pg_temp.assert_true(
  public.can_access_pond('e3000000-0000-0000-0000-000000000001'),
  'The team member can access the pond');
select pg_temp.assert_true(
  (select count(*) = 0 from public.manual_expenses
     where pond_id = 'e3000000-0000-0000-0000-000000000001'),
  'Team members without financial access cannot read initial costs');
select pg_temp.denied($$select public.create_pond_with_initial_costs(
  '{"farm_id":"e2000000-0000-0000-0000-000000000001",
    "name":"Other Farmer Pond","species":"VANNAMEI","purchased_pl":0,
    "boundary_geojson":{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}}',
  100, 10)$$);
reset role;
select pg_temp.assert_true(
  (select count(*) = 0 from public.ponds where name = 'Other Farmer Pond'),
  'Unauthorized create cannot leave a pond behind');
rollback;
