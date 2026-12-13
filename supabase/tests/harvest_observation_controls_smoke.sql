\set ON_ERROR_STOP on
begin;
-- Keep this transactional fixture separate from the persistent Start Cycle race fixture.
set local time zone 'Asia/Kolkata';
create function pg_temp.check_harvest(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ee100000-0000-0000-0000-000000000001','+919700008901','{"full_name":"Harvest owner"}'),
 ('ee100000-0000-0000-0000-000000000002','+919700008902','{"full_name":"Other owner"}'),
 ('ee100000-0000-0000-0000-000000000003','+919700008903','{"full_name":"Restricted writer"}'),
 ('ee100000-0000-0000-0000-000000000004','+919700008904','{"full_name":"Read only member"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('ee200000-0000-0000-0000-000000000001','Harvest farm','ee100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,status,default_permission_level,can_view_financials) values
 ('ee200000-0000-0000-0000-000000000001','ee100000-0000-0000-0000-000000000003','WORKER','ACTIVE','WRITE',false),
 ('ee200000-0000-0000-0000-000000000001','ee100000-0000-0000-0000-000000000004','WORKER','ACTIVE','READ',false);
select set_config('request.jwt.claim.sub','ee100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ee300000-0000-0000-0000-000000000001',
 'farm_id','ee200000-0000-0000-0000-000000000001','name','Harvest pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001',125000,current_date-87,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0);
select public.add_inventory_purchase('ee800000-0000-0000-0000-000000000001','ee200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,2,'bags',25,'bags',1000) feed_item \gset
select public.save_pond_record_entries('ee300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','ee600000-0000-0000-0000-000000000001','date',current_date,'session',1,'name','Store feed','quantity',48.6,'inventory_product_id',:'feed_item')));
select public.save_sampling_observation('ee300000-0000-0000-0000-000000000001','ee700000-0000-0000-0000-000000000001',current_date,50,'Measured',null);
create temporary table harvest_metrics_before as select * from public.get_pond_operational_metrics('ee300000-0000-0000-0000-000000000001');

create function pg_temp.save_harvest(p_id uuid,p_day date,p_weight numeric,p_count numeric,p_price numeric,p_partial boolean,p_revision timestamptz default null,p_buyer text default 'Buyer')
returns jsonb language sql as $$ select public.save_harvest_observation('ee300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id',p_id,'harvest_date',p_day,'weight_kg',p_weight,'count_per_kg',p_count,'price_per_kg',p_price,'is_partial',p_partial,
 'buyer_name',p_buyer,'notes','Measured harvest','expected_revision',p_revision)) $$;
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date-2,100,40,200,true);
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000002',current_date,50,50,300,false);
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000002',current_date,50,50,300,false);
select pg_temp.check_harvest((select count(*)=2 and sum(total_price)=35000 and sum(weight_kg)=150 from public.pond_harvest_records), 'Harvests on different days are separate and retried Save cannot duplicate revenue');
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=35000, 'Cycle economics sees both receipts');
select pg_temp.check_harvest((select (f->>'costs_complete')::boolean and (f->>'total_expenditure')::numeric=1944
 and (f->>'realized_harvest_revenue_rupees')::numeric-(f->>'total_expenditure')::numeric=33056
 from (select public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials' f) q),
 'Known Store cost and harvest revenue produce correct recorded profit');
-- New IDs and date corrections cannot create a second harvest for a day.
do $$ declare revision timestamptz; begin
 begin perform pg_temp.save_harvest('ee500000-0000-0000-0000-000000000099',current_date,10,40,200,true);
 raise exception 'FAILED: duplicate day accepted'; exception when sqlstate '22023' then
  if sqlerrm not like 'Only one harvest per pond per day.%' then raise; end if; end;
 select updated_at into revision from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000001';
 begin perform pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date,100,40,200,true,revision);
 raise exception 'FAILED: date collision accepted'; exception when sqlstate '22023' then
  if sqlerrm not like 'Only one harvest per pond per day.%' then raise; end if; end;
 -- Older APKs write directly, so the table trigger enforces the rule too.
 begin insert into public.pond_harvest_records(id,pond_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,buyer_name,notes,entered_by)
 values('ee500000-0000-0000-0000-000000000098','ee300000-0000-0000-0000-000000000001',current_date,true,1,40,200,200,'Buyer','',auth.uid());
 raise exception 'FAILED: direct duplicate insert accepted'; exception when sqlstate '22023' then
  if sqlerrm not like 'Only one harvest per pond per day.%' then raise; end if; end;
end $$;
select pg_temp.check_harvest((select count(*)=2 and sum(total_price)=35000 and min(harvest_date)=current_date-2 from public.pond_harvest_records), 'Duplicate additions and conflicting edits preserve all existing harvests');
-- Editing one harvest recomputes its own total and leaves the other intact.
select updated_at::text as old_revision from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000001' \gset
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date-1,120,60,250,false,:'old_revision');
select pg_temp.check_harvest((select count(*)=2 and sum(total_price)=45000 and sum(weight_kg)=170 from public.pond_harvest_records), 'Edited weight, count, price, type and date update one record exactly once');
select pg_temp.check_harvest((select (x->>'total_harvest_kg')::numeric=170 and (x->>'harvest_date')::date=current_date
 from jsonb_array_elements(public.get_pond_cycles('ee300000-0000-0000-0000-000000000001')) x), 'Cycle harvest weight/date derive from remaining records');
