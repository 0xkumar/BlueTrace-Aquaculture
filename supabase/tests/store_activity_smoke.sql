\set ON_ERROR_STOP on
begin;
create function pg_temp.check_activity(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a7a10000-0000-0000-0000-000000000001','+919700009901','{"full_name":"Activity owner"}'),
 ('a7a10000-0000-0000-0000-000000000002','+919700009902','{"full_name":"Activity manager","user_type":"MANAGER"}'),
 ('a7a10000-0000-0000-0000-000000000003','+919700009903','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a7a20000-0000-0000-0000-000000000001','Activity farm','a7a10000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('a7a20000-0000-0000-0000-000000000002','Other farm','a7a10000-0000-0000-0000-000000000003','UTC');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level) values
 ('a7a21000-0000-0000-0000-000000000001','a7a20000-0000-0000-0000-000000000001','a7a10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','a7a10000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare f uuid:='a7a20000-0000-0000-0000-000000000001';
 receipt uuid:='a7a50000-0000-0000-0000-000000000001'; p uuid; request uuid:=gen_random_uuid(); n integer; events jsonb;
begin
 p:=public.add_store_purchase(receipt,f,'Probiotics','Avanthi Bact',null,null,10,'kg',1,'bottles',1000,null,current_date-20);
 perform public.add_store_purchase(receipt,f,'Probiotics','Avanthi Bact',null,null,10,'kg',1,'bottles',1000,null,current_date-20);
 events:=public.get_store_activity(f);
 perform pg_temp.check_activity(jsonb_array_length(events)=1,'Creation retry produces one activity');
 perform pg_temp.check_activity(events->0->>'actor_name'='Activity owner','Creator name is recorded');
 perform pg_temp.check_activity(events->0->>'activity_date'=to_char(clock_timestamp() at time zone 'Asia/Kolkata','YYYY-MM-DD'),'Actual change date, not entered purchase date');
 perform public.edit_inventory_purchase(request,f,receipt,12,'kg',1200,current_date-19,0,null);
 perform public.edit_inventory_purchase(request,f,receipt,12,'kg',1200,current_date-19,0,null);
 n:=jsonb_array_length(public.get_store_activity(f));
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),f,receipt,-5,'kg',1,current_date,1,null);
  raise exception 'FAILED: invalid edit accepted';
 exception when sqlstate '22023' then null; end;
 perform pg_temp.check_activity(jsonb_array_length(public.get_store_activity(f))=n,'Failed edit has no activity');
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),f,receipt,13,'kg',1300,current_date-18,1,null);
  raise exception 'Simulated later transaction failure' using errcode='22023';
 exception when sqlstate '22023' then null; end;
 perform pg_temp.check_activity(jsonb_array_length(public.get_store_activity(f))=n,'Later failure rolls back both edit and its activity');
 perform public.set_store_variant_retired(f,p,true);
 perform public.set_store_variant_retired(f,p,true);
 perform public.set_store_variant_retired(f,p,false);
 perform public.set_store_purchase_blocked(gen_random_uuid(),f,receipt,true,1);
 perform public.set_store_purchase_blocked(gen_random_uuid(),f,receipt,false,2);
 perform public.remove_inventory_stock('a7a70000-0000-0000-0000-000000000001',f,p,2,'kg');
 perform public.delete_store_removal('a7a70000-0000-0000-0000-000000000002',f,'a7a70000-0000-0000-0000-000000000001',0);
 perform public.delete_store_purchase('a7a70000-0000-0000-0000-000000000003',f,receipt,'purchase',3);
 perform public.delete_store_purchase('a7a70000-0000-0000-0000-000000000003',f,receipt,'purchase',3);
 perform public.set_inventory_product_archived(f,p,true);
 perform public.set_inventory_product_archived(f,p,false);
 events:=public.get_store_activity(f);
 perform pg_temp.check_activity(jsonb_array_length(events)=11,'All explicit actions recorded once, including reversal and archive: '||events::text);
 perform pg_temp.check_activity((select count(*)=1 from jsonb_array_elements(events) e where e->>'activity_type'='purchase_deleted'),'Deletion survives receipt removal');
 perform pg_temp.check_activity((select count(*)=1 from jsonb_array_elements(events) e where e->>'activity_type'='stock_removed'),'Reversed removal retains original addition');
