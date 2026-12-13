\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.assert_sharing(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.sharing_keys(data jsonb) returns setof text language plpgsql as $$
declare item record; child jsonb;
begin
  if jsonb_typeof(data)='object' then
    for item in select * from jsonb_each(data) loop
      return next item.key;
      return query select * from pg_temp.sharing_keys(item.value);
    end loop;
  elsif jsonb_typeof(data)='array' then
    for child in select * from jsonb_array_elements(data) loop
      return query select * from pg_temp.sharing_keys(child);
    end loop;
  end if;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('e7100000-0000-0000-0000-000000000001','+919711111101','{"full_name":"Sharing owner"}'),
 ('e7100000-0000-0000-0000-000000000002','+919711111102','{"full_name":"Sharing viewer"}'),
 ('e7100000-0000-0000-0000-000000000003','+919711111103','{"full_name":"Sharing manager"}'),
 ('e7100000-0000-0000-0000-000000000004','+919711111104','{"full_name":"Sharing suspended viewer"}'),
 ('e7100000-0000-0000-0000-000000000005','+919711111105','{"full_name":"Sharing buyer","user_type":"BUYER"}');
update public.profiles set status='SUSPENDED' where id='e7100000-0000-0000-0000-000000000004';
insert into public.farms(id,name,owner_user_id,location_text) values
 ('e7200000-0000-0000-0000-000000000001','PRIVATE_FARM_NAME','e7100000-0000-0000-0000-000000000001','PRIVATE_FARM_ADDRESS');
insert into public.farm_members(farm_id,user_id,role,default_permission_level,status) values
 ('e7200000-0000-0000-0000-000000000001','e7100000-0000-0000-0000-000000000003','MANAGER','WRITE','ACTIVE');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by,notes) values
 ('e7300000-0000-0000-0000-000000000001','e7200000-0000-0000-0000-000000000001','Shared pond','VANNAMEI',1,'acre',4,'feet',auth.uid(),'PRIVATE_POND_NOTES'),
 ('e7300000-0000-0000-0000-000000000002','e7200000-0000-0000-0000-000000000001','PRIVATE_OTHER_POND','VANNAMEI',2,'acre',4,'feet',auth.uid(),null),
 ('e7300000-0000-0000-0000-000000000003','e7200000-0000-0000-0000-000000000001','Empty pond','VANNAMEI',3,'acre',4,'feet',auth.uid(),null);
set local role authenticated;
select pg_temp.assert_sharing(public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000003') is null,
 'No running crop returns no sharing settings');
select public.start_pond_cycle('e7300000-0000-0000-0000-000000000001','e7400000-0000-0000-0000-000000000001',100000,
 current_date-3,date_trunc('month',current_date)::date,4,'PRIVATE_OLD_HATCHERY','VANNAMEI',0,false);
select public.save_pond_record_entries('e7300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','e7500000-0000-0000-0000-000000000001','date',current_date-1,'session',1,'name','PRIVATE_OLD_CYCLE_FEED','quantity',999)));
select public.close_pond_cycle('e7300000-0000-0000-0000-000000000001');
reset role;
-- Historical fixture: the preceding crop actually closed yesterday.
update public.pond_crop_cycles set closed_at=now()-interval '1 day' where id='e7400000-0000-0000-0000-000000000001';
update public.ponds set closed_at=now()-interval '1 day' where id='e7300000-0000-0000-0000-000000000001';
set local role authenticated;
select public.start_pond_cycle('e7300000-0000-0000-0000-000000000001','e7400000-0000-0000-0000-000000000002',100000,
 current_date,date_trunc('month',current_date)::date,4,'PRIVATE_HATCHERY','VANNAMEI',null,false);
select public.start_pond_cycle('e7300000-0000-0000-0000-000000000002','e7400000-0000-0000-0000-000000000003',200000,
 current_date,date_trunc('month',current_date)::date,2,'PRIVATE_OTHER_HATCHERY','VANNAMEI',null,false);
