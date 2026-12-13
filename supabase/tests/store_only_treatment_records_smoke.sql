\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.reject_treatment(entries jsonb,label text) returns void language plpgsql as $$
begin
  begin
    perform public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,entries);
    raise exception 'FAILED: %',label;
  exception when sqlstate '22023' then null; end;
end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f2a10000-0000-0000-0000-000000000001','+919700009502','{"full_name":"Store treatment owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('f2a20000-0000-0000-0000-000000000001','Store treatment farm','f2a10000-0000-0000-0000-000000000001'),
 ('f2a20000-0000-0000-0000-000000000002','Other treatment farm','f2a10000-0000-0000-0000-000000000001');
insert into public.application_catalog_items(id,scope,name,normalized_name,default_unit)
 values('f2a80000-0000-0000-0000-000000000001','PLATFORM','Legacy treatment','legacy treatment smoke','kg');
select set_config('request.jwt.claim.sub','f2a10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','f2a30000-0000-0000-0000-000000000001',
 'farm_id','f2a20000-0000-0000-0000-000000000001','name','Store treatment pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('f2a30000-0000-0000-0000-000000000001','f2a40000-0000-0000-0000-000000000001',
 10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI',0);
select public.add_inventory_purchase('f2a50000-0000-0000-0000-000000000001','f2a20000-0000-0000-0000-000000000001',
 'Probiotics','Pond care',null,null,10,'kg',1,'packets',100) care \gset
select public.add_inventory_purchase('f2a50000-0000-0000-0000-000000000002','f2a20000-0000-0000-0000-000000000001',
 'Probiotics','Pond care',null,null,10,'kg',1,'packets',200);
select public.add_inventory_purchase('f2a50000-0000-0000-0000-000000000003','f2a20000-0000-0000-0000-000000000002',
 'Chemicals','Other farm care',null,null,10,'L',null,null,100) other_care \gset
select public.add_inventory_purchase('f2a50000-0000-0000-0000-000000000004','f2a20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,1,'bags',25,'bags',1000) feed \gset
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Outside treatment','quantity',1)),'Treatment requires Store');
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Wrong farm','quantity',1,'inventory_product_id',:'other_care')),'Treatment rejects other farm');
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Feed','quantity',1,'inventory_product_id',:'feed')),'Treatment rejects Feed category');
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000001','date',current_date,'name','Care','quantity',6,'inventory_product_id',:'care'),
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000002','date',current_date,'name','Care','quantity',4,'inventory_product_id',:'care')));
-- Stable IDs preserve retry behavior without a revision or a second deduction.
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000001','date',current_date,'name','Care','quantity',6,'inventory_product_id',:'care')));
select pg_temp.check_it((select sum(remaining)=10 from public.inventory_receipts where product_id=:'care'),'Treatment deducts once');
select pg_temp.reject_treatment(jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Care','quantity',6,'inventory_product_id',:'care'),
 jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Care','quantity',5,'inventory_product_id',:'care')),'Combined treatments cannot oversell');
select pg_temp.check_it((select count(*)=2 from public.pond_application_entries where pond_id='f2a30000-0000-0000-0000-000000000001'),'Failed treatment batch rolls back every record');
select pg_temp.check_it((select sum(remaining)=10 from public.inventory_receipts where product_id=:'care'),'Failed batch leaves receipt lots unchanged');
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000003','date',current_date,'name','Care','quantity',10,'inventory_product_id',:'care')));
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,
 'name','Care','quantity',1,'inventory_product_id',:'care')),'Zero free stock rejects a new treatment');
-- Reductions are returned first so corrections can share their own allocations.
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000001','date',current_date,'name','Care','quantity',5,'inventory_product_id',:'care',
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000001')),
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000002','date',current_date,'name','Care','quantity',5,'inventory_product_id',:'care',
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000002'))));
select pg_temp.check_it((select sum(remaining)=0 from public.inventory_receipts where product_id=:'care'),'Correction reuses existing allocations');
do $$ begin
  begin
    perform public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
     jsonb_build_object('id','f2a60000-0000-0000-0000-000000000001','date',current_date,'name','Care','quantity',4,
     'inventory_product_id',(select id from public.inventory_products where farm_id='f2a20000-0000-0000-0000-000000000001' and category='Probiotics'),
     'expected_revision','2000-01-01T00:00:00Z')));
    raise exception 'FAILED: Stale treatment revision succeeded';
  exception when sqlstate '40001' then null; end;
end $$;
reset role;
select pg_temp.check_it((select sum(amount)=300 from public.pond_application_entries where pond_id='f2a30000-0000-0000-0000-000000000001'),'Treatment FIFO receipt costs remain exact');
-- Restore historical rows as a privileged fixture, never through the app.
alter table public.pond_application_entries disable trigger require_store_treatment_product;
insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,entered_by)
 values('f2a60000-0000-0000-0000-000000000009','f2a30000-0000-0000-0000-000000000001',now(),current_date,'Historic outside',2,'',null,'f2a10000-0000-0000-0000-000000000001'),
 ('f2a60000-0000-0000-0000-00000000000a','f2a30000-0000-0000-0000-000000000001',now(),current_date,'Historic delete',2,'',null,'f2a10000-0000-0000-0000-000000000001');
