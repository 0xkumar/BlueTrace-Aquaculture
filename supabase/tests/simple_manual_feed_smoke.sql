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

-- The app's operational read must work under actual farmer column grants.
set local role authenticated;
select e.session_number,e.session_label,e.feed_product_id,e.inventory_product_id,
       e.quantity_kg,e.created_at,f.brand,f.product_name,f.stage
  from public.pond_feed_entries e join public.feed_products f on f.id=e.feed_product_id
  where e.pond_id='ec000000-0000-0000-0000-000000000001';
select pg_temp.assert_true(not has_column_privilege('public.pond_feed_entries','unit_price_snapshot','SELECT'), 'Feed price snapshots remain private');
do $$ begin
  begin
    perform unit_price_snapshot from public.pond_feed_entries;
    raise exception 'FAILED: Operational read disclosed prices';
  exception when insufficient_privilege then null; end;
end $$;
select public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Local shrimp feed',array[0,0,0,0]::numeric[],25,'08:00','Name only') manual \gset
reset role;
select pg_temp.assert_true((select sum(remaining)=100 from public.inventory_receipts),'Named manual feed restores prior stock');
select pg_temp.assert_true((select count(*)=1 and sum(quantity_kg)=25 and bool_and(unit_price_snapshot is null and cost_snapshot is null and inventory_product_id is null) from public.pond_feed_entries),'Named feed records quantity without invented cost');
select pg_temp.assert_true((select brand='' and product_name='Local shrimp feed' and stage='FARMER_MANUAL_NAME' and not active from public.feed_products where id=:'manual'),'Full manual name is kept outside admin catalog');
set local role authenticated;
select public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Local shrimp feed',array[0,0,0,0]::numeric[],25,'08:00','Retry');
select public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Local shrimp feed',array[0,0,0,0]::numeric[],35,'08:00','Correction');
reset role;
select pg_temp.assert_true((select count(*)=1 and sum(quantity_kg)=35 from public.pond_feed_entries),'Repeated saves and corrections do not duplicate feed');
select pg_temp.assert_true((public.get_inventory_crop_usage('ed000000-0000-0000-0000-000000000001')->0->'cost')='null'::jsonb,'Usage marks unnamed price as unpriced');
set local role authenticated;
select public.save_manual_feed_record('ec000000-0000-0000-0000-000000000001',current_date-1,'Local brand',2,50,array[0,0,0,0]::numeric[],25,'08:00','Legacy priced manual');
select public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date-1,'Local brand Feed 2',array[0,0,0,0]::numeric[],30,'08:00','Simple correction');
select public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date-2,'Local brand Feed 2',array[0,0,0,0]::numeric[],20,'08:00','New date');
reset role;
select pg_temp.assert_true((select cost_snapshot=1500 and unit_price_snapshot=50 from public.pond_feed_entries where feed_date=current_date-1),'Simplifying old manual entry preserves its recorded price');
select pg_temp.assert_true((select cost_snapshot is null and unit_price_snapshot is null from public.pond_feed_entries where feed_date=current_date-2),'A different activity does not borrow another date price');
select pg_temp.assert_true((select feed_cost=1500 from public.get_pond_cycle_financials('ec000000-0000-0000-0000-000000000001')),'Known costs remain in financial reports');
set local role authenticated;
select public.save_inventory_feed_record('ec000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0]::numeric[],25,'08:00','Stock again',:'stock');
reset role;
do $$ begin
  begin
    perform public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date,' ',array[0,0,0,0]::numeric[],25,'08:00','');
    raise exception 'FAILED: Empty name accepted';
  exception when raise_exception then if sqlerrm like 'FAILED:%' then raise; end if; end;
end $$;
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Invalid manual entry does not restore inventory');
select set_config('request.jwt.claim.sub','ea000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
  begin
    perform public.save_named_feed_record('ec000000-0000-0000-0000-000000000001',current_date,'Unauthorized feed',array[0,0,0,0]::numeric[],25,'08:00','');
    raise exception 'FAILED: Other owner saved named feed';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.assert_true(not exists(select 1 from public.feed_products where product_name='Unauthorized feed'),'Authorization is checked before creating manual product');
rollback;
