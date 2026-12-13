\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_preparation(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('be100000-0000-0000-0000-000000000001','+919811119501','{"full_name":"Preparation owner"}'),
 ('be100000-0000-0000-0000-000000000002','+919811119502','{"full_name":"Other preparation owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('be200000-0000-0000-0000-000000000001','Preparation farm','be100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('be300000-0000-0000-0000-000000000001','be200000-0000-0000-0000-000000000001','Preparation pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('be300000-0000-0000-0000-000000000002','be200000-0000-0000-0000-000000000001','Report-only pond','VANNAMEI',1,'acre',4,'feet',auth.uid());
set local role authenticated;
select public.add_store_purchase(p_request:='be500000-0000-0000-0000-000000000001',
 p_farm:='be200000-0000-0000-0000-000000000001',p_category:='Chemicals',p_name:='Bleaching powder',
 p_brand:=null,p_feed_number:=null,p_quantity:=20,p_unit:='kg',p_package_weight:=null,
 p_package_unit:=null,p_price:=200,p_feed_code:=null,p_record_date:=current_date-5) product \gset

do $$ declare summary jsonb; begin
 summary:=public.get_pond_preparation_history('be300000-0000-0000-0000-000000000001');
 perform pg_temp.check_preparation((summary->>'preparation_record_count')::integer=0,'Opening keeps Ready');
 perform pg_temp.check_preparation(summary->>'preparation_id' is null,'Opening creates no preparation period');
 begin
  perform public.save_pond_record_entries('be300000-0000-0000-0000-000000000001',true,
    jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'date',current_date,'quantity',1,'session',1,'name','Feed')));
  raise exception 'FAILED: Feed unlocked before stocking';
 exception when sqlstate '22023' then null; end;
end $$;
select public.save_pond_record_entries('be300000-0000-0000-0000-000000000001',false,
 jsonb_build_array(jsonb_build_object('id','be600000-0000-0000-0000-000000000001','date',current_date-2,
   'name','Bleaching powder','quantity',4,'inventory_product_id',:'product')));
select public.save_pond_record_entries('be300000-0000-0000-0000-000000000001',false,
 jsonb_build_array(jsonb_build_object('id','be600000-0000-0000-0000-000000000001','date',current_date-2,
   'name','Bleaching powder','quantity',4,'inventory_product_id',:'product')));
select pg_temp.check_preparation((select sum(remaining)=16 from public.inventory_receipts where product_id=:'product'),'Preparation stock deducted once');
select public.save_other_expense_inputs('be300000-0000-0000-0000-000000000001',null,current_date-2,
 jsonb_build_array(jsonb_build_object('id','be700000-0000-0000-0000-000000000001','type','Labour','amount',150,'note','Pond preparation')));
insert into public.pond_water_reports(id,pond_id,report_date,ph,salinity,carbonates,bicarbonates,
 total_alkalinity,calcium,magnesium,total_hardness,entered_by) values
 ('be800000-0000-0000-0000-000000000001','be300000-0000-0000-0000-000000000001',current_date-2,7.8,15,0,80,100,150,500,900,auth.uid());
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by) values
 ('be900000-0000-0000-0000-000000000001','be300000-0000-0000-0000-000000000001',current_date-2,10,20,auth.uid()),
 ('be900000-0000-0000-0000-000000000002','be300000-0000-0000-0000-000000000002',current_date-2,0,0,auth.uid());
select pg_temp.check_preparation((public.get_pond_preparation_history('be300000-0000-0000-0000-000000000001')->>'preparation_record_count')::integer=4,'Four preparation input types saved');
select pg_temp.check_preparation((public.get_pond_preparation_history('be300000-0000-0000-0000-000000000002')->>'preparation_record_count')::integer=1,'Zero-cost lab report also means Preparation');
select pg_temp.check_preparation((select crop_id is null and days_of_culture is null from public.pond_water_reports where id='be800000-0000-0000-0000-000000000001'),'Preparation report has no fabricated crop or DOC');
select pg_temp.check_preparation((select count(*)=0 from public.pond_crop_cycles where pond_id='be300000-0000-0000-0000-000000000001'),'Preparation never starts a crop');

