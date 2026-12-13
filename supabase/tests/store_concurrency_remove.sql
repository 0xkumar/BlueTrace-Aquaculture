\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000099',false);
set role authenticated;
select public.remove_inventory_stock('d6000000-0000-0000-0000-000000000099','d2000000-0000-0000-0000-000000000099',(select id from public.inventory_products where farm_id='d2000000-0000-0000-0000-000000000099'),50,'kg');
