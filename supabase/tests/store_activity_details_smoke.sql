\set ON_ERROR_STOP on
begin;
create function pg_temp.check_details(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a9a10000-0000-0000-0000-000000000001','+919700009911','{"full_name":"Rajesh"}'),
 ('a9a10000-0000-0000-0000-000000000002','+919700009912','{"full_name":"Manager","user_type":"MANAGER"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a9a20000-0000-0000-0000-000000000001','Details farm','a9a10000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level) values
 ('a9a21000-0000-0000-0000-000000000001','a9a20000-0000-0000-0000-000000000001','a9a10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','a9a10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.add_store_purchase('a9a50000-0000-0000-0000-000000000001','a9a20000-0000-0000-0000-000000000001','Probiotics','Avanthi Bact',null,null,10,'kg',1,'bottles',1200,null,current_date) product \gset
select public.edit_inventory_purchase('a9a60000-0000-0000-0000-000000000001','a9a20000-0000-0000-0000-000000000001','a9a50000-0000-0000-0000-000000000001',8,'kg',1200,current_date,0,null);
select public.edit_inventory_purchase('a9a60000-0000-0000-0000-000000000002','a9a20000-0000-0000-0000-000000000001','a9a50000-0000-0000-0000-000000000001',6,'kg',900,current_date,1,null);
-- A previously used, fully returned product retains its history after deletion.
-- A never-used deleted product is now forgotten instead (tested separately).
reset role;
update public.inventory_receipts set ever_used=true where id='a9a50000-0000-0000-0000-000000000001';
set local role authenticated;
select public.delete_store_purchase(gen_random_uuid(),'a9a20000-0000-0000-0000-000000000001','a9a50000-0000-0000-0000-000000000001','purchase',2);
select public.set_store_variant_retired('a9a20000-0000-0000-0000-000000000001',:'product',true);
select public.set_store_variant_retired('a9a20000-0000-0000-0000-000000000001',:'product',false);
select public.set_inventory_product_archived('a9a20000-0000-0000-0000-000000000001',:'product',true);
select public.set_inventory_product_archived('a9a20000-0000-0000-0000-000000000001',:'product',false);
select public.save_store_pl_record('a9a80000-0000-0000-0000-000000000001','a9a20000-0000-0000-0000-000000000001',current_date,false,1000,20,0.1,100,10);
select public.edit_store_pl_record(gen_random_uuid(),'a9a20000-0000-0000-0000-000000000001','a9a80000-0000-0000-0000-000000000001',current_date,800,10,0.1,80,10,0);
select public.delete_store_purchase(gen_random_uuid(),'a9a20000-0000-0000-0000-000000000001','a9a80000-0000-0000-0000-000000000001','pl_purchase',1);
set constraints all immediate;
reset role;
select pg_temp.check_details((select (after_value->>'quantity')::numeric=10 and before_value is null from public.store_activity_events where event_key='inventory_receipts:a9a50000-0000-0000-0000-000000000001'),'Original addition remains 10 after edit and deletion');
select pg_temp.check_details((select (before_value->>'quantity')::numeric=10 and (after_value->>'quantity')::numeric=8 and (before_value->>'total_cost')::numeric=1200.00 and (after_value->>'total_cost')::numeric=1200.00 and after_value->>'added_by'='Rajesh' from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000001'),'First edit retains its own purchase comparison and creator');
select pg_temp.check_details((select (before_value->>'quantity')::numeric=8 and (after_value->>'quantity')::numeric=6 and (after_value->>'total_cost')::numeric=900.00 from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000002'),'Second edit compares 8 to 6');
select pg_temp.check_details((select (before_value->>'quantity')::numeric=6 and after_value is null from public.store_activity_events where event_key='store_purchase_deletions:purchase:a9a50000-0000-0000-0000-000000000001'),'Deletion retains final purchase');
select pg_temp.check_details((select bool_and(details_saved and product_name is not null) from public.store_activity_events where farm_id='a9a20000-0000-0000-0000-000000000001'),'All action types have details');
select pg_temp.check_details((select bool_and(before_value->>'status'='Available' and after_value->>'status'='Retired') from public.store_activity_events where activity_type='pack_retired' and farm_id='a9a20000-0000-0000-0000-000000000001'),'Retirement snapshots use exact product states');
select pg_temp.check_details((select bool_and(before_value->>'status'='Retired' and after_value->>'status'='Available') from public.store_activity_events where activity_type='pack_restored' and farm_id='a9a20000-0000-0000-0000-000000000001'),'Restore independent of subsequent archive');
select pg_temp.check_details((select (after_value->>'quantity')::numeric=1020 and (after_value->>'each_price')::numeric=0.1 from public.store_activity_events where event_key='store_pl_records:a9a80000-0000-0000-0000-000000000001'),'PL creation snapshot remains original');
select pg_temp.check_details((select (before_value->>'quantity')::numeric=1020 and (after_value->>'quantity')::numeric=810 from public.store_activity_events where activity_type='purchase_edited' and product_name='PL' and farm_id='a9a20000-0000-0000-0000-000000000001'),'PL edit has exact purchase, bonus and costs');
-- Simulate historical minimal events and recover through the durable journals.
update public.store_activity_events set details_saved=false,before_value=null,after_value=null where farm_id='a9a20000-0000-0000-0000-000000000001' and event_key like 'store_entry_edit_requests:%';
select public.capture_store_activity_details_row('store_entry_edit_requests',to_jsonb(x),true) from public.store_entry_edit_requests x where farm_id='a9a20000-0000-0000-0000-000000000001';
select pg_temp.check_details((select (before_value->>'quantity')::numeric=10 and (after_value->>'quantity')::numeric=8 from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000001'),'Backfill recovers first comparison through next edit');
select pg_temp.check_details((select (before_value->>'quantity')::numeric=8 and (after_value->>'quantity')::numeric=6 from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000002'),'Backfill recovers last comparison from deletion audit');
select public.save_store_activity_details('store_entry_edit_requests:a9a60000-0000-0000-0000-000000000001','{"quantity":999}',null);
select pg_temp.check_details((select (before_value->>'quantity')::numeric=10 from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000001'),'Frozen snapshots cannot be overwritten by retries');
select pg_temp.check_details(not has_function_privilege('authenticated','public.save_store_activity_details(text,jsonb,jsonb)','EXECUTE'),'Clients cannot forge details');
-- Exercise immediate constraints: after UPDATE repairs the pending journal.
set local role authenticated;
select public.add_store_purchase('a9a50000-0000-0000-0000-000000000002','a9a20000-0000-0000-0000-000000000001','Other','Immediate',null,null,10,'units',null,null,100,null,current_date);
select public.edit_inventory_purchase('a9a60000-0000-0000-0000-000000000003','a9a20000-0000-0000-0000-000000000001','a9a50000-0000-0000-0000-000000000002',8,'units',80,current_date,0,null);
reset role;
select pg_temp.check_details((select (before_value->>'quantity')::numeric=10 and (after_value->>'quantity')::numeric=8 from public.store_activity_events where event_key='store_entry_edit_requests:a9a60000-0000-0000-0000-000000000003'),'Immediate constraint mode records correct updated image');
set local role authenticated;
select set_config('request.jwt.claim.sub','a9a10000-0000-0000-0000-000000000002',true);
select pg_temp.check_details((select bool_and(not (coalesce(e->'before_value','{}') ?| array['total_cost','transport_cost','each_price']) and not (coalesce(e->'after_value','{}') ?| array['total_cost','transport_cost','each_price'])) from jsonb_array_elements(public.get_store_activity('a9a20000-0000-0000-0000-000000000001')) e),'Manager sees history without private prices');
rollback;