select pg_temp.assert_sharing(public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001')->>'visibility'='PRIVATE'
 and public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001')->>'share_code' is null,
 'Running crops are private by default');
select public.add_inventory_purchase('e7600000-0000-0000-0000-000000000001','e7200000-0000-0000-0000-000000000001',
 'Feed','Shared Feed','Avanti',1,4,'bags',25,'bags',1000) feed_id \gset
select public.add_inventory_purchase('e7600000-0000-0000-0000-000000000002','e7200000-0000-0000-0000-000000000001',
 'Probiotics','Shared Treatment',null,null,10,'kg',1,'packets',1000) treatment_id \gset
select public.save_pond_record_entries('e7300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','e7500000-0000-0000-0000-000000000002','date',current_date,'session',1,'name','Shared Feed','quantity',10,'inventory_product_id',:'feed_id')));
select public.save_pond_record_entries('e7300000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','e7500000-0000-0000-0000-000000000003','date',current_date,'name','Shared Treatment','quantity',1,'inventory_product_id',:'treatment_id')));
select public.save_sampling_observation('e7300000-0000-0000-0000-000000000001','e7500000-0000-0000-0000-000000000004',current_date,100,'PRIVATE_SAMPLE_NOTE',null);
insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,notes,entered_by)
 values('e7300000-0000-0000-0000-000000000001',current_date,'08:00','PRIVATE_FEED_NOTE',auth.uid());
select public.save_feeding_tray_observations('e7300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object(
 'id','e7500000-0000-0000-0000-000000000005','feeding_date',current_date,'feed_number',1,'check_after_minutes',75,'readings',array['EMPTY','FEW','LOT','EMPTY'])));
insert into public.pond_water_reports(id,pond_id,report_date,ph,salinity,carbonates,bicarbonates,total_alkalinity,calcium,
 magnesium,total_hardness,potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,chloride,notes,entered_by)
 values('e7500000-0000-0000-0000-000000000006','e7300000-0000-0000-0000-000000000001',current_date,8,15,10,120,130,40,
 80,429.32,20,200,0.1,0.0123,0.2,500,'PRIVATE_WATER_NOTE',auth.uid());
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,total_bacteria_count,notes,entered_by)
 values('e7500000-0000-0000-0000-000000000007','e7300000-0000-0000-0000-000000000001',current_date,20,5,100,'PRIVATE_MICRO_NOTE',auth.uid());
insert into public.pond_harvest_records(id,pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,
 price_per_kg,total_price,buyer_name,notes,entered_by)
 values('e7500000-0000-0000-0000-000000000008','e7300000-0000-0000-0000-000000000001','e7400000-0000-0000-0000-000000000002',
 current_date,true,10,100,50,500,'PRIVATE_BUYER_CONTACT','PRIVATE_HARVEST_NOTE',auth.uid());
insert into public.manual_expenses(pond_id,expense_date,category,description,amount,entered_by)
 values('e7300000-0000-0000-0000-000000000001',current_date,'Preparation','PRIVATE_EXPENSE',111,auth.uid());
reset role;
select set_config('test.sharing.original_feed_cost',(select cost_snapshot::text from public.pond_feed_entries
 where id='e7500000-0000-0000-0000-000000000002'),true);
set local role authenticated;
select count(*) from public.get_pond_operational_metrics('e7300000-0000-0000-0000-000000000001');
reset role;
-- A newer snapshot from another crop cannot become the public insight.
insert into public.pond_metric_snapshots(pond_id,calculated_at,estimated_biomass_kg,calculation_payload_json)
 values('e7300000-0000-0000-0000-000000000001',clock_timestamp()+interval '1 minute',999999,
 jsonb_build_object('crop_id','e7400000-0000-0000-0000-000000000001','method','DENSITY_DOC','doc',0,'stock_signature',md5('')));
