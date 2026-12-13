\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$ begin if v is distinct from true then raise exception 'FAILED: %',label;end if;end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1100000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Inline owner"}'),
 ('a1100000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values('a1200000-0000-0000-0000-000000000001','Inline farm','a1100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1300000-0000-0000-0000-000000000001','farm_id','a1200000-0000-0000-0000-000000000001','name','Inline pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI');
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000001','a1200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,4,'bags',25,'bags',1000) feed_a \gset
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000002','a1200000-0000-0000-0000-000000000001','Feed','CP','CP',3,4,'bags',25,'bags',2000) feed_b \gset
select public.add_inventory_purchase('a1500000-0000-0000-0000-000000000003','a1200000-0000-0000-0000-000000000001','Probiotics','GutPro',null,null,10,'kg',1,'packets',1000) bio \gset
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Feed A','session',1,'quantity',10,'inventory_product_id',:'feed_a'),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000002','date',current_date,'name','Feed B','session',2,'quantity',12,'inventory_product_id',:'feed_b'),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000003','date',current_date,'name','Outside feed','session',3,'quantity',8))) first_batch \gset
-- Same IDs and payload are safe after a response is lost.
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Feed A','session',1,'quantity',10,'inventory_product_id',:'feed_a')));
select pg_temp.check_it((select count(*)=3 from public.pond_feed_entries where pond_id='a1300000-0000-0000-0000-000000000001'),'Retry has no duplicate feed');
select pg_temp.check_it((select remaining=90 from public.inventory_receipts where product_id=:'feed_a'),'Feed A deducted once');
select pg_temp.check_it((select remaining=88 from public.inventory_receipts where product_id=:'feed_b'),'Feed B independent');
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000004','date',current_date,'name','Outside feed','session',4,'quantity',4),
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000005','date',current_date,'name','Feed B','session',5,'quantity',5,'inventory_product_id',:'feed_b')));
select pg_temp.check_it((select count(*)=5 and sum(quantity_kg)=39 from public.pond_feed_entries where pond_id='a1300000-0000-0000-0000-000000000001'),'Five actual feeds preserve earlier entries');
reset role;
select pg_temp.check_it((select cost_snapshot is null from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000003'),'Outside feed has unknown price');
set local role authenticated;
-- Revision-protected correction returns only the reduction.
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a1600000-0000-0000-0000-000000000001','date',current_date,'name','Feed A','session',1,'quantity',7,'inventory_product_id',:'feed_a','expected_revision',(select updated_at from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000001'))));
select pg_temp.check_it((select remaining=93 from public.inventory_receipts where product_id=:'feed_a'),'Correction restores 3kg');
-- An old daily Store record adopts its FIFO allocation when another feed is added.
select public.save_inventory_feed_record('a1300000-0000-0000-0000-000000000001',current_date-1,null,array[2,3,0,0]::numeric[],5,'08:00','',:'feed_a');
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object('id','a1600000-0000-0000-0000-000000000006','date',current_date-1,'name','Feed A','session',3,'quantity',1,'inventory_product_id',:'feed_a')));
select pg_temp.check_it((select remaining=87 from public.inventory_receipts where product_id=:'feed_a'),'Legacy allocations adopted without second deduction');
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','a1700000-0000-0000-0000-000000000001','date',current_date-10,'name','Bio','quantity',2,'inventory_product_id',:'bio'),
 jsonb_build_object('id','a1700000-0000-0000-0000-000000000002','date',current_date-4,'name','Outside mineral','quantity',5)));
select pg_temp.check_it((select count(*)=2 and min(treatment_date)=current_date-10 from public.pond_application_entries where pond_id='a1300000-0000-0000-0000-000000000001'),'Individual backdated treatments');
reset role;
select pg_temp.check_it((select unit='' and product_type is null and amount is null and quantity=5 from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000002'),'Outside treatment has no invented unit or price');
set local role authenticated;
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object('id','a1700000-0000-0000-0000-000000000001','date',current_date-9,'name','Bio','quantity',3,'inventory_product_id',:'bio','expected_revision',(select updated_at from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000001'))));
select pg_temp.check_it((select remaining=7 from public.inventory_receipts where product_id=:'bio'),'Treatment correction deducts only increase');
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object('id','a1700000-0000-0000-0000-000000000001','date',current_date-9,'name','Outside bio','quantity',3,'expected_revision',(select updated_at from public.pond_application_entries where id='a1700000-0000-0000-0000-000000000001'))));
select pg_temp.check_it((select remaining=10 from public.inventory_receipts where product_id=:'bio'),'Switch to outside restores Store');
do $$ begin
 begin
  perform public.save_inventory_feed_record('a1300000-0000-0000-0000-000000000001',current_date-1,null,array[2,3,1,0]::numeric[],6,'08:00','',(select id from public.inventory_products where farm_id='a1200000-0000-0000-0000-000000000001' and brand='Avanti'));
  raise exception 'FAILED: Legacy client changed a grouped ledger';
 exception when sqlstate '22023' then null;end;
 begin
  perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
   jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Unsaved outside','session',6,'quantity',1),
   jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Oversell','session',7,'quantity',999,'inventory_product_id',(select id from public.inventory_products where farm_id='a1200000-0000-0000-0000-000000000001' and brand='Avanti'))));
  raise exception 'FAILED: Oversell allowed';
 exception when sqlstate '22023' then null;end;
 perform pg_temp.check_it(not exists(select 1 from public.pond_feed_entries where pond_id='a1300000-0000-0000-0000-000000000001' and feed_date=current_date and session_number=6),'Whole batch rolls back');
 begin
  perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Feed as treatment','quantity',1,'inventory_product_id',(select id from public.inventory_products where farm_id='a1200000-0000-0000-0000-000000000001' and category='Feed' limit 1))));
  raise exception 'FAILED: Feed treatment accepted';
 exception when sqlstate '22023' then null;end;
 begin
  perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Overwrite existing','session',1,'quantity',1)));
  raise exception 'FAILED: Existing session overwritten';
 exception when sqlstate '40001' then null;end;
 begin
  perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object('id','a1700000-0000-0000-0000-000000000002','date',current_date-4,'name','Stale edit','quantity',6,'expected_revision','2000-01-01T00:00:00Z')));
  raise exception 'FAILED: Stale correction accepted';
 exception when sqlstate '40001' then null;end;
