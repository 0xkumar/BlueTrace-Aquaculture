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
 'Probiotics','Reprice Bio',null,null,10,'kg',1,'packets',500) bio_item \gset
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
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000002',:'destination_b'::uuid,null,jsonb_build_object(
 'name','Reprice nursery C','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb
 ),50000,current_date-1) destination_c \gset

reset role;
-- Add external transactions and records that have no direct farm foreign key.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a2e10000-0000-0000-0000-000000000002','+919700007682','{"full_name":"Counterparty","user_type":"BUYER"}');
insert into public.buyer_profiles(id,user_id,company_name,mobile) values
 ('a2e90000-0000-0000-0000-000000000001','a2e10000-0000-0000-0000-000000000002','Buyer','+919700007682');
insert into public.hatchery_profiles(id,user_id,company_name,mobile) values
 ('a2e90000-0000-0000-0000-000000000002','a2e10000-0000-0000-0000-000000000002','Hatchery','+919700007682');
insert into public.seed_agreements(id,hatchery_id,farmer_user_id,species,purchase_date,purchased_seed,farm_id) values
 ('a2e90000-0000-0000-0000-000000000003','a2e90000-0000-0000-0000-000000000002','a2e10000-0000-0000-0000-000000000001','VANNAMEI',current_date,1000,'a2e20000-0000-0000-0000-000000000001');
insert into public.seed_pond_allocations(seed_agreement_id,pond_id,quantity_allocated) values
 ('a2e90000-0000-0000-0000-000000000003','a2e30000-0000-0000-0000-000000000001',1000);
-- Older agreements may predate the explicit farm column. Only exclusive links qualify.
insert into public.seed_agreements(id,hatchery_id,farmer_user_id,species,purchase_date,purchased_seed) values
 ('a2e90000-0000-0000-0000-000000000009','a2e90000-0000-0000-0000-000000000002','a2e10000-0000-0000-0000-000000000001','VANNAMEI',current_date,1000);
insert into public.seed_pond_allocations(seed_agreement_id,pond_id,quantity_allocated) values
 ('a2e90000-0000-0000-0000-000000000009','a2e30000-0000-0000-0000-000000000001',1000);
insert into public.buyer_deals(id,pond_id,farmer_user_id,buyer_id,species,payment_type) values
 ('a2e90000-0000-0000-0000-000000000004','a2e30000-0000-0000-0000-000000000001','a2e10000-0000-0000-0000-000000000001','a2e90000-0000-0000-0000-000000000001','VANNAMEI','SPOT');
insert into public.harvests(id,pond_id,deal_id,harvest_date) values
 ('a2e90000-0000-0000-0000-000000000005','a2e30000-0000-0000-0000-000000000001','a2e90000-0000-0000-0000-000000000004',current_date);
insert into public.harvest_submissions(harvest_id,party_type,party_user_id,count_value,weight_kg,price_per_kg) values
 ('a2e90000-0000-0000-0000-000000000005','FARMER','a2e10000-0000-0000-0000-000000000001',50,100,200);
insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg) values
 ('a2e90000-0000-0000-0000-000000000005',50,100,200);
insert into public.harvest_opportunities(id,pond_id,farm_name,pond_name,species,count_per_kg,estimated_biomass_kg,harvest_date,created_by) values
 ('a2e90000-0000-0000-0000-000000000006','a2e30000-0000-0000-0000-000000000001','Farm','Pond','VANNAMEI',50,100,current_date,'a2e10000-0000-0000-0000-000000000001');
insert into public.harvest_invites(id,opportunity_id,buyer_id) values
 ('a2e90000-0000-0000-0000-000000000007','a2e90000-0000-0000-0000-000000000006','a2e90000-0000-0000-0000-000000000001');
insert into public.harvest_messages(id,invite_id,sender_role,body,price_per_kg) values
 ('a2e90000-0000-0000-0000-000000000008','a2e90000-0000-0000-0000-000000000007','BUYER','Offer',200);
insert into public.harvest_awards(opportunity_id,invite_id,message_id,price_per_kg,confirmed_by) values
 ('a2e90000-0000-0000-0000-000000000006','a2e90000-0000-0000-0000-000000000007','a2e90000-0000-0000-0000-000000000008',200,'a2e10000-0000-0000-0000-000000000001');
insert into public.reviews(reviewer_user_id,subject_type,subject_id,source_transaction_type,source_transaction_id,rating) values
 ('a2e10000-0000-0000-0000-000000000001','BUYER','a2e90000-0000-0000-0000-000000000001','harvest','a2e90000-0000-0000-0000-000000000005',5);
insert into public.notifications(user_id,type,title,body,entity_id) values
 ('a2e10000-0000-0000-0000-000000000001','test','Farm notice','Old farm record','a2e90000-0000-0000-0000-000000000005');
insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json) values
 ('a2e10000-0000-0000-0000-000000000001','TEST','harvest','a2e90000-0000-0000-0000-000000000005','{"private":"old farm content"}');
-- A separate same-name farm must survive; names are not deletion boundaries.
insert into public.farms(id,name,owner_user_id) values
 ('a2e20000-0000-0000-0000-000000000002','Reprice nursery farm','a2e10000-0000-0000-0000-000000000001');
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('a2e30000-0000-0000-0000-000000000010','a2e20000-0000-0000-0000-000000000002','Untouched pond','VANNAMEI',1,'acre',5,'feet','a2e10000-0000-0000-0000-000000000001');
insert into public.pond_blocks(id,user_id,name) values
 ('a2eb0000-0000-0000-0000-000000000001','a2e10000-0000-0000-0000-000000000001','Mixed farm block');
insert into public.pond_block_members(user_id,block_id,pond_id) values
 ('a2e10000-0000-0000-0000-000000000001','a2eb0000-0000-0000-0000-000000000001','a2e30000-0000-0000-0000-000000000001'),
 ('a2e10000-0000-0000-0000-000000000001','a2eb0000-0000-0000-0000-000000000001','a2e30000-0000-0000-0000-000000000010');
-- Force a failure at the last delete, after children have already been cleared.
-- PostgreSQL must restore every record and remove the temporary delete scope.
create function pg_temp.fail_final_farm_delete() returns trigger language plpgsql as $$
begin raise exception 'Intentional reset rollback test'; end $$;
create trigger reset_rollback_test before delete on public.farms for each row
 when(old.id='a2e20000-0000-0000-0000-000000000001') execute function pg_temp.fail_final_farm_delete();
set local role authenticated;
do $$ begin
 begin
  perform public.reset_farm_data(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000001','Reprice nursery farm');
  raise exception 'FAILED: partial reset committed';
 exception when raise_exception then
  if sqlerrm<>'Intentional reset rollback test' then raise; end if;
 end;
end $$;
reset role;
select pg_temp.check_reprice_nursery((select count(*)=2 from public.pond_nursery_transfers where source_pond_id in(select id from public.ponds where farm_id='a2e20000-0000-0000-0000-000000000001')),'Failed reset restores nursery transfers');
select pg_temp.check_reprice_nursery(exists(select 1 from public.inventory_receipts where id='a2e60000-0000-0000-0000-000000000001'),'Failed reset restores used purchases');
select pg_temp.check_reprice_nursery(exists(select 1 from public.harvests where id='a2e90000-0000-0000-0000-000000000005'),'Failed reset restores harvests');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.farm_reset_deletion_scope),'Failed reset restores deletion permissions');
drop trigger reset_rollback_test on public.farms;
set local role authenticated;
select public.add_store_purchase(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000002','Minerals','Untouched mineral',null,null,10,'kg',1,'bags',100,null,current_date);
select public.reset_farm_data_completely(gen_random_uuid(),'a2e20000-0000-0000-0000-000000000001','Reprice nursery farm') new_farm \gset
reset role;
select pg_temp.check_reprice_nursery(not exists(select 1 from public.farms where id='a2e20000-0000-0000-0000-000000000001'),'Original farm and all FK descendants physically deleted');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.ponds where farm_id=:'new_farm'),'Replacement has zero ponds');
select pg_temp.check_reprice_nursery((select count(*)=1 from public.ponds where farm_id='a2e20000-0000-0000-0000-000000000002'),'Independent same-name farm pond untouched');
select pg_temp.check_reprice_nursery((select remaining=10 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where p.farm_id='a2e20000-0000-0000-0000-000000000002'),'Other stock untouched');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.reviews where source_transaction_id='a2e90000-0000-0000-0000-000000000005'),'Transaction review removed');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.notifications where entity_id='a2e90000-0000-0000-0000-000000000005'),'Old notification removed');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.audit_logs where entity_id='a2e90000-0000-0000-0000-000000000005'),'Old record snapshot removed');
select pg_temp.check_reprice_nursery(exists(select 1 from public.buyer_profiles where id='a2e90000-0000-0000-0000-000000000001'),'Counterparty account preserved');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.farm_reset_deletion_scope),'No deletion permission persists');
select pg_temp.check_reprice_nursery(not exists(select 1 from public.seed_agreements where id='a2e90000-0000-0000-0000-000000000009'),'Exclusively linked legacy agreement deleted');
select pg_temp.check_reprice_nursery((select count(*)=1 from public.pond_block_members where block_id='a2eb0000-0000-0000-0000-000000000001'),'Other farm block assignment preserved');
rollback;
