\set ON_ERROR_STOP on
set time zone 'Asia/Kolkata';
-- Ten real legacy crops across three years, before permanent record links exist.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('af100000-0000-0000-0000-000000000001','+919700000321','{"full_name":"History owner"}'),
 ('af100000-0000-0000-0000-000000000002','+919700000322','{"full_name":"History reader"}'),
 ('af100000-0000-0000-0000-000000000003','+919700000323','{"full_name":"Other history owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('af200000-0000-0000-0000-000000000001','Three year history farm','af100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level,can_view_financials) values
 ('af200000-0000-0000-0000-000000000001','af100000-0000-0000-0000-000000000002','WORKER','READ',false);
insert into public.ponds(id,farm_id,name,species,created_by,status,boundary_geojson) values
 ('af300000-0000-0000-0000-000000000001','af200000-0000-0000-0000-000000000001','Ten cycle pond','VANNAMEI','af100000-0000-0000-0000-000000000001','CLOSED','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'),
 ('af300000-0000-0000-0000-000000000002','af200000-0000-0000-0000-000000000001','Partial harvest pond','VANNAMEI','af100000-0000-0000-0000-000000000001','ACTIVE','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}');
insert into public.feed_products(id,brand,product_name,stage,active) values
 ('af600000-0000-0000-0000-000000000001','History feed','1','FARMER_MANUAL_NAME',false);
-- Recreate the old unpriced harvest shape retained by the NOT VALID upgrade.
alter table public.pond_harvest_records drop constraint harvest_price_required;
-- Historical imports below intentionally bypass current-cycle write guards.
-- Constraints remain active; the migration must classify the saved old rows.
do $$ declare t text; begin
 foreach t in array array['pond_crop_cycles','pond_seed_stockings','pond_feed_entries','pond_application_entries','count_samples','pond_feed_day_details','manual_expenses','pond_harvest_records','harvests','pond_tray_checks','pond_water_reports','pond_vibrio_reports'] loop
  execute format('alter table public.%I disable trigger user',t);
 end loop;
end $$;
do $$ declare n integer; cid uuid; day date; owner_id uuid:='af100000-0000-0000-0000-000000000001'; pond uuid:='af300000-0000-0000-0000-000000000001'; begin
 for n in 1..10 loop
  cid:=('af400000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid; day:='2023-01-01'::date+(n-1)*110;
  insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,closed_at,created_at,batch_month,check_tray_count)
   values(cid,pond,'VANNAMEI',day,(day+90)::timestamptz,day::timestamptz,date_trunc('month',day),2);
  insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key,created_at)
   values(cid,pond,'Ten cycle pond','EXTERNAL','Historical hatchery '||n,100000,25000,day,owner_id,cid,day::timestamptz);
  insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by,created_at)
   values(pond,day+5,1,'af600000-0000-0000-0000-000000000001',n,10,n*10,owner_id,(day+5)::timestamptz);
  insert into public.pond_application_entries(pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,entered_by,created_at)
   values(pond,(day+6)::timestamptz,day+6,'History treatment '||n,1,'kg',n*2,owner_id,(day+6)::timestamptz);
  insert into public.count_samples(pond_id,sample_date,count_value,entered_by,created_at) values(pond,day+7,100+n,owner_id,(day+7)::timestamptz);
  insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,notes,entered_by) values(pond,day+5,'08:00','Cycle '||n,owner_id);
  insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by,created_at) values
   (pond,day,'PL purchase',100,owner_id,day::timestamptz),
   (pond,day,'Transportation',10,owner_id,day::timestamptz),
   (pond,day+8,'Electricity',3,owner_id,(day+8)::timestamptz);
  insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,entered_by,created_at)
   values(pond,cid,day+89,false,2,80,case when n=9 then null else 100 end,case when n=9 then null else 200 end,owner_id,(day+89)::timestamptz);
  insert into public.pond_tray_checks(pond_id,crop_id,feeding_date,feed_number,check_after_minutes,readings,entered_by,created_at)
   values(pond,cid,day+5,1,90,array['EMPTY','FEW'],owner_id,(day+5)::timestamptz);
  insert into public.pond_water_reports(pond_id,crop_id,report_date,ph,salinity,total_alkalinity,carbonates,bicarbonates,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,days_of_culture,entered_by,created_at)
   values(pond,cid,day+7,7.5,10,100,5,95,20,30,173.48,10,20,0,0,0,7,owner_id,(day+7)::timestamptz);
  insert into public.pond_vibrio_reports(pond_id,crop_id,report_date,yellow_colonies,green_colonies,entered_by,created_at)
   values(pond,cid,day+7,5,3,owner_id,(day+7)::timestamptz);
 end loop;
 -- Opening feed overlaps the old day-five daily row; quantity totals must
 -- use the opening balance once, while keeping the actual feed cost.
 update public.pond_crop_cycles set previous_feed_kg=50,previous_feed_through=stocking_date+5
  where id='af400000-0000-0000-0000-000000000010';
 -- A completed deal on the same date is displayed with its provenance but
 -- excluded from the sum already represented by the farmer's harvest record.
 insert into public.harvests(id,pond_id,harvest_date,status,created_at,completed_at)
  values('af700000-0000-0000-0000-000000000001',pond,('2023-01-01'::date+6*110+89),'COMPLETED',('2023-01-01'::date+6*110+88)::timestamptz,('2023-01-01'::date+6*110+90)::timestamptz);
 insert into public.harvests(id,pond_id,harvest_date,status,created_at)
  values('af700000-0000-0000-0000-000000000002',pond,('2023-01-01'::date+7*110+89),'OPEN',('2023-01-01'::date+7*110+88)::timestamptz);
 insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg,completed_at)
  values('af700000-0000-0000-0000-000000000001',80,3,333,'2025-01-20');
 insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by,created_at)
  values(pond,'2022-12-31','Pond preparation',4,owner_id,'2022-12-31');
 insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,created_at,batch_month,check_tray_count)
  values('af400000-0000-0000-0000-000000000099','af300000-0000-0000-0000-000000000002','VANNAMEI',current_date-10,now()-interval '10 days',date_trunc('month',current_date),2);
 insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,entered_by)
  values('af300000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099',current_date-2,true,1,100,100,100,owner_id);
end $$;
do $$ declare t text; begin
 foreach t in array array['pond_crop_cycles','pond_seed_stockings','pond_feed_entries','pond_application_entries','count_samples','pond_feed_day_details','manual_expenses','pond_harvest_records','harvests','pond_tray_checks','pond_water_reports','pond_vibrio_reports'] loop
  execute format('alter table public.%I enable trigger user',t);
 end loop;
end $$;

alter table public.pond_harvest_records add constraint harvest_price_required
 check(price_per_kg is not null and total_price is not null and total_price=round(weight_kg*price_per_kg,2)) not valid;
