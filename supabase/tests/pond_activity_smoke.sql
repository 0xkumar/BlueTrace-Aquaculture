\set ON_ERROR_STOP on
-- Autocommit is intentional: app requests commit separately. A single request
-- may touch a row many times, but must make just one final activity entry.
set time zone 'Asia/Kolkata';
create function pg_temp.check_activity(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ca100000-0000-4000-8000-000000000001','+919799991201','{"full_name":"Activity owner"}'),
 ('ca100000-0000-4000-8000-000000000002','+919799991202','{"full_name":"Restricted staff"}'),
 ('ca100000-0000-4000-8000-000000000003','+919799991203','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('ca200000-0000-4000-8000-000000000001','Activity farm','ca100000-0000-4000-8000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','ca100000-0000-4000-8000-000000000001',false);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ca300000-0000-4000-8000-000000000001','ca200000-0000-4000-8000-000000000001','Pond 1','VANNAMEI',1,'acre',5,'feet',auth.uid()),
 ('ca300000-0000-4000-8000-000000000002','ca200000-0000-4000-8000-000000000001','Pond 2','VANNAMEI',1,'acre',5,'feet',auth.uid()),
 ('ca300000-0000-4000-8000-000000000003','ca200000-0000-4000-8000-000000000001','Pond 3','VANNAMEI',1,'acre',5,'feet',auth.uid());
insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
 values(auth.uid(),'RECORD_SAVED','pond_feed_entry',gen_random_uuid());
select pg_temp.check_activity(jsonb_array_length(public.get_pond_activity('ca200000-0000-4000-8000-000000000001'))=3,
 'new pond additions captured; incomplete generic audit logs omitted');

do $$ declare i integer; p record; item uuid; payload jsonb; begin
 for i in 1..4 loop
  item:=public.add_store_purchase(gen_random_uuid(),'ca200000-0000-4000-8000-000000000001',
   'Feed','Activity Feed','Activity Feed',i,10,'bags',25,'bags',2500,i::text,current_date-5);
  perform set_config('test.activity.product_'||i,item::text,false);
 end loop;
 for p in select id from public.ponds where farm_id='ca200000-0000-4000-8000-000000000001' order by name loop
  perform public.start_pond_crop(p.id,gen_random_uuid(),500000,current_date-85,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false,'Activity test');
  payload:='[]'::jsonb;
  for i in 1..4 loop
   payload:=payload||jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date-1,
    'session',i,'name','Feed '||i,'quantity',10+i,'inventory_product_id',current_setting('test.activity.product_'||i)));
  end loop;
  perform public.save_pond_record_entries(p.id,true,payload);
 end loop;
end $$;
select pg_temp.check_activity((select count(*)=12 from public.pond_activity_events
 where farm_id='ca200000-0000-4000-8000-000000000001' and category='Feed' and activity_type='Add'),
 'four feeds in each of three ponds make 12 Add entries');
select pg_temp.check_activity(not exists(select 1 from public.pond_activity_events where category='Feed details'),
 'automatic empty feed metadata creates no extra activity');
select set_config('test.activity.feed',(select id::text from public.pond_feed_entries
 where pond_id='ca300000-0000-4000-8000-000000000001' and session_number=1),false);
select set_config('test.activity.feed_payload',(select jsonb_build_array(jsonb_build_object('id',id,'date',feed_date,
 'session',session_number,'name','Feed 1','quantity',quantity_kg,'inventory_product_id',inventory_product_id))::text
 from public.pond_feed_entries where id=current_setting('test.activity.feed')::uuid),false);
select public.save_pond_record_entries('ca300000-0000-4000-8000-000000000001',true,current_setting('test.activity.feed_payload')::jsonb);
select pg_temp.check_activity((select count(*)=12 from public.pond_activity_events where category='Feed'),
 'lost-response save retry is idempotent');
select public.save_pond_record_entries('ca300000-0000-4000-8000-000000000001',true,
 jsonb_build_array((current_setting('test.activity.feed_payload')::jsonb->0)||jsonb_build_object('quantity',23,
 'expected_revision',(select updated_at from public.pond_feed_entries where id=current_setting('test.activity.feed')::uuid))));
select pg_temp.check_activity((select (before_value->>'quantity')::numeric=11 and (after_value->>'quantity')::numeric=23
 from public.pond_activity_events where source_id=current_setting('test.activity.feed') and activity_type='Edit'),
 'edit retains before and updated quantities');
-- Repricing the inventory bill changes costs, but is not a second feed edit.
select public.edit_inventory_purchase(gen_random_uuid(),'ca200000-0000-4000-8000-000000000001',
 (select id from public.inventory_receipts where product_id=current_setting('test.activity.product_1')::uuid limit 1),
 10,'bags',2750,current_date-5,0);
