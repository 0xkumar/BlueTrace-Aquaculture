\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.remove_inventory_stock('a1c70000-0000-0000-0000-000000000001','a1c20000-0000-0000-0000-000000000001',
 (select id from public.inventory_products where farm_id='a1c20000-0000-0000-0000-000000000001' and name='Removal race'),30,'kg');
commit;
