\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000099',false);
set role authenticated;
select public.save_inventory_feed_record('d3000000-0000-0000-0000-000000000099',current_date,null,array[0,0,0,0]::numeric[],50,'08:00','',(select id from public.inventory_products where farm_id='d2000000-0000-0000-0000-000000000099'));
