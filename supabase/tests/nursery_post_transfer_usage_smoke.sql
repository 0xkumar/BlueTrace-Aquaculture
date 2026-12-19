\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_reprice_nursery(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a2e10000-0000-0000-0000-000000000001','+919700007681','{"full_name":"Reprice nursery owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a2e20000-0000-0000-0000-000000000001','Reprice nursery farm','a2e10000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','a2e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','a2e30000-0000-0000-0000-000000000001','farm_id','a2e20000-0000-0000-0000-000000000001',
 'name','Reprice nursery A','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record('a2e40000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 current_date,false,500000,0,0.002,1000,0);
select public.start_pond_cycle('a2e30000-0000-0000-0000-000000000001','a2e50000-0000-0000-0000-000000000001',
 500000,current_date-25,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0,true);
reset role;
update public.pond_crop_cycles set previous_feed_through=stocking_date where id='a2e50000-0000-0000-0000-000000000001';
set local role authenticated;
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000002','a2e20000-0000-0000-0000-000000000001',
 'Probiotics','Reprice Bio',null,null,30,'kg',1,'packets',500) bio_item \gset
-- These lots existed before the historical nursery activity below.
reset role;
update public.inventory_receipts set record_date=current_date-25
 where product_id in (:'feed_item'::uuid,:'bio_item'::uuid);
set local role authenticated;
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000001','date',current_date-3,'session',1,
 'name','Avanthi Feed 2','quantity',50,'inventory_product_id',:'feed_item')));
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000002','date',current_date-3,
 'name','Reprice Bio','quantity',1,'inventory_product_id',:'bio_item')));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('a2e30000-0000-0000-0000-000000000001',current_date-25,'Transportation',200,auth.uid()),
 ('a2e30000-0000-0000-0000-000000000001',current_date-3,'Electricity',40,auth.uid());
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000001',
 'a2e30000-0000-0000-0000-000000000001',null,jsonb_build_object(
 'name','Reprice nursery B','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.01,16],[81.011,16],[81.011,16.001],[81.01,16]]]}'::jsonb
 ),100000,current_date-2) destination_b \gset

reset role;
create function pg_temp.save_usage(p_pond uuid,p_feed boolean,p_product uuid,p_day date,p_qty numeric,p_id uuid default gen_random_uuid())
returns uuid language plpgsql as $$
declare revision timestamptz;
begin
 if p_feed then select updated_at into revision from public.pond_feed_entries where id=p_id;
 else select updated_at into revision from public.pond_application_entries where id=p_id; end if;
 perform public.save_pond_record_entries(p_pond,p_feed,jsonb_build_array(jsonb_build_object(
  'id',p_id,'date',p_day,'session',1,'name','Store product','quantity',p_qty,
  'inventory_product_id',p_product,'expected_revision',revision)));
 return p_id;
end $$;
create function pg_temp.expect_usage_protected(p_pond uuid,p_feed boolean,p_product uuid,p_day date,p_id uuid default gen_random_uuid())
returns void language plpgsql as $$
declare blocked boolean:=false;
begin
 begin perform pg_temp.save_usage(p_pond,p_feed,p_product,p_day,2,p_id);
 exception when sqlstate '22023' then
  if position('protected' in sqlerrm)=0 then raise; end if;
  blocked:=true;
 end;
 if not blocked then raise exception 'FAILED: protected historical activity was accepted'; end if;
end $$;
set local role authenticated;