select pg_temp.check_harvest((select status='ACTIVE' from public.ponds where id='ee300000-0000-0000-0000-000000000001'), 'Full harvest entry does not close the cycle');
select pg_temp.check_harvest((select (f->>'total_expenditure')::numeric=1944
 and (f->>'realized_harvest_revenue_rupees')::numeric-(f->>'total_expenditure')::numeric=43056
 from (select public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials' f) q),
 'Harvest correction changes profit by the revenue delta without changing Store costs');
-- Stale writers and missing revisions cannot change a corrected record.
do $$ begin
 begin perform pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date,99,40,200,true,'2000-01-01');
 raise exception 'FAILED: stale edit'; exception when sqlstate '40001' then null; end;
 begin perform public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000001',null);
 raise exception 'FAILED: missing revision deleted'; exception when sqlstate '40001' then null; end;
end $$;
-- Restricted writers may correct weight/count while keeping hidden prices.
select set_config('request.jwt.claim.sub','ee100000-0000-0000-0000-000000000003',true);
do $$ declare row_data jsonb; revision timestamptz; begin
 row_data:=public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001');
 select (h->>'updated_at')::timestamptz into revision from jsonb_array_elements(row_data->'harvests') h where h->>'id'='ee500000-0000-0000-0000-000000000001';
 row_data:=pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date-1,125,60,null,true,revision,null);
 perform pg_temp.check_harvest(not (row_data ? 'price_per_kg' or row_data ? 'total_price' or row_data ? 'buyer_name'), 'Correction result hides financial data');
 begin perform pg_temp.save_harvest('ee500000-0000-0000-0000-000000000001',current_date-1,125,60,10,true,(row_data->>'updated_at')::timestamptz,null);
 raise exception 'FAILED: restricted writer changed price'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','ee100000-0000-0000-0000-000000000001',true);
select pg_temp.check_harvest((select weight_kg=125 and count_per_kg=60 and price_per_kg=250 and total_price=31250 and buyer_name='Buyer' from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000001'), 'Hidden saved price/buyer retained and revenue recomputed for corrected weight');
select public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000002',(select updated_at from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000002'));
select public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000002',null);
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=31250, 'Deleting one harvest removes only its revenue');
select pg_temp.check_harvest((select (x->>'total_harvest_kg')::numeric=125 and (x->>'harvest_date')::date=current_date-1 from jsonb_array_elements(public.get_pond_cycles('ee300000-0000-0000-0000-000000000001')) x), 'Latest harvest deletion restores the previous date and total');
do $$ begin
 begin perform pg_temp.save_harvest('ee500000-0000-0000-0000-000000000002',current_date,50,50,300,false);
 raise exception 'FAILED: deleted ID restored'; exception when sqlstate '40001' then null; end;
