\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean, label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ea000000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Feed owner"}'),
 ('ea000000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('eb000000-0000-0000-0000-000000000001','Manual feed farm','ea000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ea000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ec000000-0000-0000-0000-000000000001', 'farm_id','eb000000-0000-0000-0000-000000000001',
 'name','Manual feed pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('ec000000-0000-0000-0000-000000000001','ed000000-0000-0000-0000-000000000001',12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Test','VANNAMEI');
select public.add_inventory_purchase('ee000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,4,'bags',25,'bags',1000) stock \gset
set local role authenticated;
select public.save_inventory_feed_record('ec000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0]::numeric[],25,'08:00','',:'stock');
reset role;
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Stock deducted before manual switch');
set local role authenticated;
select public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Local brand',2,50,array[0,0,0,0]::numeric[],25,'08:00','Local feed') manual \gset
reset role;
select pg_temp.assert_true((select sum(remaining)=100 from public.inventory_receipts),'Manual switch returns prior inventory usage');
select pg_temp.assert_true((select count(*)=1 and sum(cost_snapshot)=1250 and bool_and(inventory_product_id is null) from public.pond_feed_entries),'Manual feed has its own exact recorded cost');
select pg_temp.assert_true((select stage='FARMER_MANUAL' and not active from public.feed_products where id=:'manual'),'Manual feed excluded from active admin catalog');
set local role authenticated;
select public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Local brand',2,50,array[0,0,0,0]::numeric[],25,'08:00','Retry');
reset role;
select pg_temp.assert_true((select count(*)=1 and sum(quantity_kg)=25 from public.pond_feed_entries),'Manual save retry does not duplicate quantities');
set local role authenticated;
select public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date-1,'Local brand',2,80,array[0,0,0,0]::numeric[],10,'08:00','Different price');
reset role;
select pg_temp.assert_true((select cost_snapshot=1250 from public.pond_feed_entries where feed_date=current_date),'Another activity price leaves prior cost unchanged');
select pg_temp.assert_true((select feed_cost=2050 from public.get_pond_cycle_financials('ec000000-0000-0000-0000-000000000001')),'Manual costs included in the culture');
select pg_temp.assert_true((public.get_inventory_pond_usage('eb000000-0000-0000-0000-000000000001')->0->>'total_cost')::numeric=2050,'Pond usage includes manual feed costs');
set local role authenticated;
select public.save_inventory_feed_record('ec000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0]::numeric[],25,'08:00','Stock again',:'stock');
reset role;
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Switching manual feed back to stock deducts once');
do $$ begin
  begin
    perform public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Invalid brand',2,-1,array[0,0,0,0]::numeric[],25,'08:00','');
    raise exception 'FAILED: Negative price accepted';
  exception when raise_exception then if sqlerrm like 'FAILED:%' then raise; end if; end;
end $$;
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Invalid manual input cannot return stock');
select pg_temp.assert_true(not exists(select 1 from public.feed_products where brand='Invalid brand'),'Invalid input creates no product');
select set_config('request.jwt.claim.sub','ea000000-0000-0000-0000-000000000002',true);
do $$ begin
  begin
    perform public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Unauthorized brand',2,50,array[0,0,0,0]::numeric[],25,'08:00','');
    raise exception 'FAILED: Other owner saved feed';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.assert_true(not exists(select 1 from public.feed_products where brand='Unauthorized brand'),'Authorization checked before catalog writes');
rollback;