set local role authenticated;
select set_config('test.sharing.code',public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','EVERYONE')->>'share_code',true);
select pg_temp.assert_sharing(current_setting('test.sharing.code') ~ '^[a-z0-9]{6}$','Generated code is six lowercase letters/digits');
select pg_temp.assert_sharing(public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001')->>'visibility'='EVERYONE',
 'Owner sharing settings persist');
select set_config('test.sharing.other_code',public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000002','EVERYONE')->>'share_code',true);
select pg_temp.assert_sharing(current_setting('test.sharing.other_code')<>current_setting('test.sharing.code'),'Published crop codes are unique');
select public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000002','PRIVATE');
do $$ begin
 begin perform public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','SPECIFIC');
 raise exception 'FAILED: Unsupported specific-user sharing enabled'; exception when sqlstate '22023' then null; end;
 begin perform public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000003','EVERYONE');
 raise exception 'FAILED: Empty pond published'; exception when sqlstate '22023' then null; end;
end $$;

-- A normal signed-in outsider receives exactly one requested crop and no
-- ability to query its tenant tables or mutate it using an existing API.
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(public.search_shared_pond_cycle(substr(current_setting('test.sharing.code'),1,3)) is null,
 'Prefix lookup does not reveal a pond');
select pg_temp.assert_sharing(public.search_shared_pond_cycle('%') is null,'Wildcard lookup does not reveal a pond');
select pg_temp.assert_sharing(public.search_shared_pond_cycle(current_setting('test.sharing.other_code')) is null,'Revoked crop is undiscoverable');
select pg_temp.assert_sharing(public.search_shared_pond_cycle('  '||upper(current_setting('test.sharing.code'))||'  ')->'pond'->>'id'=
 'e7300000-0000-0000-0000-000000000001','Exact code lookup safely normalizes case and whitespace');
do $$ begin perform set_config('test.sharing.payload',public.get_shared_pond_cycle(current_setting('test.sharing.code'))::text,true); end $$;
do $$ declare payload jsonb:=current_setting('test.sharing.payload')::jsonb; archive jsonb; kind text; begin
 archive:=payload->'archive';
 perform pg_temp.assert_sharing(payload->'cycle'->>'id'='e7400000-0000-0000-0000-000000000002','Only current published crop returned');
 perform pg_temp.assert_sharing((payload->'pond'->>'doc')::int=0 and (payload->'pond'->>'today_feed_kg')::numeric=10
   and (payload->'pond'->>'latest_count')::numeric=100 and (payload->'pond'->>'count_age_days')::int=0,'Shared card reports current farming facts');
 perform pg_temp.assert_sharing((payload->'pond'->>'area_square_meters')::numeric>4000
   and (payload->'pond'->>'check_tray_count')::int=4,'Shared area and configured tray count included');
 perform pg_temp.assert_sharing((payload->'cycle'->>'total_seed')::bigint=100000
   and (payload->'cycle'->>'total_feed_kg')::numeric=10 and (payload->'cycle'->>'total_harvest_kg')::numeric=10,
   'Selected cycle totals exclude past cycles');
 perform pg_temp.assert_sharing(payload->'insights'->>'calculated_at' is not null
   and (payload->'insights'->>'estimated_biomass_kg')::numeric is distinct from 999999,
   'Published insight is validated for this crop rather than the newest private snapshot');
 foreach kind in array array['feeds','applications','counts','feed_days','trays','water_reports','microbiology_reports','stockings','harvests'] loop
  perform pg_temp.assert_sharing(jsonb_array_length(archive->kind)=1,'Published crop contains its own '||kind);
 end loop;
 perform pg_temp.assert_sharing(jsonb_array_length(archive->'trays'->0->'readings')=4,'Historical tray observations preserve all readings');
 perform pg_temp.assert_sharing(not exists(select 1 from pg_temp.sharing_keys(payload) k where k=any(array[
  'farm_id','owner_user_id','full_name','mobile','phone','location_text','boundary_geojson','centroid_latitude','centroid_longitude',
  'entered_by','created_by','published_by','client_idempotency_key','request_key','inventory_product_id','seed_agreement_id',
  'notes','supplier_name','hatchery_name','amount','unit_price_snapshot','cost_snapshot','price_per_kg','total_price','buyer_name',
  'financials','expenses','total_expenditure','estimated_stock_value','revenue','total_cost'
 ])),'Positive allowlists omit all financial, identity, contact, location and Store fields');
 perform pg_temp.assert_sharing(payload::text not like '%PRIVATE_%'
   and payload::text not like '%e7400000-0000-0000-0000-000000000001%'
   and payload::text not like '%e7300000-0000-0000-0000-000000000002%',
   'No private free text, past crop or other pond identity leaks');
end $$;
-- Shifting is part of the shared crop, but the connected private pond stays
-- private in both directions. Its identity, stock and financial data are omitted.
reset role;
insert into public.pond_nursery_transfers(id,source_pond_id,source_crop_id,destination_pond_id,destination_crop_id,
 shift_date,pl_shifted,source_original_stocked_pl,source_remaining_pl_before,share_percent,inherited_feed_kg,
 source_name_snapshot,destination_name_snapshot,request_new_pond,entered_by)
 values('e7900000-0000-0000-0000-000000000001','e7300000-0000-0000-0000-000000000001','e7400000-0000-0000-0000-000000000002',
 'e7300000-0000-0000-0000-000000000002','e7400000-0000-0000-0000-000000000003',current_date,1000,100000,100000,1,0.1,
 'Shared pond','PRIVATE_OTHER_POND','{}','e7100000-0000-0000-0000-000000000001');
set local role authenticated;
do $$ declare payload jsonb; transfer jsonb; begin
 payload:=public.get_shared_pond_cycle(current_setting('test.sharing.code'));
 transfer:=payload->'archive'->'transfers'->0;
 perform pg_temp.assert_sharing(transfer->>'other_pond_name'='Another pond'
   and (transfer->>'pl_shifted')::int=1000 and (transfer->>'inherited_feed_kg')::numeric=0.1,
   'Published crop includes only its moved PL and allocated feed');
 perform pg_temp.assert_sharing(transfer->>'destination_pond_id' is null
   and payload::text not like '%PRIVATE_OTHER_POND%'
   and payload::text not like '%e7300000-0000-0000-0000-000000000002%',
   'Outgoing transfer masks private destination');
end $$;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
select public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000002','EVERYONE');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
do $$ declare transfer jsonb; begin
 transfer:=public.get_shared_pond_cycle(current_setting('test.sharing.other_code'))->'archive'->'transfers'->0;
 perform pg_temp.assert_sharing(transfer->>'source_pond_id' is null
   and transfer->>'destination_pond_id'='e7300000-0000-0000-0000-000000000002'
   and transfer->>'other_pond_name'='Another pond','Incoming transfer masks source pond identity');
end $$;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
select public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000002','PRIVATE');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(not public.can_access_pond('e7300000-0000-0000-0000-000000000001')
 and not public.can_write_pond('e7300000-0000-0000-0000-000000000001'),'Shared viewing grants no tenant/write permission');
select pg_temp.assert_sharing((select count(*)=0 from public.ponds where id='e7300000-0000-0000-0000-000000000001')
 and (select count(*)=0 from public.pond_crop_cycles where pond_id='e7300000-0000-0000-0000-000000000001')
 and (select count(*)=0 from public.pond_feed_entries where pond_id='e7300000-0000-0000-0000-000000000001')
 and (select count(*)=0 from public.farms where id='e7200000-0000-0000-0000-000000000001')
 and (select count(*)=0 from public.inventory_products where farm_id='e7200000-0000-0000-0000-000000000001'),
 'Existing RLS still hides pond, crop, ledger, farm and inventory tables');
do $$ declare affected integer; begin
 update public.ponds set name='Intruder edit' where id='e7300000-0000-0000-0000-000000000001';
 get diagnostics affected=row_count;
 perform pg_temp.assert_sharing(affected=0,'Visitor cannot directly update the pond');
 begin perform public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','PRIVATE');
 raise exception 'FAILED: Visitor changed visibility'; exception when insufficient_privilege then null; end;
 begin perform public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001');
 raise exception 'FAILED: Visitor read owner-only settings'; exception when insufficient_privilege then null; end;
 begin perform public.get_pond_cycle_history('e7300000-0000-0000-0000-000000000001','e7400000-0000-0000-0000-000000000001');
 raise exception 'FAILED: Visitor read private history'; exception when insufficient_privilege then null; end;
 begin perform public.save_sampling_observation('e7300000-0000-0000-0000-000000000001',gen_random_uuid(),current_date,50,'intruder',null);
 raise exception 'FAILED: Visitor wrote sampling'; exception when insufficient_privilege then null; end;
 begin perform public.save_pond_record_entries('e7300000-0000-0000-0000-000000000001',true,jsonb_build_array(
  jsonb_build_object('id',gen_random_uuid(),'date',current_date,'session',2,'name','intruder','quantity',99)));
 raise exception 'FAILED: Visitor wrote feeding'; exception when insufficient_privilege then null; end;
 begin perform * from public.pond_cycle_shares;
 raise exception 'FAILED: Visitor listed all share codes'; exception when insufficient_privilege then null; end;
 begin perform public.shared_pond_cycle_summary(current_setting('test.sharing.code'));
 raise exception 'FAILED: Visitor bypassed lookup throttle through helper'; exception when insufficient_privilege then null; end;
 begin insert into public.pond_share_successful_lookups(user_id,crop_id)
  values(auth.uid(),'e7400000-0000-0000-0000-000000000003');
 raise exception 'FAILED: Visitor forged a successful lookup'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','PRIVATE');
 raise exception 'FAILED: Manager changed owner publication'; exception when insufficient_privilege then null; end;
end $$;
-- Everyone includes active BlueTrace accounts outside the farmer role.
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000005',true);
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code'))->'pond'->>'name'='Shared pond',
 'Active buyer can view explicitly published farming records');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000004',true);
