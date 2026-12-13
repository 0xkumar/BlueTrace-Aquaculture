\set ON_ERROR_STOP on
begin;

create function pg_temp.assert_true(value boolean, label text)
returns void language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;

insert into auth.users(id, phone, raw_user_meta_data) values
  ('f1000000-0000-0000-0000-000000000001', '+919600000001',
   '{"full_name":"Shifting Farmer"}'),
  ('f1000000-0000-0000-0000-000000000002', '+919600000002',
   '{"full_name":"Unrelated Farmer"}');
insert into public.farms(id, name, owner_user_id, timezone) values
  ('f2000000-0000-0000-0000-000000000001', 'Shifting Farm',
   'f1000000-0000-0000-0000-000000000001', 'UTC');
insert into public.feed_products(id, brand, product_name) values
  ('f5000000-0000-0000-0000-000000000001', 'Test', 'Shift feed');
insert into public.feed_prices(
  feed_product_id, price_per_kg, effective_from, created_by_admin
) values (
  'f5000000-0000-0000-0000-000000000001', 100,
  current_date - 30, 'f1000000-0000-0000-0000-000000000001'
);

select set_config('request.jwt.claim.sub',
  'f1000000-0000-0000-0000-000000000001', true);
set local role authenticated;
select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'f3000000-0000-0000-0000-000000000001',
    'farm_id', 'f2000000-0000-0000-0000-000000000001',
    'name', 'Pond A', 'species', 'VANNAMEI', 'purchased_pl', 0,
    'check_tray_count', 4, 'planned_total_seed', 500000,
    'planned_stocking_date', current_date - 25,
    'hatchery_name', 'Original hatchery',
    'boundary_geojson',
    '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ), 1000, 200
);
select public.start_quick_cycle(
  'f3000000-0000-0000-0000-000000000001'
);
insert into public.manual_expenses(
  pond_id, expense_date, category, description, amount, entered_by
) values (
  'f3000000-0000-0000-0000-000000000001', current_date - 10,
  'Other', 'Extra expense', 40, auth.uid()
);
insert into public.pond_application_entries(
  pond_id, application_date, treatment_date, display_name_snapshot,
  quantity, unit, amount, entered_by
) values (
  'f3000000-0000-0000-0000-000000000001', now(), current_date - 2,
  'Mineral', 1, 'kg', 50, auth.uid()
);

-- Historical feed is retained as a physical source record.
reset role;
insert into public.pond_feed_entries(
  pond_id, feed_date, session_number, feed_product_id, quantity_kg,
  unit_price_snapshot, entered_by
) values (
  'f3000000-0000-0000-0000-000000000001', current_date - 2, 1,
  'f5000000-0000-0000-0000-000000000001', 50, 100,
  'f1000000-0000-0000-0000-000000000001'
);
set local role authenticated;

select public.preview_nursery_shift(
  'f3000000-0000-0000-0000-000000000001', null,
  100000, current_date - 1
);
select pg_temp.assert_true(
  (select
  (q->>'share_percent')::numeric = 20 and
  (q->>'source_original_stocked_pl')::bigint = 500000 and
  (q->>'source_remaining_pl_before')::bigint = 500000 and
  (q->>'source_remaining_pl_after')::bigint = 400000 and
  (q->>'inherited_feed_kg')::numeric = 10 and
  (q->>'inherited_feed_cost_rupees')::numeric = 1000 and
  (q->>'inherited_pl_cost_rupees')::numeric = 200 and
  (q->>'inherited_transport_cost_rupees')::numeric = 40 and
  (q->>'inherited_application_cost_rupees')::numeric = 10 and
  (q->>'inherited_other_cost_rupees')::numeric = 8 and
  (q->>'doc_on_shift_date')::integer = 25 and
  (q->>'doc_next_day')::integer = 26
  from public.preview_nursery_shift(
    'f3000000-0000-0000-0000-000000000001', null,
    100000, current_date - 1
  ) q),
  'Preview uses original-stock 20% and previews every carried share'
);

select public.shift_nursery_crop(
  'f4000000-0000-0000-0000-000000000001',
  'f3000000-0000-0000-0000-000000000001', null,
  jsonb_build_object(
    'name', 'Pond B', 'check_tray_count', 2,
    'boundary_geojson',
    '{"type":"Polygon","coordinates":[[[81.002,16],[81.003,16],[81.003,16.001],[81.002,16]]]}'::jsonb
  ), 100000, current_date - 1
) as destination_pond_id \gset