select pg_temp.check_activity((select count(*)=2 from public.pond_activity_events where source_id=current_setting('test.activity.feed')),
 'derived price changes are excluded');
do $$ declare n bigint; begin
 select count(*) into n from public.pond_activity_events;
 begin
  perform public.save_pond_record_entries('ca300000-0000-4000-8000-000000000001',true,
   jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'session',9,
    'name','Feed 1','quantity',100000,'inventory_product_id',current_setting('test.activity.product_1'))));
  raise exception 'FAILED: stock shortage accepted';
 exception when sqlstate '22023' then null; end;
 perform pg_temp.check_activity((select count(*)=n from public.pond_activity_events),'failed save leaves no activity');
end $$;
select public.delete_pond_record_entry('ca300000-0000-4000-8000-000000000001',true,
 current_setting('test.activity.feed')::uuid,(select updated_at from public.pond_feed_entries where id=current_setting('test.activity.feed')::uuid));
select pg_temp.check_activity((select (before_value->>'quantity')::numeric=23 and after_value is null
 from public.pond_activity_events where source_id=current_setting('test.activity.feed') and activity_type='Delete'),
 'removed quantity survives deletion');

select public.save_sampling_observation('ca300000-0000-4000-8000-000000000001',gen_random_uuid(),current_date,50,'Today sample',null);
select public.save_other_expense_inputs('ca300000-0000-4000-8000-000000000001',
 (select id from public.pond_crop_cycles where pond_id='ca300000-0000-4000-8000-000000000001' and closed_at is null),current_date,
 jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Labour','amount',1500)));
update public.ponds set name='Renamed Pond 1' where id='ca300000-0000-4000-8000-000000000001';
select pg_temp.check_activity(exists(select 1 from public.pond_activity_events where category='Sampling'
 and after_value->>'count_value'='50.00' and not after_value ? 'quantity'),'sampling count stays a detail, not usage quantity');
select pg_temp.check_activity(exists(select 1 from public.pond_activity_events where category='Pond'
 and before_value->>'name'='Pond 1' and after_value->>'name'='Renamed Pond 1'),'pond rename has complete before/after values');
select pg_temp.check_activity(exists(select 1 from public.pond_activity_events where category='Feed' and pond_name='Pond 1'),
 'earlier events retain their pond name snapshot');

-- Same-transaction edits consolidate and keep the earliest before-value.
begin;
update public.ponds set location_text='One' where id='ca300000-0000-4000-8000-000000000001';
update public.ponds set location_text='Two' where id='ca300000-0000-4000-8000-000000000001';
commit;
select pg_temp.check_activity((select count(*)=1 from public.pond_activity_events where source_id='ca300000-0000-4000-8000-000000000001'
 and after_value->>'location_text'='Two'),'multiple writes make one final edit');

-- Stable composite cursor, including equal timestamps, has no duplicates.
select public.add_store_purchase(gen_random_uuid(),'ca200000-0000-4000-8000-000000000001',
 'Chemicals','Activity chemical',null,null,20,'kg',null,null,200,null,current_date-5) chemical \gset
select public.save_pond_record_entries('ca300000-0000-4000-8000-000000000002',false,
 jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date-1,
 'name','Activity chemical','quantity',2,'inventory_product_id',:'chemical')));
insert into public.pond_water_reports(pond_id,report_date,ph,dissolved_oxygen,salinity,temperature,
 carbonates,bicarbonates,total_alkalinity,calcium,magnesium,total_hardness,entered_by)
 values('ca300000-0000-4000-8000-000000000002',current_date-1,7.8,6,15,30,0,80,100,150,500,900,auth.uid());
insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,entered_by)
 values('ca300000-0000-4000-8000-000000000002',current_date-1,10,20,auth.uid());
insert into public.pond_tray_checks(pond_id,crop_id,feeding_at,checking_at,readings,entered_by,feed_number,feeding_date,check_after_minutes)
 values('ca300000-0000-4000-8000-000000000002',
 (select id from public.pond_crop_cycles where pond_id='ca300000-0000-4000-8000-000000000002' and closed_at is null),
 (current_date-1+time '10:00') at time zone 'Asia/Kolkata',
 (current_date-1+time '11:00') at time zone 'Asia/Kolkata',array['EMPTY','FEW','LOT'],auth.uid(),1,current_date-1,null);
insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,buyer_name,entered_by)
 values('ca300000-0000-4000-8000-000000000001',
 (select id from public.pond_crop_cycles where pond_id='ca300000-0000-4000-8000-000000000001' and closed_at is null),
 current_date,true,75,50,300,22500,'Buyer name',auth.uid());
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ca300000-0000-4000-8000-000000000004','ca200000-0000-4000-8000-000000000001','Recipient pond','VANNAMEI',1,'acre',5,'feet',auth.uid()),
 ('ca300000-0000-4000-8000-000000000005','ca200000-0000-4000-8000-000000000001','Deleted pond','VANNAMEI',1,'acre',5,'feet',auth.uid());