do $$ begin
 begin perform public.search_shared_pond_cycle(current_setting('test.sharing.code'));
 raise exception 'FAILED: Suspended viewer read sharing'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 begin perform public.get_shared_pond_cycle(current_setting('test.sharing.code'));
 raise exception 'FAILED: Missing authenticated identity read sharing'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.assert_sharing(not has_function_privilege('anon','public.search_shared_pond_cycle(text)','EXECUTE')
 and not has_function_privilege('anon','public.get_shared_pond_cycle(text)','EXECUTE')
 and not has_function_privilege('anon','public.set_pond_cycle_sharing(uuid,text)','EXECUTE'),'Anonymous sharing access disabled');

-- A hard search budget applies to guesses made through either entry point.
delete from public.pond_share_lookup_limits where user_id='e7100000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
do $$ declare i integer; begin
 for i in 1..60 loop
  perform pg_temp.assert_sharing(public.search_shared_pond_cycle('bad') is null,'Unmatched search returns normally and counts');
 end loop;
 perform pg_temp.assert_sharing(public.search_shared_pond_cycle('bad')->>'error'='RATE_LIMITED','Search number 61 is rate limited');
 perform pg_temp.assert_sharing(public.get_shared_pond_cycle('newbad')->>'error'='RATE_LIMITED','Detail guesses cannot bypass exhausted search budget');
 perform pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code'))->'pond'->>'name'='Shared pond',
  'Known shared crop can refresh under separate detail budget');