end $$;
-- PL additions/removals/edits use the same Activity page.
select public.save_store_pl_record('a7a80000-0000-0000-0000-000000000001','a7a20000-0000-0000-0000-000000000001',current_date,false,1000,0,0.1,100,0);
select public.edit_store_pl_record(gen_random_uuid(),'a7a20000-0000-0000-0000-000000000001','a7a80000-0000-0000-0000-000000000001',current_date,1000,0,0.2,200,0,0);
select public.delete_store_purchase(gen_random_uuid(),'a7a20000-0000-0000-0000-000000000001','a7a80000-0000-0000-0000-000000000001','pl_purchase',1);
set constraints all immediate;
select pg_temp.check_activity(jsonb_array_length(public.get_store_activity('a7a20000-0000-0000-0000-000000000001'))=14,'PL actions remain after deletion and deferred triggers deduplicate');
savepoint pond_pl_fixture;
set constraints all deferred;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a7a30000-0000-0000-0000-000000000001',
 'farm_id','a7a20000-0000-0000-0000-000000000001','name','Activity pond','species','VANNAMEI',
 'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record(gen_random_uuid(),'a7a20000-0000-0000-0000-000000000001',current_date,false,1000,0,0.1,100,0);
select public.start_pond_cycle('a7a30000-0000-0000-0000-000000000001','a7a40000-0000-0000-0000-000000000001',100,current_date,
 date_trunc('month',current_date)::date,4,'Store hatchery','VANNAMEI',null,true);
set constraints all immediate;
select pg_temp.check_activity(jsonb_array_length(public.get_store_activity('a7a20000-0000-0000-0000-000000000001'))=15,'Pond PL movements are not mislabeled as manual Store activity');
rollback to savepoint pond_pl_fixture;
reset role;
update public.profiles set full_name='Renamed owner' where id='a7a10000-0000-0000-0000-000000000001';
select pg_temp.check_activity((select bool_and(actor_name='Activity owner') from public.store_activity_events where farm_id='a7a20000-0000-0000-0000-000000000001'),'Names remain stable after profile rename');
select pg_temp.check_activity(not has_table_privilege('authenticated','public.store_activity_events','INSERT,UPDATE,DELETE,SELECT'),'No direct client activity access or mutation');
select pg_temp.check_activity(not has_function_privilege('authenticated','public.append_store_activity(text,uuid,text,timestamptz,uuid,text)','EXECUTE'),'Clients cannot forge events');
-- Backfill is repeatable, including the original add for a deleted purchase.
delete from public.store_activity_events where event_key='inventory_receipts:a7a50000-0000-0000-0000-000000000001';
select public.capture_store_activity_row('store_purchase_deletions',to_jsonb(d)) from public.store_purchase_deletions d where entry_id='a7a50000-0000-0000-0000-000000000001';
select public.capture_store_activity_row('store_purchase_deletions',to_jsonb(d)) from public.store_purchase_deletions d where entry_id='a7a50000-0000-0000-0000-000000000001';
select pg_temp.check_activity((select count(*)=14 from public.store_activity_events where farm_id='a7a20000-0000-0000-0000-000000000001'),'Backfill recovers deleted source and is idempotent');
-- Identical timestamps still paginate without gaps; farm time crosses midnight.
select public.append_store_activity('tie:'||n,'a7a20000-0000-0000-0000-000000000001','purchase_added','2020-01-01 23:45Z','a7a10000-0000-0000-0000-000000000001') from generate_series(1,5) n;
set local role authenticated;
do $$ declare first_page jsonb; second_page jsonb; last_row jsonb; f uuid:='a7a20000-0000-0000-0000-000000000001'; begin
 first_page:=public.get_store_activity(f,null,null,16); last_row:=first_page->15;
 second_page:=public.get_store_activity(f,(last_row->>'occurred_at')::timestamptz,last_row->>'event_key',10);
 perform pg_temp.check_activity(jsonb_array_length(second_page)=3 and second_page->0->>'event_key'='tie:3','Stable cursor across timestamp ties');
 perform pg_temp.check_activity(second_page->0->>'activity_date'='2020-01-02' and second_page->0->>'activity_time'='05:15','Farm timezone used for date grouping and time');
 begin perform public.get_store_activity('a7a20000-0000-0000-0000-000000000002');
  raise exception 'FAILED: unrelated farm readable'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','a7a10000-0000-0000-0000-000000000002',true);
select pg_temp.check_activity(jsonb_array_length(public.get_store_activity('a7a20000-0000-0000-0000-000000000001'))=19,'Farm member can read activity');
select public.add_store_purchase(gen_random_uuid(),'a7a20000-0000-0000-0000-000000000001','Other','Manager supply',null,null,1,'units',null,null,100,null,current_date);
select pg_temp.check_activity(public.get_store_activity('a7a20000-0000-0000-0000-000000000001')->0->>'actor_name'='Activity manager','Manager actions identify the manager, not the farm owner');
select set_config('request.jwt.claim.sub','a7a10000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_store_activity('a7a20000-0000-0000-0000-000000000001');
  raise exception 'FAILED: nonmember readable'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','a7a10000-0000-0000-0000-000000000001',true);
select public.reset_farm_data(gen_random_uuid(),'a7a20000-0000-0000-0000-000000000001','Activity farm') new_farm \gset
select pg_temp.check_activity(jsonb_array_length(public.get_store_activity(:'new_farm'))=0,'Fresh workspace starts with empty activity');
rollback;
