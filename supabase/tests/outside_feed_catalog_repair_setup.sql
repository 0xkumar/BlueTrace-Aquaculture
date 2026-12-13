\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';

-- Persist a real Store feeding before repairing a database with the old Save RPC.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a2100000-0000-0000-0000-000000000001','+919700000096','{"full_name":"Outside feed repair owner"}'),
 ('a2100000-0000-0000-0000-000000000002','+919700000097','{"full_name":"Other repair owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a2200000-0000-0000-0000-000000000001','Outside feed repair farm',
  'a2100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name,stage,species_scope,active) values
 ('a2500000-0000-0000-0000-000000000001','Repair catalog','Grower','GROWER','VANNAMEI',true);
select set_config('request.jwt.claim.sub','a2100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','a2300000-0000-0000-0000-000000000001',
 'farm_id','a2200000-0000-0000-0000-000000000001',
 'name','Outside feed repair pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
do $$ begin
 if to_regprocedure('public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric)') is not null then
  perform public.create_pond_cycle('a2300000-0000-0000-0000-000000000001','a2400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date)::date,4,'Test','VANNAMEI',0);
 else
  perform public.create_pond_cycle('a2300000-0000-0000-0000-000000000001','a2400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date)::date,4,'Test','VANNAMEI');
 end if;
end $$;
-- Two 50kg lots at 40/kg and 80/kg exercise actual FIFO return/reallocation.
select public.add_inventory_purchase('a2600000-0000-0000-0000-000000000001','a2200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,2,'bags',25,'bags',1000) product \gset
select public.add_inventory_purchase('a2600000-0000-0000-0000-000000000002','a2200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,2,'bags',25,'bags',2000);
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000001','date',current_date,'session',1,
 'name','Avanti Feed 2','quantity',60,'inventory_product_id',:'product'
)));
commit;
