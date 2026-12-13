begin;

insert into auth.users(id,phone,raw_user_meta_data) values(
  '31000000-0000-0000-0000-000000000001',
  '+919100000001',
  '{"full_name":"Biomass Test Farmer","user_type":"FARMER"}'::jsonb
);

insert into public.farms(id,owner_user_id,name) values(
  '32000000-0000-0000-0000-000000000001',
  '31000000-0000-0000-0000-000000000001',
  'Biomass Test Farm'
);

insert into public.feed_products(id,brand,product_name,species_scope) values(
  '33000000-0000-0000-0000-000000000001',
  'Test Feed',
  'Tiger Grower',
  'TIGER'
);

insert into public.ponds(
  id,farm_id,name,species,stocking_date,purchased_pl,bonus_pl,created_by,boundary_geojson
) values
  (
    '34000000-0000-0000-0000-000000000001',
    '32000000-0000-0000-0000-000000000001',
    'DOC 1 Pond','TIGER',current_date,100000,0,
    '31000000-0000-0000-0000-000000000001',
    '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'
  ),
  (
    '34000000-0000-0000-0000-000000000002',
    '32000000-0000-0000-0000-000000000001',
    'DOC 20 Pond','TIGER',current_date-19,100000,0,
    '31000000-0000-0000-0000-000000000001',
    '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'
  ),
  (
    '34000000-0000-0000-0000-000000000003',
    '32000000-0000-0000-0000-000000000001',
    'DOC 20 Feed Only','TIGER',current_date-19,100000,0,
    '31000000-0000-0000-0000-000000000001',
    '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'
  );

insert into public.count_samples(
  pond_id,sample_date,count_value,entered_by
) values
  ('34000000-0000-0000-0000-000000000001',current_date,50,
   '31000000-0000-0000-0000-000000000001'),
  ('34000000-0000-0000-0000-000000000002',current_date,50,
   '31000000-0000-0000-0000-000000000001');

insert into public.pond_feed_entries(
  pond_id,feed_date,session_number,feed_product_id,quantity_kg,
  unit_price_snapshot,entered_by
) values
  ('34000000-0000-0000-0000-000000000001',current_date,1,
   '33000000-0000-0000-0000-000000000001',50,100,
   '31000000-0000-0000-0000-000000000001'),
  ('34000000-0000-0000-0000-000000000002',current_date,1,
   '33000000-0000-0000-0000-000000000001',50,100,
   '31000000-0000-0000-0000-000000000001'),
  ('34000000-0000-0000-0000-000000000003',current_date,1,
   '33000000-0000-0000-0000-000000000001',40,100,
   '31000000-0000-0000-0000-000000000001');

do $$
declare v_metric public.pond_metric_snapshots;
begin
  if exists(
    select 1 from public.pond_metric_snapshots
    where pond_id='34000000-0000-0000-0000-000000000001'
  ) then
    raise exception 'DOC 1 pond must not have a biomass snapshot';
  end if;

  select * into v_metric
  from public.pond_metric_snapshots
  where pond_id='34000000-0000-0000-0000-000000000002'
  order by calculated_at desc limit 1;

  if not found then raise exception 'DOC 20 pond is missing its snapshot'; end if;
  if abs(v_metric.average_daily_feed_kg-50)>0.001 then
    raise exception 'Expected 50 kg average feed, got %',v_metric.average_daily_feed_kg;
  end if;
  if abs(v_metric.estimated_biomass_kg-1562.5)>0.001 then
    raise exception 'Expected 1562.5 kg biomass, got %',v_metric.estimated_biomass_kg;
  end if;
  if v_metric.estimated_population<>78125 then
    raise exception 'Expected 78125 shrimp, got %',v_metric.estimated_population;
  end if;
  if (v_metric.calculation_payload_json->>'feed_percent')::numeric<>3.2 then
    raise exception 'Expected the Tiger 3.2 percent rule';
  end if;

  select * into v_metric
  from public.pond_metric_snapshots
  where pond_id='34000000-0000-0000-0000-000000000003'
  order by calculated_at desc limit 1;
  if not found or v_metric.average_daily_feed_kg<>40 then
    raise exception 'DOC 20 feed history must be visible without a count';
  end if;
  if v_metric.estimated_biomass_kg is not null then
    raise exception 'Biomass must stay empty without size/count data';
  end if;
  if v_metric.calculation_payload_json->>'method'<>'WAITING_FOR_SIZE' then
    raise exception 'Expected WAITING_FOR_SIZE snapshot';
  end if;
end $$;

rollback;
select 'FEED_DERIVED_BIOMASS_SMOKE_OK';
