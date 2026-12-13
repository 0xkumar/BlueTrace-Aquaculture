\set ON_ERROR_STOP on
begin;
create function pg_temp.check_lifecycle(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('e1e10000-0000-0000-0000-000000000001','+919700009801','{"full_name":"Lifecycle owner"}'),
 ('e1e10000-0000-0000-0000-000000000002','+919700009802','{"full_name":"Lifecycle manager","user_type":"MANAGER"}'),
 ('e1e10000-0000-0000-0000-000000000003','+919700009803','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('e1e20000-0000-0000-0000-000000000001','Lifecycle farm','e1e10000-0000-0000-0000-000000000001'),
 ('e1e20000-0000-0000-0000-000000000002','Other farm','e1e10000-0000-0000-0000-000000000003');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level) values
 ('e1e21000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','e1e10000-0000-0000-0000-000000000002','MANAGER','READ');
select set_config('request.jwt.claim.sub','e1e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','e1e30000-0000-0000-0000-000000000001',
 'farm_id','e1e20000-0000-0000-0000-000000000001','name','Pond A','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('e1e30000-0000-0000-0000-000000000001','e1e40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Hatchery','VANNAMEI',0);
select public.create_pond_with_initial_costs(jsonb_build_object('id','e1e30000-0000-0000-0000-000000000002',
 'farm_id','e1e20000-0000-0000-0000-000000000001','name','Pond B','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
reset role;
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('e1e21000-0000-0000-0000-000000000001','e1e30000-0000-0000-0000-000000000001','READ');
insert into public.farm_invitations(farm_id,mobile,role,pond_ids,permission_level,invited_by,invite_code) values
 ('e1e20000-0000-0000-0000-000000000001','+919700009804','WORKER',array['e1e30000-0000-0000-0000-000000000001']::uuid[],'READ','e1e10000-0000-0000-0000-000000000001','before-reset-code');
insert into public.pond_blocks(id,user_id,name) values('e1eb0000-0000-0000-0000-000000000001','e1e10000-0000-0000-0000-000000000001','Block A');
insert into public.pond_block_members(user_id,block_id,pond_id) values('e1e10000-0000-0000-0000-000000000001','e1eb0000-0000-0000-0000-000000000001','e1e30000-0000-0000-0000-000000000001');
insert into public.pond_stars(user_id,pond_id) values('e1e10000-0000-0000-0000-000000000001','e1e30000-0000-0000-0000-000000000001');
set local role authenticated;

-- Repeated names are valid pack variants; exact definitions are reused.
do $$ declare a uuid; b uuid; c uuid; repeated uuid; begin
 a:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','Probiotics','XYZ',null,null,10,'kg',1,'bottles',1000,null,current_date);
 b:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000002','e1e20000-0000-0000-0000-000000000001','Probiotics','xyz',null,null,20,'kg',2,'buckets',1800,null,current_date);
 c:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000003','e1e20000-0000-0000-0000-000000000001','Probiotics','XYZ',null,null,10,'L',1,'bottles',1000,null,current_date);
 repeated:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000004','e1e20000-0000-0000-0000-000000000001','Probiotics','  xYz ',null,null,5,'kg',1,'BOTTLES',500,null,current_date);
 perform pg_temp.check_lifecycle(a<>b and b<>c and a=repeated,'Pack identity includes size, package and measurement; case aliases reuse exact variant');
 a:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000005','e1e20000-0000-0000-0000-000000000001','Probiotics','Custom',null,null,10,'kg',1,'Big Sack',1000,null,current_date);
 repeated:=public.add_store_purchase('e1e50000-0000-0000-0000-000000000006','e1e20000-0000-0000-0000-000000000001','Probiotics','Custom',null,null,10,'kg',1,' BIG  SACK ',1000,null,current_date);
 perform pg_temp.check_lifecycle(a=repeated,'Custom package whitespace aliases reuse the same variant');
 perform pg_temp.check_lifecycle((select previous_quantity=0 from public.inventory_receipts where id='e1e50000-0000-0000-0000-000000000002'),'New variant has its own balance');
 perform public.edit_inventory_purchase(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000001',20,'kg',1000,current_date,0,
  jsonb_build_object('category','Probiotics','name','XYZ','package_weight',2,'package_unit','bottles'));
 perform pg_temp.check_lifecycle((select r.quantity=20 and r.total_cost=1000 and p.package_weight=2 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where r.id='e1e50000-0000-0000-0000-000000000001'),'Correct original purchase without changing the other variant');
 perform public.set_store_variant_retired('e1e20000-0000-0000-0000-000000000001',b,true);
 begin
  perform public.add_store_purchase(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','Probiotics','XYZ',null,null,5,'kg',2,'buckets',100,null,current_date);
  raise exception 'FAILED: retired variant accepted a new purchase';
 exception when sqlstate '22023' then null; end;
 perform public.set_store_variant_retired('e1e20000-0000-0000-0000-000000000001',b,false);
end $$;

-- FIFO skips blocked lots; mixed receipts are linked to exactly one feed day.
select public.add_inventory_purchase('e1e50000-0000-0000-0000-000000000010','e1e20000-0000-0000-0000-000000000001','Feed','CP','CP',2,10,'kg',25,'bags',1000) product \gset
select public.add_inventory_purchase('e1e50000-0000-0000-0000-000000000011','e1e20000-0000-0000-0000-000000000001','Feed','CP','CP',2,10,'kg',25,'bags',2000);
select public.set_store_purchase_blocked('e1e60000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010',true,0);
select public.set_store_purchase_blocked('e1e60000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010',true,0);
select public.save_inventory_feed_record('e1e30000-0000-0000-0000-000000000001',current_date-1,null,array[0,0,0,0]::numeric[],4,'08:00','',:'product');
do $$ declare item jsonb; begin
 item:=public.get_store_purchase_dependencies('e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000011');
 perform pg_temp.check_lifecycle(jsonb_array_length(item->'items')=1 and (item->>'remaining')::numeric=6,'Only the available receipt supplies feed');
 perform pg_temp.check_lifecycle((public.get_store_purchase_dependencies('e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010')->>'remaining')::numeric=10,'Blocked receipt retains physical quantity');
 begin
  perform public.remove_inventory_stock(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001',(select product_id from public.inventory_receipts where id='e1e50000-0000-0000-0000-000000000010'),7,'kg');
  raise exception 'FAILED: removal consumed blocked stock';
 exception when sqlstate '22023' then null; end;
end $$;
select public.delete_pond_record_entry('e1e30000-0000-0000-0000-000000000001',true,
 (select id from public.pond_feed_entries where pond_id='e1e30000-0000-0000-0000-000000000001' limit 1),
 (select updated_at from public.pond_feed_entries where pond_id='e1e30000-0000-0000-0000-000000000001' limit 1));
select public.delete_store_purchase(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000011','purchase',0);

-- A removal has a deliberate, audited reversal and then stops blocking deletion.
select public.set_store_purchase_blocked(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010',false,1);
select public.remove_inventory_stock('e1e70000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001',:'product',2,'kg');
select public.delete_store_removal('e1e70000-0000-0000-0000-000000000002','e1e20000-0000-0000-0000-000000000001','e1e70000-0000-0000-0000-000000000001',0);
select public.delete_store_removal('e1e70000-0000-0000-0000-000000000002','e1e20000-0000-0000-0000-000000000001','e1e70000-0000-0000-0000-000000000001',0);
select public.save_inventory_feed_record('e1e30000-0000-0000-0000-000000000001',current_date-1,null,array[0,0,0,0]::numeric[],1,'08:00','',:'product');
-- Compact editing reuses a detailed editor's allocation instead of doubling it.
select public.save_pond_record_entries('e1e30000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','e1e90000-0000-0000-0000-000000000001','date',current_date-2,'session',1,
 'name','CP Feed 2','quantity',2,'inventory_product_id',:'product')));
select public.save_inventory_feed_record('e1e30000-0000-0000-0000-000000000001',current_date-2,null,array[3,0,0,0]::numeric[],3,'08:00','',:'product');
select pg_temp.check_lifecycle((select count(*)=1 and sum(quantity)=3 from public.inventory_usage where pond_id='e1e30000-0000-0000-0000-000000000001' and activity_date=current_date-2),'Compact edit reuses the grouped daily allocation');
select public.add_inventory_purchase('e1e50000-0000-0000-0000-000000000012','e1e20000-0000-0000-0000-000000000001','Feed','CP','CP',2,10,'kg',20,'bags',1000) second_pack \gset
select public.save_pond_record_entries('e1e30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','e1e90000-0000-0000-0000-000000000002','date',current_date-3,'session',1,'name','CP Feed 2','quantity',1,'inventory_product_id',:'product'),
 jsonb_build_object('id','e1e90000-0000-0000-0000-000000000003','date',current_date-3,'session',2,'name','CP Feed 2','quantity',1,'inventory_product_id',:'second_pack')));
do $$ begin
 begin
  perform public.save_inventory_feed_record('e1e30000-0000-0000-0000-000000000001',current_date-3,null,array[1,1,0,0]::numeric[],2,'08:00','',
   (select product_id from public.inventory_receipts where id='e1e50000-0000-0000-0000-000000000010'));
  raise exception 'FAILED: compact edit merged different pack variants';
 exception when raise_exception then
  if sqlerrm not like 'Use Daily records%' then raise; end if;
 end;
end $$;
reset role;
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='e1e40000-0000-0000-0000-000000000001';
set local role authenticated;
do $$ declare dependency jsonb; entry record; begin
 dependency:=public.get_store_purchase_dependencies('e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010');
 perform pg_temp.check_lifecycle((dependency->>'protected')::boolean,'Closed cycle protects supplying receipt');
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010',10,'kg',0,current_date,2);
  raise exception 'FAILED: ordinary edit rewrote closed cycle cost'; exception when sqlstate '22023' then null; end;
 select id,updated_at into entry from public.pond_feed_entries where pond_id='e1e30000-0000-0000-0000-000000000001' limit 1;
 begin
  perform public.delete_pond_record_entry('e1e30000-0000-0000-0000-000000000001',true,entry.id,entry.updated_at);
  raise exception 'FAILED: closed record deleted from an active pond'; exception when sqlstate '22023' then null; end;
 perform public.set_store_purchase_blocked(gen_random_uuid(),'e1e20000-0000-0000-0000-000000000001','e1e50000-0000-0000-0000-000000000010',true,2);
end $$;

-- Reset deletes all setup and access and fences stale device writes.
select public.reset_farm_data('e1e80000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','Lifecycle farm') new_farm \gset
select pg_temp.check_lifecycle(public.reset_farm_data('e1e80000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001','Lifecycle farm')=:'new_farm'::uuid,'Retry returns same new farm');
select pg_temp.check_lifecycle(jsonb_array_length(public.get_inventory_stock(:'new_farm'))=0,'Reset starts with empty Store');
select pg_temp.check_lifecycle((select count(*)=0 from public.ponds where farm_id=:'new_farm'),'Pond setup is deleted');
select pg_temp.check_lifecycle(not public.can_write_pond('e1e30000-0000-0000-0000-000000000001'),'Old devices lose pond access');
reset role;
select pg_temp.check_lifecycle(not exists(select 1 from public.farms where id='e1e20000-0000-0000-0000-000000000001'),'Old farm is physically removed');
select pg_temp.check_lifecycle(not exists(select 1 from public.farm_members where farm_id=:'new_farm'),'Team access removed');
select pg_temp.check_lifecycle(not exists(select 1 from public.farm_invitations where invite_code='before-reset-code'),'Old invitations removed');
select pg_temp.check_lifecycle(not exists(select 1 from public.pond_blocks where id='e1eb0000-0000-0000-0000-000000000001'),'Farm-only blocks removed');
select pg_temp.check_lifecycle((select archived_at is null from public.farms where id='e1e20000-0000-0000-0000-000000000002'),'Other farm untouched');
rollback;
