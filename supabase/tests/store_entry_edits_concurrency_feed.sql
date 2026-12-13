\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.save_inventory_feed_record('a1c30000-0000-0000-0000-000000000001',current_date-20,null,
 array[0,0,0,0]::numeric[],30,'08:00','',
 (select id from public.inventory_products where farm_id='a1c20000-0000-0000-0000-000000000001' and brand='CP'));
commit;