select pg_temp.assert_true(
  (select stocking_date = current_date - 1 and
          culture_origin_date = current_date - 25 and
          nursery_effective_date = current_date - 1 and
          purchased_pl = 100000 and check_tray_count = 2
   from public.ponds where id = :'destination_pond_id'::uuid),
  'Destination has physical arrival, inherited DOC and shifted stock'
);
select pg_temp.assert_true(
  (select source_kind = 'TRANSFER' and
          source_transfer_id = 'f4000000-0000-0000-0000-000000000001'
   from public.pond_seed_stockings
   where pond_id = :'destination_pond_id'::uuid),
  'Shifted seed is not reported as a fresh hatchery purchase'
);
select pg_temp.assert_true(
  (select quantity_kg = 50 from public.pond_feed_entries
   where pond_id = 'f3000000-0000-0000-0000-000000000001') and
  (select count(*) = 0 from public.pond_feed_entries
   where pond_id = :'destination_pond_id'::uuid) and
  (select inherited_feed_kg = 10 from public.pond_nursery_transfers
   where id = 'f4000000-0000-0000-0000-000000000001'),
  'Actual feed record stays in source and inherited feed is separate'
);
select pg_temp.assert_true(
  (select feed_cost = 4000 and application_cost = 40 and
          other_expenses = 992 and total_expenditure = 5032
   from public.get_pond_financials(
     'f3000000-0000-0000-0000-000000000001')) and
  (select feed_cost = 1000 and application_cost = 10 and
          other_expenses = 248 and total_expenditure = 1258
   from public.get_pond_financials(:'destination_pond_id'::uuid)),
  'Source and destination finances split without duplication'
);
select pg_temp.assert_true(
  (select purchased_pl = 500000 from public.ponds
   where id = 'f3000000-0000-0000-0000-000000000001'),
  'Original PL purchase remains a historical fact'
);

-- A lost response retry returns the same destination, not another pond.
select pg_temp.assert_true(
  public.shift_nursery_crop(
    'f4000000-0000-0000-0000-000000000001',
    'f3000000-0000-0000-0000-000000000001', null,
    jsonb_build_object(
      'name', 'Pond B', 'check_tray_count', 2,
      'boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81.002,16],[81.003,16],[81.003,16.001],[81.002,16]]]}'::jsonb
    ), 100000, current_date - 1
  ) = :'destination_pond_id'::uuid and
  (select count(*) = 1 from public.pond_nursery_transfers),
  'Retry is idempotent'
);

do $$
begin
  begin
    insert into public.count_samples(
      pond_id, sample_date, count_value, entered_by
    ) values (
      (select destination_pond_id from public.pond_nursery_transfers
       where id = 'f4000000-0000-0000-0000-000000000001'),
      current_date - 2, 50, auth.uid()
    );
    raise exception 'Pre-shift count was accepted';
  exception when sqlstate '22023' then null;
  end;
end $$;
insert into public.count_samples(
  pond_id, sample_date, count_value, entered_by
) values (:'destination_pond_id'::uuid, current_date - 1, 50, auth.uid());
insert into public.count_samples(
  pond_id, sample_date, count_value, entered_by
) values (:'destination_pond_id'::uuid, current_date, 50, auth.uid());
select pg_temp.assert_true(
  (select doc = 25 from public.pond_growth_observations
   where pond_id = :'destination_pond_id'::uuid
     and observation_date = current_date - 1) and
  (select doc = 26 from public.pond_growth_observations
   where pond_id = :'destination_pond_id'::uuid
     and observation_date = current_date),
  'Growth observations use inherited DOC on and after shift day'
);
insert into public.pond_water_reports(
  pond_id, report_date, ph, dissolved_oxygen, salinity, temperature,
  total_alkalinity, bicarbonates, calcium, magnesium, total_hardness,
  potassium, sodium, total_ammonia, ionised_ammonia, un_ionised_ammonia,
  nitrites, water_depth_feet, entered_by
) values (
  :'destination_pond_id'::uuid, current_date - 1, 7.8, 5.2, 18, 29,
  120, 140, 360, 1000, 1300, 180, 220, 0.1, 0.08, 0.02,
  2, 5, auth.uid()
);
select pg_temp.assert_true(
  (select days_of_culture = 25 from public.pond_water_reports
   where pond_id = :'destination_pond_id'::uuid
     and report_date = current_date - 1),
  'Water report uses inherited DOC on the shift date'
);
do $$
begin
  begin
    perform public.save_daily_feed_record(
      (select destination_pond_id from public.pond_nursery_transfers
       where id = 'f4000000-0000-0000-0000-000000000001'),
      current_date - 2,
      'f5000000-0000-0000-0000-000000000001',
      array[0,0,0,0]::numeric[], 5, '08:00', false, ''
    );
    raise exception 'Pre-shift feed was accepted';
  exception when sqlstate '22023' then null;
  end;
end $$;

