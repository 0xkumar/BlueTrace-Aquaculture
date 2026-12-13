\set ON_ERROR_STOP on
begin;
create function pg_temp.archive_check(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('cb100000-0000-0000-0000-000000000001','+919700000801','{"full_name":"Archive owner"}'),
 ('cb100000-0000-0000-0000-000000000002','+919700000802','{"full_name":"Archive write manager","user_type":"MANAGER"}'),
 ('cb100000-0000-0000-0000-000000000003','+919700000803','{"full_name":"Archive read manager","user_type":"MANAGER"}'),
 ('cb100000-0000-0000-0000-000000000004','+919700000804','{"full_name":"Archive worker"}'),
 ('cb100000-0000-0000-0000-000000000005','+919700000805','{"full_name":"Archive outsider"}');
insert into public.farms(id,name,owner_user_id) values
 ('cb200000-0000-0000-0000-000000000001','Archive farm','cb100000-0000-0000-0000-000000000001'),
 ('cb200000-0000-0000-0000-000000000002','Other archive farm','cb100000-0000-0000-0000-000000000005');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('cb200000-0000-0000-0000-000000000001','cb100000-0000-0000-0000-000000000002','MANAGER','WRITE'),
 ('cb200000-0000-0000-0000-000000000001','cb100000-0000-0000-0000-000000000003','MANAGER','READ'),
 ('cb200000-0000-0000-0000-000000000001','cb100000-0000-0000-0000-000000000004','WORKER','WRITE');
-- A current READ permission must override an older claimed WRITE invitation.
insert into public.farm_invitations(farm_id,mobile,role,permission_level,status,invited_by,claimed_by,claimed_at)
values('cb200000-0000-0000-0000-000000000001','+919700000803','MANAGER','WRITE','CLAIMED',
 'cb100000-0000-0000-0000-000000000001','cb100000-0000-0000-0000-000000000003',now()-interval '1 day');
insert into public.inventory_products(id,farm_id,category,name,unit) values
 ('cb400000-0000-0000-0000-000000000099','cb200000-0000-0000-0000-000000000002','Chemicals','Foreign product','L');

select pg_temp.archive_check(not has_function_privilege('anon',
 'public.set_inventory_product_archived(uuid,uuid,boolean)','EXECUTE'),'Anonymous archive RPC access denied');
select pg_temp.archive_check(not has_function_privilege('authenticated',
 'public.restore_inventory_product_with_stock()','EXECUTE'),'Internal receipt trigger is not callable');

select set_config('request.jwt.claim.sub','cb100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','cb300000-0000-0000-0000-000000000001','farm_id','cb200000-0000-0000-0000-000000000001',
 'name','Archive pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('cb300000-0000-0000-0000-000000000001',
 'cb300000-0000-0000-0000-000000000002',10000,current_date-5,date_trunc('month',current_date)::date,1,'Test','VANNAMEI',0);
select public.add_store_purchase('cb500000-0000-0000-0000-000000000001',
 'cb200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'7703',current_date) product \gset
select public.add_store_purchase('cb500000-0000-0000-0000-000000000009',
 'cb200000-0000-0000-0000-000000000001','Chemicals','Tiny remaining',null,null,.001,'kg',null,null,0,null,current_date) tiny \gset

-- Even the smallest supported nonzero stock amount cannot be archived.
do $$ declare target uuid; begin
 foreach target in array array[
   (select product_id from public.inventory_receipts where id='cb500000-0000-0000-0000-000000000001'),
   (select product_id from public.inventory_receipts where id='cb500000-0000-0000-0000-000000000009')
 ] loop
   begin
     perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',target,true);
     raise exception 'FAILED: Positive stock archived';
   exception when sqlstate '22023' then
     if sqlerrm<>'Only out-of-stock products can be archived.' then raise; end if;
   end;
 end loop;
 begin
   perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',gen_random_uuid(),false);
   raise exception 'FAILED: Missing product accepted';
 exception when sqlstate '22023' then null; end;
 begin
   perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001','cb400000-0000-0000-0000-000000000099',true);
   raise exception 'FAILED: Cross-farm product accepted';
 exception when sqlstate '22023' then null; end;
 begin
   perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',target,null);
   raise exception 'FAILED: Null state accepted';
 exception when sqlstate '22023' then null; end;
end $$;

select public.save_pond_record_entries('cb300000-0000-0000-0000-000000000001',true,
 jsonb_build_array(jsonb_build_object('id','cb600000-0000-0000-0000-000000000001','date',current_date,
 'name','CP 7703','session',1,'quantity',25,'inventory_product_id',:'product')));
select set_config('archive.test.history',public.get_store_stock_history('cb200000-0000-0000-0000-000000000001')::text,true);
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',true);
select set_config('archive.test.metadata',(select jsonb_build_array(archived_at,archived_by)::text
 from public.inventory_products where id=:'product'),true);
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',true);
select pg_temp.archive_check((select jsonb_build_array(archived_at,archived_by)::text=current_setting('archive.test.metadata')
 from public.inventory_products where id=:'product'),'Duplicate archive preserves original time and actor');
select pg_temp.archive_check(exists(select 1 from jsonb_array_elements(public.get_inventory_stock('cb200000-0000-0000-0000-000000000001')) p
 where p->>'id'=:'product' and p->>'archived_at' is not null and p->>'archived_by'='cb100000-0000-0000-0000-000000000001'
 and (p->>'remaining')::numeric=0 and (p->>'purchased_total')::numeric=25),'Stock RPC retains archived product, metadata and balances');
select pg_temp.archive_check(public.get_store_stock_history('cb200000-0000-0000-0000-000000000001')::text=current_setting('archive.test.history'),
 'Archiving preserves purchase history byte-for-byte');
select pg_temp.archive_check(exists(select 1 from jsonb_array_elements(public.get_pond_cycle_history(
 'cb300000-0000-0000-0000-000000000001','cb300000-0000-0000-0000-000000000002')->'feeds') f
 where f->>'inventory_product_id'=:'product' and (f->>'quantity_kg')::numeric=25
 and (f->>'cost_snapshot')::numeric=1000),'Saved protocol product link and cost survive archive');

-- WRITE managers can restore and archive without gaining stock removal rights.
select set_config('request.jwt.claim.sub','cb100000-0000-0000-0000-000000000002',true);
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',false);
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',false);
select pg_temp.archive_check((select archived_at is null and archived_by is null from public.inventory_products where id=:'product'),
 'Restore is idempotent and clears archive metadata');
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',true);
select pg_temp.archive_check((select archived_by=auth.uid() from public.inventory_products where id=:'product'),
 'WRITE manager archive actor captured');
select pg_temp.archive_check(public.get_store_access('cb200000-0000-0000-0000-000000000001')->>'can_remove'='false',
 'Archiving does not expand manager removal permissions');

do $$ declare actor uuid; target uuid; begin
 select id into target from public.inventory_products where category='Feed' and farm_id='cb200000-0000-0000-0000-000000000001';
 foreach actor in array array[
   'cb100000-0000-0000-0000-000000000003'::uuid,
   'cb100000-0000-0000-0000-000000000004'::uuid,
   'cb100000-0000-0000-0000-000000000005'::uuid
 ] loop
   perform set_config('request.jwt.claim.sub',actor::text,true);
   begin
     perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',target,false);
     raise exception 'FAILED: Unauthorized actor restored product';
   exception when insufficient_privilege then null; end;
   begin
     perform public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',target,true);
     raise exception 'FAILED: Unauthorized actor archived product';
   exception when insufficient_privilege then null; end;
 end loop;
end $$;
select set_config('request.jwt.claim.sub','cb100000-0000-0000-0000-000000000001',true);

-- A new purchase reuses the original identity and automatically restores it.
select public.add_store_purchase('cb500000-0000-0000-0000-000000000002',
 'cb200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'7703',current_date) repurchased \gset
select pg_temp.archive_check(:'repurchased'=:'product','Repurchase uses the archived product ID');
select pg_temp.archive_check((select archived_at is null and archived_by is null from public.inventory_products where id=:'product'),
 'Repurchase automatically restores the product');
select pg_temp.archive_check((select count(*)=2 and sum(quantity)=50 and sum(remaining)=25 from public.inventory_receipts where product_id=:'product'),
 'Repurchase preserves original receipts and exact remaining quantity');

-- Fully use the restocked product, archive it, then delete the feeding. Returning
-- FIFO quantities must also restore visibility, without requiring a purchase.
select public.save_pond_record_entries('cb300000-0000-0000-0000-000000000001',true,
 jsonb_build_array(jsonb_build_object('id','cb600000-0000-0000-0000-000000000001','date',current_date,
 'name','CP 7703','session',1,'quantity',50,'inventory_product_id',:'product',
 'expected_revision',(select updated_at from public.pond_feed_entries where id='cb600000-0000-0000-0000-000000000001'))));
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'product',true);
select public.delete_pond_record_entry('cb300000-0000-0000-0000-000000000001',true,
 'cb600000-0000-0000-0000-000000000001',(select updated_at from public.pond_feed_entries where id='cb600000-0000-0000-0000-000000000001'));
select pg_temp.archive_check((select archived_at is null and archived_by is null from public.inventory_products where id=:'product'),
 'Returning stock after record deletion automatically restores product');
select pg_temp.archive_check((select sum(quantity)=50 and sum(remaining)=50 from public.inventory_receipts where product_id=:'product'),
 'Returned FIFO stock keeps original receipts and quantity');

-- A depleted package variant can be archived independently of an in-stock one.
select public.add_store_purchase('cb500000-0000-0000-0000-000000000003',
 'cb200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',10,'bags',400,'7703',current_date) variant \gset
select public.remove_inventory_stock_dated('cb700000-0000-0000-0000-000000000001',
 'cb200000-0000-0000-0000-000000000001',:'variant',10,'kg',current_date);
select public.set_inventory_product_archived('cb200000-0000-0000-0000-000000000001',:'variant',true);
select public.add_store_purchase('cb500000-0000-0000-0000-000000000004',
 'cb200000-0000-0000-0000-000000000001','Feed','CP','CP',null,1,'bags',25,'bags',1000,'7703',current_date);
select pg_temp.archive_check((select archived_at is not null from public.inventory_products where id=:'variant'),
 'Restocking another package variant does not restore an exhausted variant');
select pg_temp.archive_check((select count(*)=2 from public.inventory_products where category='Feed' and farm_id='cb200000-0000-0000-0000-000000000001'),
 'Package variants and their IDs remain separate');
rollback;
