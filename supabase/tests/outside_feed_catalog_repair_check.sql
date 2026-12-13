\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select set_config('request.jwt.claim.sub','a2100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select product_id product from public.inventory_receipts where id='a2600000-0000-0000-0000-000000000001' \gset
select pg_temp.check_it((select sum(remaining)=40 from public.inventory_receipts where product_id=:'product'),'Repair preserves existing stock');
reset role;
select pg_temp.check_it((select quantity_kg=60 and cost_snapshot=2800 from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000001'),'Repair preserves the saved FIFO feeding');
set local role authenticated;

-- A new admin-catalog outside feed now succeeds and retries remain idempotent.
do $$ declare payload jsonb; begin
 payload:=jsonb_build_array(jsonb_build_object('id','a2700000-0000-0000-0000-000000000002','date',current_date,'session',2,
  'name','Repair catalog Grower','quantity',5,'feed_product_id','a2500000-0000-0000-0000-000000000001'));
 perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,payload);
 perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,payload);
end $$;
select pg_temp.check_it((select count(*)=1 from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000002'),'Outside retry creates no duplicate');
reset role;
select pg_temp.check_it((select inventory_product_id is null and feed_product_id='a2500000-0000-0000-0000-000000000001' and unit_price_snapshot is null and cost_snapshot is null from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000002'),'Outside catalog identity is retained without invented price');
set local role authenticated;
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000002','date',current_date,'session',2,'name','Repair catalog Grower','quantity',7,
 'feed_product_id','a2500000-0000-0000-0000-000000000001','expected_revision',(select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000002')
)));
select pg_temp.check_it((select sum(remaining)=40 from public.inventory_receipts where product_id=:'product'),'Outside save/edit never consumes Store stock');

-- Switch the existing Store feeding to outside and back, retaining real FIFO.
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000001','date',current_date,'session',1,'name','Repair catalog Grower','quantity',60,
 'feed_product_id','a2500000-0000-0000-0000-000000000001','expected_revision',(select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000001')
)));
select pg_temp.check_it((select sum(remaining)=100 from public.inventory_receipts where product_id=:'product'),'Store-to-outside restores both original lots');
select pg_temp.check_it(not exists(select 1 from public.inventory_usage where pond_id='a2300000-0000-0000-0000-000000000001'),'Outside feeds have no Store allocations');
do $$ declare payload jsonb; product uuid; begin
 select product_id into product from public.inventory_receipts where id='a2600000-0000-0000-0000-000000000001';
 payload:=jsonb_build_array(jsonb_build_object('id','a2700000-0000-0000-0000-000000000001','date',current_date,'session',1,
  'name','Avanti Feed 2','quantity',75,'inventory_product_id',product,
  'expected_revision',(select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000001')));
 perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,payload);
 perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,payload);
end $$;
select pg_temp.check_it((select remaining=0 from public.inventory_receipts where id='a2600000-0000-0000-0000-000000000001'),'Outside-to-Store consumes the oldest lot first');
select pg_temp.check_it((select remaining=25 from public.inventory_receipts where id='a2600000-0000-0000-0000-000000000002'),'Outside-to-Store retry only consumes 25kg of the second lot');
reset role;
select pg_temp.check_it((select cost_snapshot=4000 from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000001'),'FIFO cost remains 50kg at 40 plus 25kg at 80');
set local role authenticated;

-- Manual names and remembered manual UUIDs remain outside and editable.
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000003','date',current_date,'session',3,'name','Repair remembered manual feed','quantity',3
)));
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000004','date',current_date,'session',4,'name','Repair remembered manual feed','quantity',2,
 'feed_product_id',(select feed_product_id from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000003')
)));
select public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2700000-0000-0000-0000-000000000003','date',current_date,'session',3,'name','Repair remembered manual feed','quantity',4,
 'feed_product_id',(select feed_product_id from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000003'),
 'expected_revision',(select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000003')
)));
select pg_temp.check_it((select count(*)=2 and count(distinct feed_product_id)=1 and bool_and(inventory_product_id is null) from public.pond_feed_entries where id in ('a2700000-0000-0000-0000-000000000003','a2700000-0000-0000-0000-000000000004')),'Remembered manual product is reused without Store links');
select pg_temp.check_it((select not active and stage='FARMER_MANUAL_NAME' from public.feed_products where brand='' and product_name='Repair remembered manual feed'),'Manual product is not published in the admin catalog');
select pg_temp.check_it((select sum(remaining)=25 from public.inventory_receipts where product_id=:'product'),'Manual saves and edits leave Store alone');

-- Delete protections survive replacing the Save function.
select public.delete_pond_record_entry('a2300000-0000-0000-0000-000000000001',true,'a2700000-0000-0000-0000-000000000002',
 (select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000002'));
do $$ begin
 begin
  perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
   'id','a2700000-0000-0000-0000-000000000002','date',current_date,'session',2,'name','Repair catalog Grower','quantity',7,
   'feed_product_id','a2500000-0000-0000-0000-000000000001')));
  raise exception 'FAILED: Deleted outside feed was restored';
 exception when sqlstate '40001' then
  if sqlerrm<>'This entry was deleted elsewhere. Reload before adding a new entry.' then raise; end if;
 end;
end $$;
select public.delete_pond_record_entry('a2300000-0000-0000-0000-000000000001',true,'a2700000-0000-0000-0000-000000000001',
 (select updated_at from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000001'));
select pg_temp.check_it((select sum(remaining)=100 from public.inventory_receipts where product_id=:'product'),'Deleting Store feeding restores its FIFO stock');
do $$ declare product uuid; begin
 select product_id into product from public.inventory_receipts where id='a2600000-0000-0000-0000-000000000001';
 begin
  perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
   'id','a2700000-0000-0000-0000-000000000001','date',current_date,'session',1,'name','Avanti Feed 2','quantity',75,'inventory_product_id',product)));
  raise exception 'FAILED: Deleted Store feed was restored';
 exception when sqlstate '40001' then
  if sqlerrm<>'This entry was deleted elsewhere. Reload before adding a new entry.' then raise; end if;
 end;
 begin
  perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(
   jsonb_build_object('id','a2700000-0000-0000-0000-000000000005','date',current_date,'session',5,'name','Repair catalog Grower','quantity',2,'feed_product_id','a2500000-0000-0000-0000-000000000001'),
   jsonb_build_object('id','a2700000-0000-0000-0000-000000000006','date',current_date,'session',6,'name','Avanti Feed 2','quantity',101,'inventory_product_id',product)));
  raise exception 'FAILED: Oversold mixed batch was accepted';
 exception when sqlstate '22023' then null;
 end;
end $$;
select pg_temp.check_it(not exists(select 1 from public.pond_feed_entries where id in ('a2700000-0000-0000-0000-000000000005','a2700000-0000-0000-0000-000000000006')),'Failed mixed batch leaves no partial outside record');
select pg_temp.check_it((select sum(remaining)=100 from public.inventory_receipts where product_id=:'product'),'Failed or deleted retries leave stock intact');
select set_config('request.jwt.claim.sub','a2100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
   'id',gen_random_uuid(),'date',current_date,'session',7,'name','Unauthorized feed','quantity',1,'feed_product_id','a2500000-0000-0000-0000-000000000001')));
  raise exception 'FAILED: Another owner saved outside feed';
 exception when insufficient_privilege then null;
 end;
end $$;
rollback;