select public.shift_nursery_crop_with_measurements(gen_random_uuid(),'ca300000-0000-4000-8000-000000000003',
 'ca300000-0000-4000-8000-000000000004',25000,current_date,500,20,'g');
delete from public.ponds where id='ca300000-0000-4000-8000-000000000005';
select pg_temp.check_activity((select count(distinct category)=7 from public.pond_activity_events
 where category in ('Chemicals','Water report','Microbiology','Tray check','Harvest','Nursery shift','Cycle')),
 'application, reports, tray, harvest, nursery and cycle events are covered');
select pg_temp.check_activity((select count(*)=1 from public.pond_activity_events where category='Nursery shift'),
 'nursery allocations create one shift, not duplicate usage activity');
select pg_temp.check_activity(exists(select 1 from jsonb_array_elements(public.get_pond_activity('ca200000-0000-4000-8000-000000000001',null,null,100)) r
 where r->>'pond_name'='Deleted pond' and r->>'activity_type'='Delete'),
 'owners can read a pond deletion after the pond has gone');
update public.pond_activity_events set occurred_at='2026-12-15 12:00:00+00' where farm_id='ca200000-0000-4000-8000-000000000001';
do $$ declare first_page jsonb; second_page jsonb; cursor jsonb; full_page jsonb; begin
 full_page:=public.get_pond_activity('ca200000-0000-4000-8000-000000000001',null,null,100);
 first_page:=public.get_pond_activity('ca200000-0000-4000-8000-000000000001',null,null,5);
 cursor:=first_page->4;
 second_page:=public.get_pond_activity('ca200000-0000-4000-8000-000000000001',(cursor->>'occurred_at')::timestamptz,cursor->>'event_key',100);
 perform pg_temp.check_activity(first_page||second_page=full_page,'equal-time paging is complete and stable');
 perform pg_temp.check_activity(full_page->0->>'activity_date'='2026-12-15' and full_page->0->>'activity_time'='17:30','dates and times use farm timezone');
end $$;

insert into public.farm_members(id,farm_id,user_id,role,status,can_view_financials) values
 ('ca400000-0000-4000-8000-000000000001','ca200000-0000-4000-8000-000000000001','ca100000-0000-4000-8000-000000000002','WORKER','ACTIVE',false);
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('ca400000-0000-4000-8000-000000000001','ca300000-0000-4000-8000-000000000001','READ');
select set_config('request.jwt.claim.sub','ca100000-0000-4000-8000-000000000002',false);
set role authenticated;
do $$ declare rows jsonb; begin
 rows:=public.get_pond_activity('ca200000-0000-4000-8000-000000000001',null,null,100);
 perform pg_temp.check_activity(jsonb_array_length(rows)>0,'read-only staff can read permitted activity');
 perform pg_temp.check_activity(not exists(select 1 from jsonb_array_elements(rows) r where r->>'pond_name' in ('Pond 2','Pond 3')),'staff cannot see unassigned ponds');
 perform pg_temp.check_activity(not exists(select 1 from jsonb_array_elements(rows) r where r->>'category'='Other Expenses'),'financial activity is hidden without financial permission');
 perform pg_temp.check_activity(not exists(select 1 from jsonb_array_elements(rows) r where
  r->'after_value' ?| array['price_per_kg','total_price','buyer_name']), 'harvest prices and buyer details are redacted');
 begin perform 1 from public.pond_activity_events; raise exception 'FAILED: direct journal access'; exception when insufficient_privilege then null; end;
 begin perform public.pond_activity_value('ponds','{}'); raise exception 'FAILED: internal helper access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('ca400000-0000-4000-8000-000000000001','ca300000-0000-4000-8000-000000000004','READ');
set role authenticated;
do $$ declare shift jsonb; begin
 select r into shift from jsonb_array_elements(public.get_pond_activity('ca200000-0000-4000-8000-000000000001',null,null,100)) r
 where r->>'category'='Nursery shift';
 perform pg_temp.check_activity(shift->>'pond_name'='Recipient pond' and
  not (shift->'after_value' ? 'source_pond') and shift->'after_value'->>'destination_pond'='Recipient pond',
  'recipient-only access sees its shift without the private source pond name');
end $$;
select set_config('request.jwt.claim.sub','ca100000-0000-4000-8000-000000000003',false);
do $$ begin
 begin perform public.get_pond_activity('ca200000-0000-4000-8000-000000000001'); raise exception 'FAILED: foreign farm access'; exception when insufficient_privilege then null; end;
end $$;
set role anon;
do $$ begin
 begin perform public.get_pond_activity('ca200000-0000-4000-8000-000000000001'); raise exception 'FAILED: anonymous access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS complete future activity, 12 usages, edit/delete, idempotency, atomicity, permissions and paging' result;