-- A stocked active target must be closed by the farmer first.
select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'id', 'f3000000-0000-0000-0000-000000000002',
    'farm_id', 'f2000000-0000-0000-0000-000000000001',
    'name', 'Reusable Pond', 'species', 'VANNAMEI',
    'purchased_pl', 0, 'check_tray_count', 3,
    'planned_total_seed', 100000,
    'planned_stocking_date', current_date - 5,
    'hatchery_name', 'Earlier hatchery',
    'boundary_geojson',
    '{"type":"Polygon","coordinates":[[[81.004,16],[81.005,16],[81.005,16.001],[81.004,16]]]}'::jsonb
  ), null, null
);
select public.start_quick_cycle(
  'f3000000-0000-0000-0000-000000000002'
);
select pg_temp.assert_true(
  (select (q->>'destination_needs_close')::boolean
  from public.preview_nursery_shift(
    'f3000000-0000-0000-0000-000000000001',
    'f3000000-0000-0000-0000-000000000002',
    100000, current_date
  ) q),
  'Preview asks for manual closure of stocked active destination'
);
do $$
begin
  begin
    perform public.shift_nursery_crop(
      'f4000000-0000-0000-0000-000000000002',
      'f3000000-0000-0000-0000-000000000001',
      'f3000000-0000-0000-0000-000000000002',
      null, 100000, current_date
    );
    raise exception 'Active destination was replaced';
  exception when sqlstate '22023' then null;
  end;
end $$;
select public.close_pond_cycle(
  'f3000000-0000-0000-0000-000000000002'
);
select public.shift_nursery_crop(
  'f4000000-0000-0000-0000-000000000002',
  'f3000000-0000-0000-0000-000000000001',
  'f3000000-0000-0000-0000-000000000002',
  null, 100000, current_date
) as replacement_pond_id \gset
select pg_temp.assert_true(
  (select name = 'Reusable Pond' and nursery_effective_date = current_date
   from public.ponds where id = :'replacement_pond_id'::uuid) and
  (select status = 'CLOSED' and name = 'Reusable Pond'
   from public.ponds
   where id = 'f3000000-0000-0000-0000-000000000002') and
  (select count(*) = 2 from public.pond_nursery_transfers
   where source_pond_id = 'f3000000-0000-0000-0000-000000000001'),
  'Closed destination history survives under old ID; new crop gets same name'
);
select pg_temp.assert_true(
  (select (q->>'share_percent')::numeric = 20 and
  (q->>'source_remaining_pl_before')::bigint = 300000
  from public.preview_nursery_shift(
    'f3000000-0000-0000-0000-000000000001', null,
    100000, current_date
  ) q),
  'Later shifts still divide by original 500000, not remaining 300000'
);

-- Feed can be entered on arrival day. Older corrections update all carried
-- feed and feed-cost shares, including a further shift from the first child.
select public.save_daily_feed_record(
  :'destination_pond_id'::uuid, current_date - 1,
  'f5000000-0000-0000-0000-000000000001',
  array[0,0,0,0]::numeric[], 5, '08:00', false, 'Fed on arrival day'
);
select public.shift_nursery_crop(
  'f4000000-0000-0000-0000-000000000003',
  :'destination_pond_id'::uuid, null,
  jsonb_build_object(
    'name', 'Pond C', 'check_tray_count', 2,
    'boundary_geojson',
    '{"type":"Polygon","coordinates":[[[81.006,16],[81.007,16],[81.007,16.001],[81.006,16]]]}'::jsonb
  ), 20000, current_date
) as nested_pond_id \gset
select pg_temp.assert_true(
  (select inherited_feed_kg = 3 from public.pond_nursery_transfers
   where id = 'f4000000-0000-0000-0000-000000000003'),
  'A later child inherits 20 percent of parent carryover plus direct feed'
);

