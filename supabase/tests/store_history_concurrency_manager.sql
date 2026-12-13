\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','b8100000-0000-0000-0000-000000000002',true);
set local role authenticated;
select public.add_inventory_purchase('b8500000-0000-0000-0000-000000000002','b8200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,200,'bags',10,'bags',700);
select pg_sleep(0.25);
commit;
