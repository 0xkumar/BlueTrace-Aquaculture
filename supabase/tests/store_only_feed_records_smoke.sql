\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.reject_feed(entries jsonb,label text) returns void language plpgsql as $$
begin
  begin
    perform public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,entries);
    raise exception 'FAILED: %',label;
  exception when sqlstate '22023' then null; end;
end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f1a10000-0000-0000-0000-000000000001','+919700009501','{"full_name":"Store feed owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('f1a20000-0000-0000-0000-000000000001','Store feed farm','f1a10000-0000-0000-0000-000000000001'),
 ('f1a20000-0000-0000-0000-000000000002','Other store farm','f1a10000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','f1a10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','f1a30000-0000-0000-0000-000000000001',
 'farm_id','f1a20000-0000-0000-0000-000000000001','name','Store feed pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('f1a30000-0000-0000-0000-000000000001','f1a40000-0000-0000-0000-000000000001',
 10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI',0);
select public.add_inventory_purchase('f1a50000-0000-0000-0000-000000000001','f1a20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,2,'bags',25,'bags',1000) feed \gset
select public.add_inventory_purchase('f1a50000-0000-0000-0000-000000000002','f1a20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,2,'bags',25,'bags',2000);
select public.add_inventory_purchase('f1a50000-0000-0000-0000-000000000003','f1a20000-0000-0000-0000-000000000002',
 'Feed','CP','CP',3,1,'bags',25,'bags',1000) other_feed \gset
select public.add_inventory_purchase('f1a50000-0000-0000-0000-000000000004','f1a20000-0000-0000-0000-000000000001',
 'Other','Pond care',null,null,10,'kg',null,null,100) care \gset
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Manual outside','session',1,'quantity',1)),'Manual feed must require Store');
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Outside catalog','session',1,'quantity',1,'feed_product_id',
 (select feed_product_id from public.inventory_products where id=:'feed'))),'Catalog identity alone must require Store');
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Other farm feed','session',1,'quantity',1,'inventory_product_id',:'other_feed')),'Other farm Store feed rejected');
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Pond care','session',1,'quantity',1,'inventory_product_id',:'care')),'Non-feed Store product rejected');
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',15,'inventory_product_id',:'feed'),
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000002','date',current_date,'name','Feed','session',2,'quantity',10,'inventory_product_id',:'feed')));
-- Lost-response retry remains safe without a revision or a second deduction.
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',15,'inventory_product_id',:'feed')));
select pg_temp.check_it((select sum(remaining)=75 from public.inventory_receipts where product_id=:'feed'),'Store feed deducts once');
select pg_temp.reject_feed(jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Feed','session',3,'quantity',40,'inventory_product_id',:'feed'),
 jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Feed','session',4,'quantity',36,'inventory_product_id',:'feed')),'Combined feedings cannot exceed remaining Store');
select pg_temp.check_it((select count(*)=2 from public.pond_feed_entries where pond_id='f1a30000-0000-0000-0000-000000000001'),'Oversell rolls back every entry');
select pg_temp.check_it((select sum(remaining)=75 from public.inventory_receipts where product_id=:'feed'),'Oversell leaves every lot unchanged');
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000003','date',current_date,'name','Feed','session',3,'quantity',75,'inventory_product_id',:'feed')));
-- Correcting two feeds can reuse their existing allocations with zero free stock.
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',10,'inventory_product_id',:'feed',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000001')),
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000002','date',current_date,'name','Feed','session',2,'quantity',15,'inventory_product_id',:'feed',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000002'))));
select pg_temp.check_it((select sum(remaining)=0 from public.inventory_receipts where product_id=:'feed'),'Correction uses only existing allocated quantity');
do $$ begin
  begin
    perform public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
      jsonb_build_object('id','f1a60000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',9,
      'inventory_product_id',(select id from public.inventory_products where farm_id='f1a20000-0000-0000-0000-000000000001' and category='Feed'),
      'expected_revision','2000-01-01T00:00:00Z')));
    raise exception 'FAILED: Stale revision changed a feeding';
  exception when sqlstate '40001' then null; end;
end $$;
reset role;
select pg_temp.check_it((select sum(cost_snapshot)=6000 from public.pond_feed_entries where pond_id='f1a30000-0000-0000-0000-000000000001'),'FIFO receipt costs remain exact');
-- Simulate an existing outside record; historical reads remain supported.
-- Only this privileged fixture disables the new-write guard while restoring
-- historical data. Authenticated callers cannot alter table triggers.
alter table public.pond_feed_entries disable trigger require_store_feed_product;
select set_config('aqualedger.inline_record_write','yes',true);
insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by)
 select 'f1a60000-0000-0000-0000-000000000009','f1a30000-0000-0000-0000-000000000001',current_date,9,
 feed_product_id,2,null,null,'f1a10000-0000-0000-0000-000000000001' from public.inventory_products where id=:'feed';