reset role;
update public.pond_feed_entries set created_at = now() - interval '20 days'
where pond_id = 'f3000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.save_daily_feed_record(
  'f3000000-0000-0000-0000-000000000001', current_date - 2,
  'f5000000-0000-0000-0000-000000000001',
  array[0,0,0,0]::numeric[], 60, '08:00', false, 'Older feed corrected'
);
select pg_temp.assert_true(
  (select inherited_feed_kg = 12 from public.pond_nursery_transfers
   where id = 'f4000000-0000-0000-0000-000000000001') and
  (select inherited_feed_kg = 12 from public.pond_nursery_transfers
   where id = 'f4000000-0000-0000-0000-000000000002') and
  (select inherited_feed_kg = 3.4 from public.pond_nursery_transfers
   where id = 'f4000000-0000-0000-0000-000000000003') and
  (select feed_cost_rupees = 340 from public.pond_nursery_transfer_allocations
   where transfer_id = 'f4000000-0000-0000-0000-000000000003') and
  (select sum(feed_cost) = 6500 from (
     select feed_cost from public.get_pond_financials(
       'f3000000-0000-0000-0000-000000000001')
     union all select feed_cost from public.get_pond_financials(
       :'destination_pond_id'::uuid)
     union all select feed_cost from public.get_pond_financials(
       :'replacement_pond_id'::uuid)
     union all select feed_cost from public.get_pond_financials(
       :'nested_pond_id'::uuid)) costs) and
  (select coalesce(sum(quantity_kg),0) = 60 from public.pond_feed_entries
   where pond_id = 'f3000000-0000-0000-0000-000000000001'
     and feed_date = current_date - 2),
  'Older feed correction updates nested carryover and conserves farm feed cost'
);
select public.save_daily_feed_record(
  'f3000000-0000-0000-0000-000000000001', current_date,
  'f5000000-0000-0000-0000-000000000001',
  array[0,0,0,0]::numeric[], 4, '10:00', false, 'Source fed today'
);
select public.save_daily_feed_record(
  :'replacement_pond_id'::uuid, current_date,
  'f5000000-0000-0000-0000-000000000001',
  array[0,0,0,0]::numeric[], 3, '10:00', false, 'Destination fed today'
);
select pg_temp.assert_true(
  (select count(*) = 1 from public.pond_feed_entries
   where pond_id = :'replacement_pond_id'::uuid
     and feed_date = current_date and quantity_kg = 3) and
  (select count(*) = 1 from public.pond_feed_entries
   where pond_id = 'f3000000-0000-0000-0000-000000000001'
     and feed_date = current_date and quantity_kg = 4),
  'Both source and new destination accept feed on the same shift day'
);

do $$
begin
  begin
    perform public.create_pond_with_initial_costs(
      jsonb_build_object(
        'farm_id', 'f2000000-0000-0000-0000-000000000001',
        'name', ' reusable pond ', 'species', 'VANNAMEI',
        'purchased_pl', 0, 'check_tray_count', 2,
        'planned_total_seed', 20000,
        'planned_stocking_date', current_date,
        'hatchery_name', 'New hatchery',
        'boundary_geojson',
        '{"type":"Polygon","coordinates":[[[81.008,16],[81.009,16],[81.009,16.001],[81.008,16]]]}'::jsonb
      ), null, null
    );
    raise exception 'Duplicate active pond name was accepted';
  exception when unique_violation then null;
  end;
end $$;
select public.close_pond_cycle(:'replacement_pond_id'::uuid);
select public.create_pond_with_initial_costs(
  jsonb_build_object(
    'farm_id', 'f2000000-0000-0000-0000-000000000001',
    'name', 'Reusable Pond', 'species', 'VANNAMEI',
    'purchased_pl', 0, 'check_tray_count', 2,
    'planned_total_seed', 20000,
    'planned_stocking_date', current_date,
    'hatchery_name', 'New hatchery',
    'boundary_geojson',
    '{"type":"Polygon","coordinates":[[[81.008,16],[81.009,16],[81.009,16.001],[81.008,16]]]}'::jsonb
  ), null, null
) as reused_name_pond_id \gset
select public.start_quick_cycle(:'reused_name_pond_id'::uuid);
select pg_temp.assert_true(
  (select count(*) = 3 from public.ponds
   where farm_id = 'f2000000-0000-0000-0000-000000000001'
     and name = 'Reusable Pond') and
  (select count(*) = 2 from public.ponds
   where farm_id = 'f2000000-0000-0000-0000-000000000001'
     and name = 'Reusable Pond' and status = 'CLOSED'
     and stocking_date is not null and closed_at is not null) and
  (select status = 'ACTIVE' and stocking_date = current_date
   from public.ponds where id = :'reused_name_pond_id'::uuid),
  'Closed pond names remain in dated history and can be reused for new crop'
);

-- Full depletion is not silently converted to a source closure.
do $$
begin
  begin
    perform public.preview_nursery_shift(
      'f3000000-0000-0000-0000-000000000001', null,
      300000, current_date
    );
    raise exception 'Full depletion was accepted';
  exception when sqlstate '22023' then null;
  end;
end $$;

select set_config('request.jwt.claim.sub',
  'f1000000-0000-0000-0000-000000000002', true);
select pg_temp.assert_true(
  (select count(*) = 0 from public.pond_nursery_transfers) and
  (select count(*) = 0 from public.pond_nursery_transfer_allocations),
  'Other farmer cannot read operational or financial transfer rows'
);
do $$
begin
  begin
    perform public.preview_nursery_shift(
      'f3000000-0000-0000-0000-000000000001', null,
      1000, current_date
    );
    raise exception 'Other farmer could preview private finance';
  exception when sqlstate '42501' then null;
  end;
end $$;
rollback;