alter table public.pond_application_entries enable trigger require_store_treatment_product;
set local role authenticated;
select pg_temp.check_it((select quantity=2 and inventory_product_id is null from public.pond_application_entries
 where id='f2a60000-0000-0000-0000-000000000009'),'Historical outside treatment remains readable');
update public.pond_application_entries set amount=50 where id='f2a60000-0000-0000-0000-000000000009';
do $$ begin
  begin
    update public.pond_application_entries set quantity=3
      where id='f2a60000-0000-0000-0000-000000000009';
    raise exception 'FAILED: Direct historical outside edit bypassed Store';
  exception when sqlstate '22023' then
    if sqlerrm not like 'Treatment must use a product from this farm Store.%' then raise; end if;
  end;
end $$;
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id','f2a60000-0000-0000-0000-000000000009',
 'date',current_date,'name','Historic outside','quantity',3,
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000009'))),'Historical corrections require Store');
select public.delete_pond_record_entry('f2a30000-0000-0000-0000-000000000001',false,'f2a60000-0000-0000-0000-00000000000a',
 (select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-00000000000a'));
select pg_temp.reject_treatment(jsonb_build_array(jsonb_build_object('id','f2a60000-0000-0000-0000-000000000009',
 'date',current_date,'name','Care','quantity',2,'inventory_product_id',:'care',
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000009'))),'Historical conversion also requires available stock');
-- An existing reduction supplies a historical conversion within one batch.
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000001','date',current_date,'name','Care','quantity',3,'inventory_product_id',:'care',
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000001')),
 jsonb_build_object('id','f2a60000-0000-0000-0000-000000000009','date',current_date,'name','Care','quantity',2,'inventory_product_id',:'care',
 'expected_revision',(select updated_at from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000009'))));
select pg_temp.check_it((select inventory_product_id=:'care' from public.pond_application_entries where id='f2a60000-0000-0000-0000-000000000009'),'Historical record can select Store');
-- Legacy APK direct/manual and catalog inserts reach the central Store guard.
do $$ declare catalog uuid; begin
  foreach catalog in array array[null::uuid,'f2a80000-0000-0000-0000-000000000001'::uuid] loop
    begin
      insert into public.pond_application_entries(pond_id,application_date,treatment_date,catalog_item_id,display_name_snapshot,quantity,unit,amount,entered_by)
       values('f2a30000-0000-0000-0000-000000000001',now(),current_date,catalog,'Legacy outside',1,'',null,auth.uid());
      raise exception 'FAILED: Legacy outside treatment insert succeeded';
    exception when sqlstate '22023' then
      if sqlerrm not like 'Treatment must use a product from this farm Store.%' then raise; end if;
    end;
  end loop;
end $$;
select public.add_inventory_purchase('f2a50000-0000-0000-0000-000000000005','f2a20000-0000-0000-0000-000000000001',
 'Probiotics','Pond care',null,null,3,'kg',1,'packets',60);
select public.save_inventory_treatment('f2a60000-0000-0000-0000-000000000004','f2a30000-0000-0000-0000-000000000001',current_date,:'care',1);
select public.save_inventory_treatment('f2a60000-0000-0000-0000-000000000004','f2a30000-0000-0000-0000-000000000001',current_date,:'care',1);
select pg_temp.check_it((select sum(remaining)=2 from public.inventory_receipts where product_id=:'care'),'Legacy Store treatment remains available and retry safe');
do $$ begin
  begin
    perform public.save_inventory_treatment(gen_random_uuid(),'f2a30000-0000-0000-0000-000000000001',current_date,
      (select id from public.inventory_products where farm_id='f2a20000-0000-0000-0000-000000000001' and category='Probiotics'),3);
    raise exception 'FAILED: Legacy Store treatment oversold stock';
  exception when sqlstate '22023' then
    if sqlerrm not like 'Not enough stock.%' then raise; end if;
  end;
end $$;
-- The combined batch RPC still preserves Store-only Feed enforcement.
select public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Feed','session',1,'quantity',2,'inventory_product_id',:'feed')));
do $$ begin
  begin
    perform public.save_pond_record_entries('f2a30000-0000-0000-0000-000000000001',true,jsonb_build_array(
      jsonb_build_object('id',gen_random_uuid(),'date',current_date,'name','Outside Feed','session',2,'quantity',2)));
    raise exception 'FAILED: Outside Feed succeeded after treatment upgrade';
  exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_it((select sum(remaining)=23 from public.inventory_receipts where product_id=:'feed'),'Treatment migration preserves Feed FIFO');
rollback;