select set_config('aqualedger.inline_record_write','',true);
alter table public.pond_feed_entries enable trigger require_store_feed_product;
set local role authenticated;
select pg_temp.check_it((select quantity_kg=2 and inventory_product_id is null from public.pond_feed_entries
 where id='f1a60000-0000-0000-0000-000000000009'),'Historical outside feed remains readable');
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id','f1a60000-0000-0000-0000-000000000009',
 'date',current_date,'name','Historical outside','session',9,'quantity',3,
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000009'))),'Historical corrections require Store');
select pg_temp.reject_feed(jsonb_build_array(jsonb_build_object('id','f1a60000-0000-0000-0000-000000000009',
 'date',current_date,'name','Feed','session',9,'quantity',2,'inventory_product_id',:'feed',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000009'))),'Converting historical feed requires available Store');
-- The return and conversion happen together and preserve FIFO quantities.
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',8,'inventory_product_id',:'feed',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000001')),
 jsonb_build_object('id','f1a60000-0000-0000-0000-000000000009','date',current_date,'name','Feed','session',9,'quantity',2,'inventory_product_id',:'feed',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000009'))));
select pg_temp.check_it((select inventory_product_id=:'feed' from public.pond_feed_entries where id='f1a60000-0000-0000-0000-000000000009'),'Historical record can select Store for correction');
-- Outside treatments retain their separate behavior.
select public.save_pond_record_entries('f1a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f1a70000-0000-0000-0000-000000000001','date',current_date,'name','Outside treatment','quantity',2)));
reset role;
select pg_temp.check_it((select inventory_product_id is null and unit='' and amount is null from public.pond_application_entries
 where id='f1a70000-0000-0000-0000-000000000001'),'Outside treatments are unchanged');
-- A valid catalog price ensures each legacy catalog route reaches the new
-- Store guard rather than failing because this fixture lacks a price.
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin)
 select feed_product_id,40,now()-interval '60 days','f1a10000-0000-0000-0000-000000000001'
 from public.inventory_products where id=:'feed';
set local role authenticated;
-- All older outside-feed endpoints must fail on a clean day before a grouped
-- ledger exists. Their legacy multi-product-day checks cannot hide a bypass.
do $$
declare product uuid; attempts text[]; call text;
begin
  select feed_product_id into product from public.inventory_products
    where farm_id='f1a20000-0000-0000-0000-000000000001' and category='Feed';
  attempts:=array[
    format('select public.record_feed(%L::uuid,current_date-1,1,%L::uuid,1,null,gen_random_uuid())',
      'f1a30000-0000-0000-0000-000000000001',product),
    format('select public.record_daily_feed(%L::uuid,current_date-1,%L::uuid,array[1,0,0,0]::numeric[],1)',
      'f1a30000-0000-0000-0000-000000000001',product),
    format('select public.save_daily_feed_record(%L::uuid,current_date-1,%L::uuid,array[1,0,0,0]::numeric[],1,%L::time,false,%L)',
      'f1a30000-0000-0000-0000-000000000001',product,'08:00',''),
    format('select public.save_named_feed_record(%L::uuid,current_date-1,%L,array[1,0,0,0]::numeric[],1,%L::time,%L)',
      'f1a30000-0000-0000-0000-000000000001','Outside name','08:00',''),
    format('select public.save_manual_feed_record(%L::uuid,current_date-1,%L,2,40,array[1,0,0,0]::numeric[],1,%L::time,%L)',
      'f1a30000-0000-0000-0000-000000000001','Outside brand','08:00',''),
    format('select public.save_inventory_feed_record(%L::uuid,current_date-1,%L::uuid,array[1,0,0,0]::numeric[],1,%L::time,%L,null)',
      'f1a30000-0000-0000-0000-000000000001',product,'08:00','')
  ];
  foreach call in array attempts loop
    begin
      execute call;
      raise exception 'FAILED: Legacy outside-feed route succeeded: %',call;
    exception when sqlstate '22023' then
      if sqlerrm not like 'Feed must use a product from this farm Store.%' then
        raise exception 'FAILED: Legacy route failed before Store guard: %; %',call,sqlerrm;
      end if;
    end;
  end loop;
end $$;
select pg_temp.check_it(not exists(select 1 from public.pond_feed_entries
 where pond_id='f1a30000-0000-0000-0000-000000000001' and feed_date=current_date-1),'Legacy outside writers leave no feed');
-- Store daily editors still allocate stock, and still reject insufficient stock.
select public.add_inventory_purchase('f1a50000-0000-0000-0000-000000000005','f1a20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,1,'bags',25,'bags',1000);
select public.save_inventory_feed_record('f1a30000-0000-0000-0000-000000000001',current_date-1,null,
 array[1,0,0,0]::numeric[],1,'08:00','',:'feed');
select pg_temp.check_it((select sum(remaining)=24 from public.inventory_receipts where product_id=:'feed'),'Legacy Store editor remains available');
do $$ begin
  begin
    perform public.save_inventory_feed_record('f1a30000-0000-0000-0000-000000000001',current_date-1,null,
      array[26,0,0,0]::numeric[],26,'08:00','',
      (select id from public.inventory_products where farm_id='f1a20000-0000-0000-0000-000000000001' and category='Feed'));
    raise exception 'FAILED: Legacy Store editor oversold stock';
  exception when sqlstate '22023' then
    if sqlerrm not like 'Not enough stock.%' then raise; end if;
  end;
end $$;
rollback;
