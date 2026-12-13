\set ON_ERROR_STOP on
begin;
create function pg_temp.value_check(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('cc100000-0000-0000-0000-000000000001','+919700000901','{"full_name":"Value owner"}'),
 ('cc100000-0000-0000-0000-000000000002','+919700000902','{"full_name":"Value manager","user_type":"MANAGER"}'),
 ('cc100000-0000-0000-0000-000000000003','+919700000903','{"full_name":"Value worker"}'),
 ('cc100000-0000-0000-0000-000000000004','+919700000904','{"full_name":"Value outsider"}');
insert into public.farms(id,name,owner_user_id) values
 ('cc200000-0000-0000-0000-000000000001','Value farm','cc100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('cc200000-0000-0000-0000-000000000001','cc100000-0000-0000-0000-000000000002','MANAGER','WRITE'),
 ('cc200000-0000-0000-0000-000000000001','cc100000-0000-0000-0000-000000000003','WORKER','WRITE');
insert into public.inventory_products(id,farm_id,category,name,unit) values
 ('cc400000-0000-0000-0000-000000000001','cc200000-0000-0000-0000-000000000001','Other','No purchases yet','kg');

select pg_temp.value_check(not has_function_privilege('anon',
 'public.get_inventory_stock(uuid)','EXECUTE'),'Anonymous stock RPC access denied');
select set_config('request.jwt.claim.sub','cc100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','cc300000-0000-0000-0000-000000000001','farm_id','cc200000-0000-0000-0000-000000000001',
 'name','Value pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('cc300000-0000-0000-0000-000000000001',
 'cc300000-0000-0000-0000-000000000002',10000,current_date-5,date_trunc('month',current_date)::date,1,'Test','VANNAMEI',0);
select public.add_inventory_purchase('cc500000-0000-0000-0000-000000000001',
 'cc200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,2,'bags',25,'bags',1000) product \gset
select public.add_inventory_purchase('cc500000-0000-0000-0000-000000000002',
 'cc200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,2,'bags',25,'bags',2000);
select public.add_inventory_purchase('cc500000-0000-0000-0000-000000000003',
 'cc200000-0000-0000-0000-000000000001','Chemicals','Free sample',null,null,3,'kg',null,null,0) free_product \gset
select public.add_inventory_purchase('cc500000-0000-0000-0000-000000000004',
 'cc200000-0000-0000-0000-000000000001','Chemicals','Fractional price',null,null,3,'kg',null,null,1) fractional_product \gset

select pg_temp.value_check((select (r->>'remaining_value')::numeric=6000
 and (r->>'remaining')::numeric=100 and (r->>'purchased_total')::numeric=100
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Owner stock includes the full value of all purchased lots');
select public.remove_inventory_stock('cc600000-0000-0000-0000-000000000001',
 'cc200000-0000-0000-0000-000000000001',:'product',60,'kg');
select pg_temp.value_check((select (r->>'remaining_value')::numeric=3200
 and (r->>'remaining')::numeric=40 and (r->>'purchased_total')::numeric=100
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'FIFO depletion values remaining newer stock at its own purchase rate');
select public.save_pond_record_entries('cc300000-0000-0000-0000-000000000001',true,
 jsonb_build_array(jsonb_build_object('id','cc700000-0000-0000-0000-000000000001','date',current_date,
 'name','Avanti Feed 2','session',1,'quantity',10,'inventory_product_id',:'product')));
select pg_temp.value_check((select (r->>'remaining_value')::numeric=2400
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Pond feeding consumes the original FIFO receipt value');
select public.save_pond_record_entries('cc300000-0000-0000-0000-000000000001',true,
 jsonb_build_array(jsonb_build_object('id','cc700000-0000-0000-0000-000000000001','date',current_date,
 'name','Avanti Feed 2','session',1,'quantity',5,'inventory_product_id',:'product','expected_revision',
 (select updated_at from public.pond_feed_entries where id='cc700000-0000-0000-0000-000000000001'))));
select pg_temp.value_check((select (r->>'remaining_value')::numeric=2800
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Correcting pond usage restores value at the same receipt rate');
select public.delete_pond_record_entry('cc300000-0000-0000-0000-000000000001',true,
 'cc700000-0000-0000-0000-000000000001',
 (select updated_at from public.pond_feed_entries where id='cc700000-0000-0000-0000-000000000001'));
select pg_temp.value_check((select (r->>'remaining_value')::numeric=3200
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Deleting pond usage restores the full remaining receipt value');
select pg_temp.value_check((select (r->>'remaining_value')::numeric=0
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'free_product'),'A known free sample remains zero rather than unpriced');
select pg_temp.value_check((select (r->>'remaining_value')::numeric=0
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'='cc400000-0000-0000-0000-000000000001'),'An owner sees zero for a product with no receipt balances');

select public.remove_inventory_stock('cc600000-0000-0000-0000-000000000002',
 'cc200000-0000-0000-0000-000000000001',:'fractional_product',2,'kg');
select pg_temp.value_check((select abs((r->>'remaining_value')::numeric-1::numeric/3)<0.0000000001
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'fractional_product'),'Valuation keeps fractional precision until display');

select public.remove_inventory_stock('cc600000-0000-0000-0000-000000000003',
 'cc200000-0000-0000-0000-000000000001',:'product',40,'kg');
select public.set_inventory_product_archived('cc200000-0000-0000-0000-000000000001',:'product',true);
select pg_temp.value_check((select (r->>'remaining_value')::numeric=0 and r->>'archived_at' is not null
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Archived product retains its ID and zero balance valuation');
select public.add_inventory_purchase('cc500000-0000-0000-0000-000000000005',
 'cc200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,1,'bags',25,'bags',3000);
select pg_temp.value_check((select (r->>'remaining_value')::numeric=3000 and r->>'archived_at' is null
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'product'),'Restock reuses and restores the product with its new purchase value');

select set_config('request.jwt.claim.sub','cc100000-0000-0000-0000-000000000002',true);
select pg_temp.value_check((select bool_and(r ? 'remaining_value' and r->'remaining_value'='null'::jsonb)
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r),
 'Write managers receive stock quantities without supplier values');
select set_config('request.jwt.claim.sub','cc100000-0000-0000-0000-000000000003',true);
select pg_temp.value_check((select bool_and(r ? 'remaining_value' and r->'remaining_value'='null'::jsonb)
 from jsonb_array_elements(public.get_inventory_stock('cc200000-0000-0000-0000-000000000001')) r),
 'Workers receive stock quantities without supplier values');
select set_config('request.jwt.claim.sub','cc100000-0000-0000-0000-000000000004',true);
do $$ begin
  begin
    perform public.get_inventory_stock('cc200000-0000-0000-0000-000000000001');
    raise exception 'FAILED: Foreign farm stock leaked';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
