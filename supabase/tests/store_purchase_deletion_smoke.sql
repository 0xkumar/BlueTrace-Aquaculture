\set ON_ERROR_STOP on
begin;
create function pg_temp.check_delete(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('d1e10000-0000-0000-0000-000000000001','+919700009601','{"full_name":"Delete owner"}'),
 ('d1e10000-0000-0000-0000-000000000002','+919700009602','{"full_name":"Delete manager","user_type":"MANAGER"}'),
 ('d1e10000-0000-0000-0000-000000000003','+919700009603','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('d1e20000-0000-0000-0000-000000000001','Deletion Store','d1e10000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('d1e20000-0000-0000-0000-000000000002','Foreign Store','d1e10000-0000-0000-0000-000000000003','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('d1e20000-0000-0000-0000-000000000001','d1e10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','d1e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','d1e30000-0000-0000-0000-000000000001',
 'farm_id','d1e20000-0000-0000-0000-000000000001','name','Edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('d1e30000-0000-0000-0000-000000000001','d1e40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Edit hatchery','VANNAMEI',0);

-- Ordinary receipts: remove one unused purchase, preserve other receipts and snapshots.
do $$ declare product uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); request uuid:=gen_random_uuid(); begin
 product:=public.add_store_purchase(a,'d1e20000-0000-0000-0000-000000000001','Probiotics','Avanthi Bact',null,null,10,'kg',0.5,'packets',1000,null,current_date);
 perform public.add_store_purchase(b,'d1e20000-0000-0000-0000-000000000001','Probiotics','Avanthi Bact',null,null,10,'kg',0.5,'packets',2000,null,current_date);
 perform pg_temp.check_delete((select (x->>'can_delete')::boolean from jsonb_array_elements(public.get_store_edit_history('d1e20000-0000-0000-0000-000000000001')) x where x->>'id'=a::text),'Unused purchase has a delete action');
 perform public.delete_store_purchase(request,'d1e20000-0000-0000-0000-000000000001',a,'purchase',0);
 perform public.delete_store_purchase(request,'d1e20000-0000-0000-0000-000000000001',a,'purchase',0);
 perform pg_temp.check_delete(not exists(select 1 from public.inventory_receipts where id=a),'Deleted receipt is absent');
 perform pg_temp.check_delete((select quantity=10 and remaining=10 and total_cost=2000 and previous_quantity=0 and quantity_after=10 from public.inventory_receipts where id=b),'Later purchase and stock snapshots remain accurate');
 perform pg_temp.check_delete(not exists(select 1 from jsonb_array_elements(public.get_store_stock_history('d1e20000-0000-0000-0000-000000000001')) x where x->>'id'=a::text),'Deleted receipt is absent from Purchase History');
 begin perform public.add_store_purchase(a,'d1e20000-0000-0000-0000-000000000001','Probiotics','Avanthi Bact',null,null,10,'kg',0.5,'packets',1000,null,current_date);
  raise exception 'FAILED: creation retry resurrected a deleted purchase'; exception when sqlstate '22023' then null; end;
 begin perform public.delete_store_purchase(request,'d1e20000-0000-0000-0000-000000000001',b,'purchase',0);
  raise exception 'FAILED: deletion request reused'; exception when sqlstate '22023' then null; end;
end $$;

-- Each receipt is protected individually, even when the product has other unused lots.
select public.add_inventory_purchase('d1e50000-0000-0000-0000-000000000001','d1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,10,'kg',25,'bags',1000) product \gset
select public.add_inventory_purchase('d1e50000-0000-0000-0000-000000000002','d1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,10,'kg',25,'bags',1000);
select public.save_inventory_feed_record('d1e30000-0000-0000-0000-000000000001',current_date-1,null,
 array[0,0,0,0]::numeric[],1,'08:00','',:'product');
do $$ begin
 perform pg_temp.check_delete((select not (x->>'can_delete')::boolean from jsonb_array_elements(public.get_store_edit_history('d1e20000-0000-0000-0000-000000000001')) x where x->>'id'='d1e50000-0000-0000-0000-000000000001'),'A 10 kg receipt used for 1 kg has no Delete Purchase action');
 perform pg_temp.check_delete((select (x->>'can_delete')::boolean from jsonb_array_elements(public.get_store_edit_history('d1e20000-0000-0000-0000-000000000001')) x where x->>'id'='d1e50000-0000-0000-0000-000000000002'),'Another unused receipt remains deletable');
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001','d1e50000-0000-0000-0000-000000000001','purchase',0);
  raise exception 'FAILED: partly consumed receipt deleted'; exception when sqlstate '22023' then null; end;
 perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001','d1e50000-0000-0000-0000-000000000002','purchase',0);
end $$;
reset role;
select public.resize_inventory_usage((select id from public.inventory_usage where product_id=:'product'),0);
set local role authenticated;
do $$ begin
 perform pg_temp.check_delete((select remaining=quantity and ever_used from public.inventory_receipts where id='d1e50000-0000-0000-0000-000000000001'),'Returning stock retains the use marker');
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001','d1e50000-0000-0000-0000-000000000001','purchase',0);
  raise exception 'FAILED: previously used purchase became deletable'; exception when sqlstate '22023' then null; end;
end $$;

-- Revisions, farm isolation and manager ownership.
do $$ declare item uuid; receipt uuid:=gen_random_uuid(); begin
 item:=public.add_store_purchase(receipt,'d1e20000-0000-0000-0000-000000000001','Minerals','CAS mineral',null,null,10,'kg',1,'bags',500,null,current_date);
 perform public.edit_inventory_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',receipt,11,'kg',null,current_date,0);
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',receipt,'purchase',0);
  raise exception 'FAILED: stale deletion accepted'; exception when serialization_failure then null; end;
 perform set_config('request.jwt.claim.sub','d1e10000-0000-0000-0000-000000000002',true);
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',receipt,'purchase',1);
  raise exception 'FAILED: manager deleted another actor purchase'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','d1e10000-0000-0000-0000-000000000003',true);
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',receipt,'purchase',1);
  raise exception 'FAILED: foreign farm deletion accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','d1e10000-0000-0000-0000-000000000002',true);
 receipt:=gen_random_uuid();
 perform public.add_store_purchase(receipt,'d1e20000-0000-0000-0000-000000000001','Minerals','Own mineral',null,null,10,'kg',1,'bags',500,null,current_date);
 perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',receipt,'purchase',0);
 perform set_config('request.jwt.claim.sub','d1e10000-0000-0000-0000-000000000001',true);
end $$;

-- Unused PL invoices can be deleted without repricing existing stocking costs.
do $$ declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); request uuid:=gen_random_uuid(); before_value jsonb; begin
 perform public.save_store_pl_record(a,'d1e20000-0000-0000-0000-000000000001',current_date,false,1000,100,0.3,300,50);
 perform public.delete_store_purchase(request,'d1e20000-0000-0000-0000-000000000001',a,'pl_purchase',0);
 perform public.delete_store_purchase(request,'d1e20000-0000-0000-0000-000000000001',a,'pl_purchase',0);
 perform pg_temp.check_delete((public.get_store_pl_balance('d1e20000-0000-0000-0000-000000000001')->>'total_pl')::bigint=0,'PL quantities are removed');
 begin perform public.save_store_pl_record(a,'d1e20000-0000-0000-0000-000000000001',current_date,false,1000,100,0.3,300,50);
  raise exception 'FAILED: PL creation retry resurrected deleted purchase'; exception when sqlstate '22023' then null; end;
 a:=gen_random_uuid();
 perform public.save_store_pl_record(a,'d1e20000-0000-0000-0000-000000000001',current_date,false,1000,100,0.3,300,50);
 perform public.remove_store_pl_record(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',current_date,110,0.3,33);
 before_value:=public.get_store_pl_balance('d1e20000-0000-0000-0000-000000000001');
 perform public.save_store_pl_record(b,'d1e20000-0000-0000-0000-000000000001',current_date,false,500,0,0.4,200,0);
 begin perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',a,'pl_purchase',0);
  raise exception 'FAILED: used PL purchase deleted'; exception when sqlstate '22023' then null; end;
 perform public.delete_store_purchase(gen_random_uuid(),'d1e20000-0000-0000-0000-000000000001',b,'pl_purchase',0);
 perform pg_temp.check_delete(public.get_store_pl_balance('d1e20000-0000-0000-0000-000000000001')=before_value,'Deleting a later unused PL invoice preserves stocking and value');
end $$;
reset role;
select pg_temp.check_delete((select count(*)>=5 from public.store_purchase_deletions),'Deletion audit rows retained privately');
select pg_temp.check_delete(not has_table_privilege('authenticated','public.store_purchase_deletions','SELECT'),'Private deletion audit is not exposed');
select pg_temp.check_delete(not has_table_privilege('authenticated','public.inventory_receipts','DELETE'),'Clients cannot bypass deletion RPC');
select pg_temp.check_delete(not has_function_privilege('anon','public.delete_store_purchase(uuid,uuid,uuid,text,bigint)','EXECUTE'),'Anonymous deletion blocked');
rollback;
