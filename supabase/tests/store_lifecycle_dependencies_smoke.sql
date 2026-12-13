\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_reprice_nursery(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a2e10000-0000-0000-0000-000000000001','+919700007681','{"full_name":"Reprice nursery owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a2e20000-0000-0000-0000-000000000001','Reprice nursery farm','a2e10000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','a2e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','a2e30000-0000-0000-0000-000000000001','farm_id','a2e20000-0000-0000-0000-000000000001',
 'name','Reprice nursery A','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record('a2e40000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 current_date,false,500000,0,0.002,1000,0);
select public.start_pond_cycle('a2e30000-0000-0000-0000-000000000001','a2e50000-0000-0000-0000-000000000001',
 500000,current_date-25,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0,true);
reset role;
update public.pond_crop_cycles set previous_feed_through=stocking_date where id='a2e50000-0000-0000-0000-000000000001';
set local role authenticated;
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000002','a2e20000-0000-0000-0000-000000000001',
 'Probiotics','Reprice Bio',null,null,10,'kg',1,'packets',500) bio_item \gset
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000001','date',current_date-3,'session',1,
 'name','Avanthi Feed 2','quantity',50,'inventory_product_id',:'feed_item')));
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000002','date',current_date-3,
 'name','Reprice Bio','quantity',1,'inventory_product_id',:'bio_item')));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('a2e30000-0000-0000-0000-000000000001',current_date-25,'Transportation',200,auth.uid()),
 ('a2e30000-0000-0000-0000-000000000001',current_date-3,'Electricity',40,auth.uid());
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000001',
 'a2e30000-0000-0000-0000-000000000001',null,jsonb_build_object(
 'name','Reprice nursery B','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.01,16],[81.011,16],[81.011,16.001],[81.01,16]]]}'::jsonb
 ),100000,current_date-2) destination_b \gset
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000002',:'destination_b'::uuid,null,jsonb_build_object(
 'name','Reprice nursery C','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb
 ),50000,current_date-1) destination_c \gset

reset role;
select pg_temp.check_reprice_nursery(public.store_cycle_is_protected('a2e50000-0000-0000-0000-000000000001'), 'Nursery source history is protected');
select pg_temp.check_reprice_nursery(public.store_pl_purchase_is_protected('a2e40000-0000-0000-0000-000000000001'), 'Nursery PL cost pool is protected');
set local role authenticated;
do $$ begin
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000001','a2e60000-0000-0000-0000-000000000002',10,'kg',0,current_date,0);
  raise exception 'FAILED: transferred treatment cost changed'; exception when sqlstate '22023' then null; end;
 begin
  perform public.edit_store_pl_record(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000001','a2e40000-0000-0000-0000-000000000001',current_date,500000,0,0.004,2000,0,0);
  raise exception 'FAILED: transferred PL cost changed'; exception when sqlstate '22023' then null; end;
end $$;
select public.set_store_purchase_blocked(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000001','a2e60000-0000-0000-0000-000000000002',true,0);
select pg_temp.check_reprice_nursery((select remaining=9 from public.inventory_receipts where id='a2e60000-0000-0000-0000-000000000002'),'Blocking preserves transferred treatment quantity');
rollback;
