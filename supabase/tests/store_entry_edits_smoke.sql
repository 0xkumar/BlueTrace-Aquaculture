\set ON_ERROR_STOP on
begin;
create function pg_temp.check_store_edit(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1e10000-0000-0000-0000-000000000001','+919700008001','{"full_name":"Edit owner"}'),
 ('a1e10000-0000-0000-0000-000000000002','+919700008002','{"full_name":"Edit manager","user_type":"MANAGER"}'),
 ('a1e10000-0000-0000-0000-000000000003','+919700008003','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a1e20000-0000-0000-0000-000000000001','Editable Store','a1e10000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('a1e20000-0000-0000-0000-000000000002','Foreign Store','a1e10000-0000-0000-0000-000000000003','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('a1e20000-0000-0000-0000-000000000001','a1e10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','a1e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1e30000-0000-0000-0000-000000000001',
 'farm_id','a1e20000-0000-0000-0000-000000000001','name','Edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('a1e30000-0000-0000-0000-000000000001','a1e40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Edit hatchery','VANNAMEI',0);
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',1000) product \gset
select public.save_inventory_feed_record('a1e30000-0000-0000-0000-000000000001',current_date-20,null,
 array[0,0,0,0]::numeric[],30,'08:00','',:'product');
-- The farmer's exact example: 50 kg purchased, 30 kg used, 20 kg is invalid.
do $$ begin
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000001',20,'kg',null,current_date,0);
 raise exception 'FAILED: 20 kg accepted after using 30'; exception when sqlstate '22023' then null; end;
end $$;
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000001',30,'kg',null,current_date,0);
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000001',30,'kg',null,current_date,0);
select pg_temp.check_store_edit((select quantity=30 and remaining=0 and total_cost=1200 and revision=1
 from public.inventory_receipts where id='a1e50000-0000-0000-0000-000000000001'),'Exact consumption boundary succeeds once');
select pg_temp.check_store_edit((select cost=1200 from public.inventory_usage where product_id=:'product'),
 'Saved pond cost is unchanged');
do $$ begin
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000001',40,'kg',null,current_date,0);
 raise exception 'FAILED: stale update accepted'; exception when serialization_failure then null; end;
 begin perform public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000001',40,'kg',null,current_date,0);
 raise exception 'FAILED: changed retry accepted'; exception when sqlstate '22023' then null; end;
end $$;
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000002','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000001',4,'bags',4000,current_date-1,1);
select pg_temp.check_store_edit((select quantity=100 and remaining=70 and revision=2
 from public.inventory_receipts where id='a1e50000-0000-0000-0000-000000000001'),'Increasing package quantity adds only the difference');
select pg_temp.check_store_edit((select (r->>'purchase_quantity')::numeric=4 and r->>'purchase_unit'='bags'
 and (r->>'quantity_after')::numeric=100 from jsonb_array_elements(public.get_store_stock_history('a1e20000-0000-0000-0000-000000000001')) r
 where r->>'id'='a1e50000-0000-0000-0000-000000000001'),'Stock change returns corrected entered units and after value');
-- Exact original creation retry must not undo or reject a correction.
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',1000);
select public.remove_inventory_stock_dated('a1e70000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 :'product',20,'kg',current_date-1);
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000002','a1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',2000);
select public.edit_inventory_removal('a1e60000-0000-0000-0000-000000000003','a1e20000-0000-0000-0000-000000000001',
 'a1e70000-0000-0000-0000-000000000001',10,'kg',current_date,0);
select pg_temp.check_store_edit((select (r->>'previous_quantity')::numeric=60 and (r->>'quantity_after')::numeric=110
 from jsonb_array_elements(public.get_store_stock_history('a1e20000-0000-0000-0000-000000000001')) r
 where r->>'id'='a1e50000-0000-0000-0000-000000000002'),'Removal reduction corrects later Stock change snapshots');
select public.edit_inventory_removal('a1e60000-0000-0000-0000-000000000004','a1e20000-0000-0000-0000-000000000001',
 'a1e70000-0000-0000-0000-000000000001',70,'kg',current_date,1);
select pg_temp.check_store_edit((select cost=2800 and quantity=70 from public.inventory_removals
 where id='a1e70000-0000-0000-0000-000000000001'),'Removal increase retains original FIFO lot price');
select public.edit_inventory_removal('a1e60000-0000-0000-0000-000000000005','a1e20000-0000-0000-0000-000000000001',
 'a1e70000-0000-0000-0000-000000000001',15,'kg',current_date,2);
select pg_temp.check_store_edit((select cost=600 from public.inventory_removals
 where id='a1e70000-0000-0000-0000-000000000001'),'Reduction restores newer allocations before older allocations');
do $$ begin
 begin perform public.edit_inventory_removal(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e70000-0000-0000-0000-000000000001',999,'kg',current_date,3);
 raise exception 'FAILED: oversell accepted'; exception when sqlstate '22023' then null; end;
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000002',1,'L',null,current_date,0);
 raise exception 'FAILED: wrong unit accepted'; exception when sqlstate '22023' then null; end;
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000002',1.0001,'kg',null,current_date,0);
 raise exception 'FAILED: excess quantity precision accepted'; exception when sqlstate '22023' then null; end;
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000002',1,'kg',null,current_date+1,0);
 raise exception 'FAILED: future date accepted'; exception when sqlstate '22023' then null; end;
end $$;
-- Managers can correct their own additions without reading or setting prices.
select set_config('request.jwt.claim.sub','a1e10000-0000-0000-0000-000000000002',true);
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000003','a1e20000-0000-0000-0000-000000000001',
 'Other','Manager sample',null,null,3,'units',null,null,1);
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000006','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000003',6,'units',null,current_date,0);
select pg_temp.check_store_edit((select bool_and(r->>'total_cost' is null and r->>'each_price' is null)
 from jsonb_array_elements(public.get_store_edit_history('a1e20000-0000-0000-0000-000000000001')) r),'Manager edit history conceals all supplier prices');
do $$ begin
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000003',6,'units',2,current_date,1);
 raise exception 'FAILED: manager price write accepted'; exception when insufficient_privilege then null; end;
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e50000-0000-0000-0000-000000000001',6,'kg',null,current_date,2);
 raise exception 'FAILED: manager edited owner purchase'; exception when insufficient_privilege then null; end;
 begin perform public.edit_inventory_removal(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e70000-0000-0000-0000-000000000001',6,'kg',current_date,3);
 raise exception 'FAILED: manager edited removal'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','a1e10000-0000-0000-0000-000000000001',true);
-- An unused receipt can change price. Fractional paise stay stable once used.
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000007','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000003',3,'units',1,current_date,1);
select public.remove_inventory_stock('a1e70000-0000-0000-0000-000000000002','a1e20000-0000-0000-0000-000000000001',
 (select id from public.inventory_products where name='Manager sample'),1,'units');
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000008','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000003',4,'units',null,current_date,2);
select public.remove_inventory_stock('a1e70000-0000-0000-0000-000000000003','a1e20000-0000-0000-0000-000000000001',
 (select id from public.inventory_products where name='Manager sample'),1,'units');
select pg_temp.check_store_edit((select max(unit_cost)=min(unit_cost) from public.inventory_removal_allocations
 where receipt_id='a1e50000-0000-0000-0000-000000000003'),'Quantity edit preserves fractional-paise allocated rate');
select pg_temp.check_store_edit((select (h->>'unit_cost')::numeric=0.333333333333
 from jsonb_array_elements(public.get_store_edit_history('a1e20000-0000-0000-0000-000000000001')) h
 where h->>'id'='a1e50000-0000-0000-0000-000000000003'),'Owner sees the actual preserved rate for the next edit');
-- Lots sharing one visible item can have different package sizes. A correction
-- must also change later snapshots of the other package variant.
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000004','a1e20000-0000-0000-0000-000000000001',
 'Probiotics','Variant sample',null,null,2,'packets',1,'packets',200);
select public.add_inventory_purchase('a1e50000-0000-0000-0000-000000000005','a1e20000-0000-0000-0000-000000000001',
 'Probiotics','Variant sample',null,null,2,'packets',0.5,'packets',100);
select public.edit_inventory_purchase('a1e60000-0000-0000-0000-000000000012','a1e20000-0000-0000-0000-000000000001',
 'a1e50000-0000-0000-0000-000000000004',4,'packets',null,current_date,0);
select pg_temp.check_store_edit((select (h->>'previous_quantity')::numeric=4 and (h->>'quantity_after')::numeric=5
 from jsonb_array_elements(public.get_store_stock_history('a1e20000-0000-0000-0000-000000000001')) h
 where h->>'id'='a1e50000-0000-0000-0000-000000000005'),'Later Stock change updates across package variants');
select pg_temp.check_store_edit((select sum((h->>'total')::numeric)=5
 from jsonb_array_elements(public.get_inventory_stock('a1e20000-0000-0000-0000-000000000001')) h
 where h->>'name'='Variant sample'),'Restock baseline follows corrected package variants');
-- PL addition and manual removal edits retain independent purchased/bonus stock.
select public.save_store_pl_record('a1e80000-0000-0000-0000-000000000001','a1e20000-0000-0000-0000-000000000001',
 current_date,false,200,50,0.35,70,25);
select public.remove_store_pl_record('a1e80000-0000-0000-0000-000000000002','a1e20000-0000-0000-0000-000000000001',
 current_date,100,0.8,80);
do $$ begin
 begin perform public.edit_store_pl_record(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e80000-0000-0000-0000-000000000001',current_date,70,10,null,null,null,0);
 raise exception 'FAILED: consumed PL purchase reduced below used'; exception when sqlstate '22023' then null; end;
end $$;
select public.edit_store_pl_record('a1e60000-0000-0000-0000-000000000009','a1e20000-0000-0000-0000-000000000001',
 'a1e80000-0000-0000-0000-000000000001',current_date,160,40,null,null,null,0);
select pg_temp.check_store_edit((public.get_store_pl_balance('a1e20000-0000-0000-0000-000000000001')->>'total_pl')::numeric=100,
 'PL reduction preserves already consumed amount and remaining balance');
select public.edit_store_pl_record('a1e60000-0000-0000-0000-000000000010','a1e20000-0000-0000-0000-000000000001',
 'a1e80000-0000-0000-0000-000000000002',current_date,40,10,null,null,null,0);
select public.edit_store_pl_record('a1e60000-0000-0000-0000-000000000010','a1e20000-0000-0000-0000-000000000001',
 'a1e80000-0000-0000-0000-000000000002',current_date,40,10,null,null,null,0);
select pg_temp.check_store_edit((public.get_store_pl_balance('a1e20000-0000-0000-0000-000000000001')->>'total_pl')::numeric=150,
 'PL removal reduction restores stock exactly once');
select public.edit_store_pl_record('a1e60000-0000-0000-0000-000000000011','a1e20000-0000-0000-0000-000000000001',
 'a1e80000-0000-0000-0000-000000000002',current_date,80,20,null,null,null,1);
select pg_temp.check_store_edit((public.get_store_pl_balance('a1e20000-0000-0000-0000-000000000001')->>'total_pl')::numeric=100,
 'PL removal increase uses only remaining stock');
-- Pond stocking debits are editable only through cycle correction, never as a
-- manual Store removal, because they also carry immutable crop costs.
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1e30000-0000-0000-0000-000000000002',
 'farm_id','a1e20000-0000-0000-0000-000000000001','name','Store PL edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.start_pond_cycle('a1e30000-0000-0000-0000-000000000002','a1e40000-0000-0000-0000-000000000002',
 50,current_date,date_trunc('month',current_date)::date,2,'Edit PL hatchery','VANNAMEI',null,true);
select pg_temp.check_store_edit((select (h->>'crop_linked')::boolean and not (h->>'can_edit')::boolean
 from jsonb_array_elements(public.get_store_edit_history('a1e20000-0000-0000-0000-000000000001')) h
 where h->>'id'='a1e40000-0000-0000-0000-000000000002'),'Pond allocation is marked as cycle linked and uneditable');
do $$ begin
 begin perform public.edit_store_pl_record(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000001',
  'a1e40000-0000-0000-0000-000000000002',current_date,20,5,null,null,null,0);
 raise exception 'FAILED: pond-linked PL removal edited'; exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_store_edit(jsonb_array_length(public.get_store_edit_history('a1e20000-0000-0000-0000-000000000001',0,1))=1,
 'Combined edit history paginates');
select set_config('request.jwt.claim.sub','a1e10000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_store_edit_history('a1e20000-0000-0000-0000-000000000001');
 raise exception 'FAILED: foreign farm edit history leaked'; exception when insufficient_privilege then null; end;
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000002',
  'a1e50000-0000-0000-0000-000000000001',30,'kg',null,current_date,2);
 raise exception 'FAILED: foreign receipt edited through owned farm'; exception when sqlstate '22023' then null; end;
 begin perform public.edit_store_pl_record(gen_random_uuid(),'a1e20000-0000-0000-0000-000000000002',
  'a1e80000-0000-0000-0000-000000000001',current_date,200,50,null,null,null,1);
 raise exception 'FAILED: foreign PL entry edited through owned farm'; exception when sqlstate '22023' then null; end;
 begin delete from public.store_entry_edit_requests;
 raise exception 'FAILED: client deleted private correction audit'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_store_edit((select bool_and(r.quantity=r.remaining+
 coalesce((select sum(a.quantity) from public.inventory_allocations a where a.receipt_id=r.id),0)+
 coalesce((select sum(a.quantity) from public.inventory_removal_allocations a where a.receipt_id=r.id),0))
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 where p.farm_id='a1e20000-0000-0000-0000-000000000001'),'Every edited receipt balances allocations plus remaining stock');
rollback;