end $$;
reset role;
select pg_temp.assert_sharing((select attempts=61 from public.pond_share_lookup_limits
 where user_id='e7100000-0000-0000-0000-000000000002' and scope='SEARCH'),'Rate-limit increments persist after misses and limits');
update public.pond_share_lookup_limits set attempts=599 where user_id='e7100000-0000-0000-0000-000000000002' and scope='DETAIL';
set local role authenticated;
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code'))->'pond'->>'name'='Shared pond',
 'Detail request 600 is allowed');
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code'))->>'error'='RATE_LIMITED',
 'Detail request 601 is limited');
reset role;
update public.pond_share_lookup_limits set window_started_at=clock_timestamp()-interval '2 hours'
 where user_id='e7100000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.assert_sharing(public.search_shared_pond_cycle(current_setting('test.sharing.code'))->'pond'->>'name'='Shared pond',
 'Search budget renews after its hour');

-- Revocation is checked again on every request, including known-code refresh.
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
select public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','PRIVATE');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code')) is null
 and public.search_shared_pond_cycle(current_setting('test.sharing.code')) is null,'Making private immediately revokes discovery and known-code reads');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
select pg_temp.assert_sharing(public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','EVERYONE')->>'share_code'=
 current_setting('test.sharing.code'),'Republishing same crop preserves its reserved code');
