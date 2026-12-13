\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','b8100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.add_inventory_purchase('b8500000-0000-0000-0000-000000000003','b8200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,40,'bags',25,'bags',1750);
commit;