-- Preparation edits use the same optimistic revisions and FIFO corrections.
do $$ declare p uuid:='be300000-0000-0000-0000-000000000001';
 product uuid; a jsonb; e jsonb; lab jsonb; rev timestamptz;
begin
 select id into product from public.inventory_products where farm_id='be200000-0000-0000-0000-000000000001';
 a:=public.save_pond_record_entries(p,false,jsonb_build_array(jsonb_build_object(
   'id','be600000-0000-0000-0000-000000000001','date',current_date-2,'name','Bleaching powder','quantity',3,
   'inventory_product_id',product,'expected_revision',(select updated_at from public.pond_application_entries where id='be600000-0000-0000-0000-000000000001'))));
 perform pg_temp.check_preparation((select sum(remaining)=17 from public.inventory_receipts where product_id=product),'Preparation edit restores excess stock');
 a:=public.save_pond_record_entries(p,false,jsonb_build_array((a->0)||jsonb_build_object('quantity',4,'expected_revision',a->0->>'revision')));
 perform pg_temp.check_preparation((select sum(remaining)=16 from public.inventory_receipts where product_id=product),'Preparation correction deducts only the difference');
 begin
  perform public.save_pond_record_entries(p,false,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),
    'date',current_date-2,'name','Bleaching','quantity',100,'inventory_product_id',product)));
  raise exception 'FAILED: insufficient preparation stock accepted';
 exception when sqlstate '22023' then if sqlerrm not like 'Not enough available stock.%' then raise; end if; end;
 perform pg_temp.check_preparation((select sum(remaining)=16 from public.inventory_receipts where product_id=product),'Failed FIFO save leaves stock unchanged');
 perform pg_temp.check_preparation((select count(*)=1 from public.pond_application_entries where pond_id=p),'Failed FIFO save leaves no partial record');
 select jsonb_build_array(to_jsonb(x)) into e from public.manual_expenses x where id='be700000-0000-0000-0000-000000000001';
 e:=public.save_other_expense_inputs(p,null,current_date-2,jsonb_build_array(jsonb_build_object(
   'id',e->0->>'id','type','Labour','amount',160,'revision',e->0->>'updated_at')));
 e:=public.save_other_expense_inputs(p,null,current_date-2,jsonb_build_array(jsonb_build_object(
   'id',e->0->>'id','type','Labour','amount',150,'revision',e->0->>'updated_at')));
 select updated_at into rev from public.pond_water_reports where id='be800000-0000-0000-0000-000000000001';
 lab:=public.update_daily_report_observation('water',p,jsonb_build_object('id','be800000-0000-0000-0000-000000000001',
   'report_date',current_date-2,'ph',7.9,'expected_revision',rev));
 perform pg_temp.check_preparation(lab->>'days_of_culture' is null,'Preparation water correction retains absent DOC');
 begin
  perform public.update_daily_report_observation('water',p,jsonb_build_object('id','be800000-0000-0000-0000-000000000001',
   'report_date',current_date-2,'ph',8,'expected_revision',rev));
  raise exception 'FAILED: stale preparation lab edit accepted';
 exception when sqlstate '40001' then null; end;
 select updated_at into rev from public.pond_vibrio_reports where id='be900000-0000-0000-0000-000000000002';
 perform public.delete_daily_report_observation('be300000-0000-0000-0000-000000000002','microbiology',
   'be900000-0000-0000-0000-000000000002',rev);
 perform pg_temp.check_preparation((public.get_pond_preparation_history('be300000-0000-0000-0000-000000000002')->>'preparation_record_count')::int=0,'Deleting the last preparation record returns Ready');
end $$;