reset role;
update public.profiles set status='SUSPENDED' where id='e7100000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code')) is null,'Suspended owner cannot expose farm data');
reset role;
update public.profiles set status='ACTIVE' where id='e7100000-0000-0000-0000-000000000001';
update public.farms set archived_at=now() where id='e7200000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code')) is null,'Archived farm cannot expose published crop');
reset role;
update public.farms set archived_at=null where id='e7200000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
select public.close_pond_cycle('e7300000-0000-0000-0000-000000000001');
select pg_temp.assert_sharing(public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001') is null,'Closed pond has no sharing settings');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code')) is null,'Closing a crop revokes its code');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000001',true);
reset role;
-- An imported same-day successor also starts private. Native start-cycle date
-- validation is independent of sharing and is covered by its own smoke suite.
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,batch_month,check_tray_count)
 values('e7400000-0000-0000-0000-000000000004','e7300000-0000-0000-0000-000000000001','VANNAMEI',current_date,
 date_trunc('month',current_date)::date,2);
update public.ponds set status='ACTIVE',closed_at=null,stocking_date=current_date,purchased_pl=80000,bonus_pl=0,check_tray_count=2
 where id='e7300000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.assert_sharing(public.get_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001')->>'visibility'='PRIVATE',
 'Next crop starts private even after a published crop');
select set_config('test.sharing.new_code',public.set_pond_cycle_sharing('e7300000-0000-0000-0000-000000000001','EVERYONE')->>'share_code',true);
select pg_temp.assert_sharing(current_setting('test.sharing.new_code')<>
 current_setting('test.sharing.code'),'Next crop gets its own new code');
select set_config('request.jwt.claim.sub','e7100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.code')) is null,'Old code never opens the next crop');
select pg_temp.assert_sharing(public.get_shared_pond_cycle(current_setting('test.sharing.new_code'))->>'insights' is null,
 'New crop cannot reuse the preceding crop operational estimates');
reset role;
select pg_temp.assert_sharing((select enabled=false from public.pond_cycle_shares where crop_id='e7400000-0000-0000-0000-000000000002'),
 'Closure persists revocation in share record');
select pg_temp.assert_sharing((select quantity_kg=10 and cost_snapshot=current_setting('test.sharing.original_feed_cost')::numeric
 from public.pond_feed_entries where id='e7500000-0000-0000-0000-000000000002')
 and (select cardinality(readings)=4 from public.pond_tray_checks where id='e7500000-0000-0000-0000-000000000005'),
 'Sharing and visitor attempts preserve original cost and tray observations');
rollback;
