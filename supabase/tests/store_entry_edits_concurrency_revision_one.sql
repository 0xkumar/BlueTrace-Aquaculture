\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.edit_inventory_purchase('a1c60000-0000-0000-0000-000000000003','a1c20000-0000-0000-0000-000000000001',
 'a1c50000-0000-0000-0000-000000000003',60,'kg',null,current_date,0);
select pg_sleep(2);
commit;
