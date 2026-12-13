\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('c8100000-0000-0000-0000-000000000001','+919700000281','{"full_name":"Purchase owner"}'),
('c8100000-0000-0000-0000-000000000002','+919700000282','{"full_name":"Purchase manager","user_type":"MANAGER"}'),
('c8100000-0000-0000-0000-000000000003','+919700000283','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
('c8200000-0000-0000-0000-000000000001','Purchase farm','c8100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
('c8200000-0000-0000-0000-000000000001','c8100000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','c8100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.add_inventory_purchase('c8500000-0000-0000-0000-000000000001','c8200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,20,'bags',25,'bags',1500);
select public.add_inventory_purchase('c8500000-0000-0000-0000-000000000002','c8200000-0000-0000-0000-000000000001','Minerals','Mineral mix',null,null,50,'kg',1,'packets',5000);
select public.add_inventory_purchase('c8500000-0000-0000-0000-000000000003','c8200000-0000-0000-0000-000000000001','Probiotics','Free sample',null,null,10,'kg',1,'packets',0);
reset role;
update public.inventory_receipts set record_date='2026-10-25',received_at='2026-10-28T08:00:00Z'
where id='c8500000-0000-0000-0000-000000000001';
update public.inventory_receipts set record_date=null,received_at='2026-10-28T23:30:00Z'
where id='c8500000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.assert_true((select (r->>'total_cost')::numeric=30000 and (r->>'quantity')::numeric=500
 and r->>'purchase_date'='2026-10-25' from jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r
 where r->>'id'='c8500000-0000-0000-0000-000000000001'),'Owner sees original price, kilograms and chosen purchase date');
select pg_temp.assert_true((select r->>'purchase_date'='2026-10-29' and (r->>'total_cost')::numeric=5000
 from jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r
 where r->>'id'='c8500000-0000-0000-0000-000000000002'),'Legacy receipt uses farm-local date across midnight');
select pg_temp.assert_true((select (r->>'total_cost')::numeric=0
 from jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r
 where r->>'id'='c8500000-0000-0000-0000-000000000003'),'Zero purchase prices remain zero');
select pg_temp.assert_true((select (r->>'purchase_quantity')::numeric=20 and r->>'purchase_unit'='bags'
 from jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r
 where r->>'id'='c8500000-0000-0000-0000-000000000001'),'History returns entered bags rather than converting them to kilograms');
select pg_temp.assert_true((select (r->>'purchase_quantity')::numeric=50 and r->>'purchase_unit'='kg'
 from jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r
 where r->>'id'='c8500000-0000-0000-0000-000000000002'),'History preserves kilograms even for a packaged product');
select pg_temp.assert_true(jsonb_array_length(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001',1,1))=1,'History remains paginated');
select set_config('request.jwt.claim.sub','c8100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_true((select bool_and(not (r ? 'total_cost')) from
 jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r),'Quantity-only member cannot read receipt prices');
select pg_temp.assert_true((select bool_and(not (r ? 'request_payload')) from
 jsonb_array_elements(public.get_store_stock_history('c8200000-0000-0000-0000-000000000001')) r),'Full request payload stays private');
select set_config('request.jwt.claim.sub','c8100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_store_stock_history('c8200000-0000-0000-0000-000000000001');
 raise exception 'FAILED: Foreign farm history leaked'; exception when insufficient_privilege then null; end;
end $$;
rollback;