-- A pending record on the actual stocking day is During cycle afterwards.
select public.save_pond_record_entries('be300000-0000-0000-0000-000000000001',false,
 jsonb_build_array(jsonb_build_object('id','be600000-0000-0000-0000-000000000002','date',current_date,
   'name','Bleaching powder','quantity',2,'inventory_product_id',:'product')));
select public.start_pond_crop('be300000-0000-0000-0000-000000000001','be400000-0000-0000-0000-000000000001',100,
 current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',0,false,'Preparation crop');
select pg_temp.check_preparation((select sum(remaining)=14 from public.inventory_receipts where product_id=:'product'),'Stocking does not deduct preparation stock again');
select pg_temp.check_preparation((select count(*)=2 from public.inventory_usage where pond_id='be300000-0000-0000-0000-000000000001' and crop_id='be400000-0000-0000-0000-000000000001'),'Preparation usage linked to actual crop');
select pg_temp.check_preparation((select application_cost=60 and total_expenditure=210 from public.get_pond_cycle_financials('be300000-0000-0000-0000-000000000001')),'Current-cycle costs include preparation exactly once');
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('be300000-0000-0000-0000-000000000001','be400000-0000-0000-0000-000000000001');
 perform pg_temp.check_preparation(jsonb_array_length(h->'applications')=2,'History retains both treatment dates');
 perform pg_temp.check_preparation(jsonb_array_length(h->'water_reports')=1 and jsonb_array_length(h->'microbiology_reports')=1,'Lab history follows the crop');
 perform pg_temp.check_preparation((h->'financials'->>'total_expenditure')::numeric=210,'History financials include preparation once');
 perform pg_temp.check_preparation((select count(*)=1 from jsonb_array_elements(h->'applications') r where (r->>'treatment_date')::date<current_date),'Only earlier-date treatment is Preparation');
end $$;

select public.edit_running_pond_cycle('be300000-0000-0000-0000-000000000001','be400000-0000-0000-0000-000000000001',
 'be410000-0000-0000-0000-000000000001',100,current_date-1,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',0);
select pg_temp.check_preparation((select days_of_culture is null from public.pond_water_reports where id='be800000-0000-0000-0000-000000000001'),'Stocking correction keeps earlier preparation without DOC');
select public.edit_running_pond_cycle('be300000-0000-0000-0000-000000000001','be400000-0000-0000-0000-000000000001',
 'be410000-0000-0000-0000-000000000002',100,current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',0);

-- A forgotten preparation expense can be added after stocking, using its date.
select public.save_other_expense_inputs('be300000-0000-0000-0000-000000000001','be400000-0000-0000-0000-000000000001',current_date-3,
 jsonb_build_array(jsonb_build_object('id','be700000-0000-0000-0000-000000000002','type','Drying work','amount',50)));
select pg_temp.check_preparation((select total_expenditure=260 from public.get_pond_cycle_financials('be300000-0000-0000-0000-000000000001')),'Late preparation included in intended crop');
select public.close_pond_cycle('be300000-0000-0000-0000-000000000001');
select public.save_other_expense_inputs('be300000-0000-0000-0000-000000000001',null,current_date,
 jsonb_build_array(jsonb_build_object('id','be700000-0000-0000-0000-000000000003','type','Next preparation','amount',25)));
select pg_temp.check_preparation((select total_expenditure=260 from public.get_pond_cycle_financials('be300000-0000-0000-0000-000000000001')),'Next preparation does not change previous crop totals');
select pg_temp.check_preparation((public.get_store_crop_report('be400000-0000-0000-0000-000000000001')->'expenses'->>'Other expenses')::numeric=200,'Store crop report excludes pending next-crop preparation');
select pg_temp.check_preparation((public.get_pond_preparation_history('be300000-0000-0000-0000-000000000001')->>'preparation_record_count')::integer=1,'Closed pond can prepare for next crop');
do $$ begin
 begin
  perform public.save_other_expense_inputs('be300000-0000-0000-0000-000000000001',null,current_date-1,
    jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Old crop','amount',10)));
  raise exception 'FAILED: preparation overlapped older crop';
 exception when sqlstate '22023' then null; end;
end $$;

select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.get_pond_preparation_history('be300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: foreign user read preparation';
 exception when sqlstate '42501' then null; end;
 perform pg_temp.check_preparation(jsonb_array_length(public.get_pond_preparation_summaries())=0,'Foreign user cannot list preparation');
end $$;
-- Incoming nursery stocking uses a successor pond ID, preserving preparation.
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
select public.save_other_expense_inputs('be300000-0000-0000-0000-000000000002',null,current_date-2,
 jsonb_build_array(jsonb_build_object('id','be700000-0000-0000-0000-000000000004','type','Destination preparation','amount',15)));
reset role;
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('be300000-0000-0000-0000-000000000003','be200000-0000-0000-0000-000000000001','Nursery source','VANNAMEI',1,'acre',4,'feet','be100000-0000-0000-0000-000000000001');
set local role authenticated;
select public.save_other_expense_inputs('be300000-0000-0000-0000-000000000003',null,current_date-4,
 jsonb_build_array(jsonb_build_object('id','be700000-0000-0000-0000-000000000005','type','Nursery preparation','amount',100)));
select public.start_pond_crop('be300000-0000-0000-0000-000000000003','be400000-0000-0000-0000-000000000003',1000,
 current_date-3,date_trunc('month',current_date)::date,2,'Hatchery','VANNAMEI',0,false,'Nursery crop');
select public.shift_nursery_crop_with_measurements('be420000-0000-0000-0000-000000000001',
 'be300000-0000-0000-0000-000000000003','be300000-0000-0000-0000-000000000002',100,current_date,1,100,'count') destination \gset
select pg_temp.check_preparation((select total_expenditure=25 from public.get_pond_cycle_financials(:'destination')),'Incoming nursery crop includes own preparation and carried nursery preparation once');
select pg_temp.check_preparation((select total_expenditure=90 from public.get_pond_cycle_financials('be300000-0000-0000-0000-000000000003')),'Nursery source retains only its remaining preparation cost');
select pg_temp.check_preparation((select crop_id is not null and pond_id=:'destination' from public.manual_expenses where id='be700000-0000-0000-0000-000000000004'),'Preparation follows actual nursery destination');

-- A viewer can read records but not their prices or edit them.
select public.save_pond_record_entries('be300000-0000-0000-0000-000000000001',false,
 jsonb_build_array(jsonb_build_object('id','be600000-0000-0000-0000-000000000003','date',current_date,
   'name','Bleaching powder','quantity',1,'inventory_product_id',:'product')));
reset role;
insert into public.farm_members(id,farm_id,user_id,role,can_view_financials,status) values
 ('be430000-0000-0000-0000-000000000001','be200000-0000-0000-0000-000000000001','be100000-0000-0000-0000-000000000002','MANAGER',false,'ACTIVE');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('be430000-0000-0000-0000-000000000001','be300000-0000-0000-0000-000000000001','READ');
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare h jsonb; begin
 h:=public.get_pond_preparation_history('be300000-0000-0000-0000-000000000001');
 perform pg_temp.check_preparation(h->>'preparation_cost_rupees' is null and h->>'can_write_records'='false','Preparation permissions are explicit');
 perform pg_temp.check_preparation(jsonb_array_length(h->'applications')=1 and not ((h->'applications'->0) ? 'amount') and jsonb_array_length(h->'expenses')=0,'Preparation financials are redacted');
 begin
  perform public.save_other_expense_inputs('be300000-0000-0000-0000-000000000001',null,current_date,
   jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','No permission','amount',10)));
  raise exception 'FAILED: read-only viewer saved preparation';
 exception when sqlstate '42501' then null; end;
end $$;
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
select public.reset_farm_data_completely('be440000-0000-0000-0000-000000000001','be200000-0000-0000-0000-000000000001','Preparation farm');
reset role;
select pg_temp.check_preparation(not exists(select 1 from public.pond_preparations),'Farm reset removes preparation periods and their canonical dependencies');

rollback;