end $$;
-- Outside-Store products come from the admin catalog without a stock deduction.
reset role;
insert into public.feed_products(id,brand,product_name,stage,species_scope,active) values
 ('a1800000-0000-0000-0000-000000000001','Catalog A','Grower','GROWER','VANNAMEI',true),
 ('a1800000-0000-0000-0000-000000000002','Catalog B','Finisher','FINISHER','VANNAMEI',true),
 ('a1800000-0000-0000-0000-000000000003','Retired catalog','Old feed','GROWER','VANNAMEI',false),
 ('a1800000-0000-0000-0000-000000000004','Other species','Tiger feed','GROWER','TIGER',true);
set local role authenticated;
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1900000-0000-0000-0000-000000000001','date',current_date,'name','Catalog A Grower','session',8,'quantity',3,'feed_product_id','a1800000-0000-0000-0000-000000000001')));
select pg_temp.check_it((select feed_product_id='a1800000-0000-0000-0000-000000000001' and inventory_product_id is null from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000001'),'Outside feed retains the selected admin product');
select pg_temp.check_it((select remaining=87 from public.inventory_receipts where product_id=:'feed_a'),'Outside catalog feed does not deduct Store');
reset role;
select pg_temp.check_it((select unit_price_snapshot is null and cost_snapshot is null from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000001'),'Catalog selection does not invent an outside cost');
set local role authenticated;
-- A correction can select a different admin product and release the old Store use.
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1600000-0000-0000-0000-000000000002','date',current_date,'name','Catalog B Finisher','session',2,'quantity',12,'feed_product_id','a1800000-0000-0000-0000-000000000002','expected_revision',(select updated_at from public.pond_feed_entries where id='a1600000-0000-0000-0000-000000000002'))));
select pg_temp.check_it((select remaining=95 from public.inventory_receipts where product_id=:'feed_b'),'Selecting outside catalog restores the replaced Store quantity');
do $$ declare bad uuid; begin
 foreach bad in array array['a1800000-0000-0000-0000-000000000003'::uuid,'a1800000-0000-0000-0000-000000000004'::uuid,'a1800000-0000-0000-0000-000000000099'::uuid] loop
  begin
   perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Unavailable product','session',9,'quantity',1,'feed_product_id',bad)));
   raise exception 'FAILED: Unavailable outside product accepted';
  exception when sqlstate '22023' then null; end;
 end loop;
end $$;
-- Manual names remain inactive and can be reused by another local feeding.
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1900000-0000-0000-0000-000000000002','date',current_date,'name','My remembered local feed','session',9,'quantity',2)));
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1900000-0000-0000-0000-000000000003','date',current_date,'name','My remembered local feed','session',10,'quantity',4,'feed_product_id',(select feed_product_id from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000002'))));
select pg_temp.check_it((select count(*)=2 and count(distinct feed_product_id)=1 from public.pond_feed_entries where id in ('a1900000-0000-0000-0000-000000000002','a1900000-0000-0000-0000-000000000003')),'Remembered manual product works on another feeding');
select pg_temp.check_it((select not active and stage='FARMER_MANUAL_NAME' from public.feed_products where id=(select feed_product_id from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000002')),'Manual addition is not published to the active catalog');
-- Deactivated historical products remain correctable without changing identity.
reset role;
update public.feed_products set active=false where id='a1800000-0000-0000-0000-000000000001';
set local role authenticated;
select public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','a1900000-0000-0000-0000-000000000001','date',current_date,'name','Catalog A Grower','session',8,'quantity',5,'feed_product_id','a1800000-0000-0000-0000-000000000001','expected_revision',(select updated_at from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000001'))));
select pg_temp.check_it((select quantity_kg=5 and feed_product_id='a1800000-0000-0000-0000-000000000001' from public.pond_feed_entries where id='a1900000-0000-0000-0000-000000000001'),'Inactive historical catalog quantity stays editable');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin
 perform public.save_pond_record_entries('a1300000-0000-0000-0000-000000000001',true,'[]'::jsonb);
 raise exception 'FAILED: Other owner wrote records';exception when insufficient_privilege then null;end;end $$;
rollback;