-- Receiving a transfer does not freeze the destination's own records, including
-- its first day. Source activity AFTER its transfer day remains editable too.
select pg_temp.save_usage(:'destination_b',true,:'feed_item',current_date-2,3) b_feed \gset
select pg_temp.save_usage(:'destination_b',false,:'bio_item',current_date-2,1) b_app \gset
select pg_temp.save_usage('a2e30000-0000-0000-0000-000000000001',true,:'feed_item',current_date-1,4) a_feed \gset
select pg_temp.save_usage('a2e30000-0000-0000-0000-000000000001',false,:'bio_item',current_date-1,1) a_app \gset
select pg_temp.save_usage(:'destination_b',true,:'feed_item',current_date-2,4,:'b_feed');
select pg_temp.save_usage(:'destination_b',false,:'bio_item',current_date-2,2,:'b_app');
select pg_temp.save_usage('a2e30000-0000-0000-0000-000000000001',true,:'feed_item',current_date-1,5,:'a_feed');
select pg_temp.save_usage('a2e30000-0000-0000-0000-000000000001',false,:'bio_item',current_date-1,2,:'a_app');
-- Both edits and new backdated activity in the source transfer window fail.
select pg_temp.expect_usage_protected('a2e30000-0000-0000-0000-000000000001',true,:'feed_item',current_date-3,'a2e70000-0000-0000-0000-000000000001');
select pg_temp.expect_usage_protected('a2e30000-0000-0000-0000-000000000001',false,:'bio_item',current_date-3,'a2e70000-0000-0000-0000-000000000002');
select pg_temp.expect_usage_protected('a2e30000-0000-0000-0000-000000000001',true,:'feed_item',current_date-2);
select pg_temp.expect_usage_protected('a2e30000-0000-0000-0000-000000000001',false,:'bio_item',current_date-2);
-- A permitted treatment cannot be moved into the protected date window.
select pg_temp.expect_usage_protected('a2e30000-0000-0000-0000-000000000001',false,:'bio_item',current_date-2,:'a_app');
-- Incoming-only destinations become protected for their own history once they
-- send an outgoing transfer. New ongoing usage still works in B and C.
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000002',:'destination_b',null,jsonb_build_object(
 'name','Reprice nursery C','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb
 ),50000,current_date-1) destination_c \gset
select pg_temp.expect_usage_protected(:'destination_b',true,:'feed_item',current_date-2,:'b_feed');
select pg_temp.expect_usage_protected(:'destination_b',false,:'bio_item',current_date-2,:'b_app');
select pg_temp.save_usage(:'destination_b',true,:'feed_item',current_date,6) b_new_feed \gset
select pg_temp.save_usage(:'destination_b',false,:'bio_item',current_date,1) b_new_app \gset
select pg_temp.save_usage(:'destination_c',true,:'feed_item',current_date,2) c_feed \gset
select pg_temp.save_usage(:'destination_c',false,:'bio_item',current_date,1) c_app \gset
-- Permitted deletion restores stock and can be retried safely.
select public.delete_pond_record_entry(:'destination_b',true,:'b_new_feed',
 (select updated_at from public.pond_feed_entries where id=:'b_new_feed'));
select public.delete_pond_record_entry(:'destination_b',false,:'b_new_app',
 (select updated_at from public.pond_application_entries where id=:'b_new_app'));
reset role;
select pg_temp.check_reprice_nursery((select quantity_kg=50 from public.pond_feed_entries where id='a2e70000-0000-0000-0000-000000000001'),'Original source feed stays unchanged');
select pg_temp.check_reprice_nursery((select inherited_feed_kg=10 from public.pond_nursery_transfers where id='a2e80000-0000-0000-0000-000000000001'),'Original transfer kilograms stay unchanged');
select pg_temp.check_reprice_nursery(public.store_cycle_is_protected('a2e50000-0000-0000-0000-000000000001'),'Purchase cycle protection is preserved');
select pg_temp.check_reprice_nursery(public.store_activity_is_protected('a2e50000-0000-0000-0000-000000000001',null),'Unknown activity dates cannot bypass protection');
select pg_temp.check_reprice_nursery((select bool_and(r.quantity=r.remaining+coalesce(a.used,0)) from public.inventory_receipts r left join
 (select receipt_id,sum(quantity) used from public.inventory_allocations group by receipt_id) a on a.receipt_id=r.id),'Inventory balances agree with allocations');
-- Closing a previously writable crop protects its later usage too.
update public.pond_crop_cycles set closed_at=now() where pond_id=:'destination_c';
select pg_temp.check_reprice_nursery(public.store_activity_is_protected((select id from public.pond_crop_cycles where pond_id=:'destination_c'),current_date),'Closed destination activity is protected');
create function pg_temp.expect_closed_record(p_id uuid) returns void language plpgsql as $$
declare blocked boolean:=false;
begin
 begin update public.pond_application_entries set quantity=quantity+1 where id=p_id;
 exception when sqlstate '22023' then
  if position('protected' in sqlerrm)=0 and position('previous pond cycle' in sqlerrm)=0 then raise; end if;
  blocked:=true;
 end;
 if not blocked then raise exception 'FAILED: closed record changed'; end if;
end $$;
select pg_temp.expect_closed_record(:'c_app');
rollback;