end $$;
select public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000001',(select updated_at from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000001'));
select pg_temp.check_harvest((select (x->>'total_harvest_kg')::numeric=0 and x->>'harvest_date' is null from jsonb_array_elements(public.get_pond_cycles('ee300000-0000-0000-0000-000000000001')) x), 'Deleting all harvests clears weight/date without retaining stale totals');
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=0, 'No remaining harvest means zero realized revenue');
select pg_temp.check_harvest((select m.estimated_biomass_kg=b.estimated_biomass_kg and m.fcr=b.fcr and m.weekly_growth_g is not distinct from b.weekly_growth_g
 from public.get_pond_operational_metrics('ee300000-0000-0000-0000-000000000001') m cross join harvest_metrics_before b), 'Feed/sample based live biomass, FCR and growth remain consistent after harvest corrections');
select pg_temp.check_harvest((select sum(quantity_kg)=48.6 from public.pond_feed_entries where pond_id='ee300000-0000-0000-0000-000000000001'), 'Harvest changes preserve actual feed');
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000003',current_date,10.125,40,230.55,true);
select pg_temp.check_harvest((select total_price=round(10.125*230.55,2) from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000003'), 'Fresh re-addition uses exact currency rounding');
-- Confirmed buyer harvests have a separate identity; preserve the established
-- same-day overlap policy as a manual harvest moves dates or is removed.
reset role;
insert into public.harvests(id,pond_id,harvest_date,status) values
 ('ee900000-0000-0000-0000-000000000001','ee300000-0000-0000-0000-000000000001',current_date,'COMPLETED');
insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg) values
 ('ee900000-0000-0000-0000-000000000001',40,20,500);
set local role authenticated;
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=2334.32,
 'Manual and buyer harvest on the same date are not counted twice');
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000003',current_date-1,10.125,40,230.55,true,
 (select updated_at from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000003'));
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=12334.32,
 'Moving the manual date removes the overlap and reflects both actual dated records');
select public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000003',
 (select updated_at from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000003'));
select public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee900000-0000-0000-0000-000000000001',now());
select pg_temp.check_harvest((public.get_pond_cycle_history('ee300000-0000-0000-0000-000000000001','ee400000-0000-0000-0000-000000000001')->'financials'->>'realized_harvest_revenue_rupees')::numeric=10000,
 'Manual deletion preserves the independently confirmed buyer harvest');
select pg_temp.check_harvest((select (x->>'total_harvest_kg')::numeric=20 from jsonb_array_elements(public.get_pond_cycles('ee300000-0000-0000-0000-000000000001')) x), 'Buyer harvested weight remains after manual deletion');
select pg_temp.save_harvest('ee500000-0000-0000-0000-000000000004',current_date,0.015,40,1,true);
select pg_temp.check_harvest((select total_price=0.02 from public.pond_harvest_records where id='ee500000-0000-0000-0000-000000000004'), 'Half-paise rounding uses exact stored kg/price precision');
select pg_temp.check_harvest((select sum(remaining)=1.4 from public.inventory_receipts where product_id=:'feed_item'), 'Harvest correction/deletion does not consume or restore Feed stock');
select set_config('request.jwt.claim.sub','ee100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000003',now());
 raise exception 'FAILED: another owner deleted'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','ee100000-0000-0000-0000-000000000004',true);
do $$ begin
 begin perform public.delete_harvest_observation('ee300000-0000-0000-0000-000000000001','ee500000-0000-0000-0000-000000000003',now());
 raise exception 'FAILED: read-only user deleted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_harvest(not has_function_privilege('anon','public.delete_harvest_observation(uuid,uuid,timestamptz)','EXECUTE'), 'No anonymous deletion');
select pg_temp.check_harvest((select count(*)=3 from public.audit_logs where action='RECORD_DELETED' and entity_type='pond_harvest_record'), 'Deletion audit records occur exactly once');
rollback;
