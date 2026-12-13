\set ON_ERROR_STOP on
begin;
create function pg_temp.check_reports(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ed100000-0000-0000-0000-000000000001','+919822222211','{"full_name":"Report owner"}'),
 ('ed100000-0000-0000-0000-000000000002','+919822222212','{"full_name":"Other owner"}'),
 ('ed100000-0000-0000-0000-000000000003','+919822222213','{"full_name":"Restricted member"}');
insert into public.farms(id,name,owner_user_id,created_at) values
 ('ed200000-0000-0000-0000-000000000001','Current farm','ed100000-0000-0000-0000-000000000001',now()-interval '2 days'),
 ('ed200000-0000-0000-0000-000000000002','Another owned farm','ed100000-0000-0000-0000-000000000001',now()-interval '1 day'),
 ('ed200000-0000-0000-0000-000000000003','Other farm','ed100000-0000-0000-0000-000000000002',now());
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by)
select md5('report-pond-'||n)::uuid,'ed200000-0000-0000-0000-000000000001','Pond '||n,'VANNAMEI',1,'acre',4,'feet',auth.uid() from generate_series(1,100) n;
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ed300000-0000-0000-0000-000000000002','ed200000-0000-0000-0000-000000000002','Second farm pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ed300000-0000-0000-0000-000000000003','ed200000-0000-0000-0000-000000000003','Other owner pond','VANNAMEI',1,'acre',4,'feet','ed100000-0000-0000-0000-000000000002');
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date)
select md5('report-cycle-'||n)::uuid,md5('report-pond-'||n)::uuid,'VANNAMEI',current_date-100 from generate_series(1,100) n;
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date) values
 ('ed400000-0000-0000-0000-000000000002','ed300000-0000-0000-0000-000000000002','VANNAMEI',current_date-50),
 ('ed400000-0000-0000-0000-000000000003','ed300000-0000-0000-0000-000000000003','VANNAMEI',current_date-50);
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by)
values(md5('report-pond-1')::uuid,current_date-1,'Labour',1250,auth.uid());
insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,entered_by) values
 (md5('report-pond-1')::uuid,md5('report-cycle-1')::uuid,current_date-2,true,10,100,200,2000,auth.uid()),
 (md5('report-pond-1')::uuid,md5('report-cycle-1')::uuid,current_date-1,false,20,100,200,4000,auth.uid());
set local role authenticated;
select pg_temp.check_reports(public.current_report_farm()='ed200000-0000-0000-0000-000000000001','Same farm as dashboard');
select pg_temp.check_reports(jsonb_array_length(public.get_farmer_report_cycles()->'cycles')=100,'All 100 cycles in a single farm');
select pg_temp.check_reports(jsonb_array_length(public.get_farmer_report_cycles()->'ponds')=100,'No second farm or foreign ponds');
select set_config('test.report.saved',public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001',E'  My\tReport  ',array[md5('report-cycle-1')::uuid,md5('report-cycle-1')::uuid])->>'id',true);
select pg_temp.check_reports((select cardinality(cycle_ids)=1 and name='My Report' from public.farmer_report_selections),'Fixed selection normalized and deduplicated');
-- Saved editor settings round-trip, while older clients retain their API.
select public.save_farmer_report_selection_with_filters(
  'ed200000-0000-0000-0000-000000000001', 'My Report', array[md5('report-cycle-1')::uuid],
  '{"from":"2026-01-01","to":"2026-12-31","blocks":["north"],"ponds":["pond-1"],"search":"Pond 01"}',
  current_setting('test.report.saved')::uuid);
select pg_temp.check_reports((select filters->>'search'='Pond 01' and filters->>'from'='2026-01-01' and filters->'blocks'='["north"]'::jsonb from public.farmer_report_selections),'Filter dates, blocks, ponds and search persisted');
select public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001','My Report',array[md5('report-cycle-1')::uuid],current_setting('test.report.saved')::uuid);
select pg_temp.check_reports((select filters->>'search'='Pond 01' from public.farmer_report_selections),'Legacy saves preserve filter settings');
do $$ begin
 begin perform public.save_farmer_report_selection_with_filters('ed200000-0000-0000-0000-000000000001','Invalid dates',array[md5('report-cycle-1')::uuid],'{"from":"2026-02-31","blocks":[],"ponds":[],"search":""}'); raise exception 'FAILED invalid filter date'; exception when invalid_parameter_value then null; end;
 begin perform public.save_farmer_report_selection_with_filters('ed200000-0000-0000-0000-000000000001','Invalid scope',array[md5('report-cycle-1')::uuid],'{"blocks":[4],"ponds":[],"search":""}'); raise exception 'FAILED invalid filter scope'; exception when invalid_parameter_value then null; end;
 begin perform public.save_farmer_report_selection_with_filters('ed200000-0000-0000-0000-000000000002','Wrong farm',array['ed400000-0000-0000-0000-000000000002'::uuid],'{"blocks":[],"ponds":[],"search":""}'); raise exception 'FAILED filtered farm switching'; exception when insufficient_privilege then null; end;
end $$;
select set_config('test.report.result',public.generate_farmer_cycle_report('ed200000-0000-0000-0000-000000000001',array[md5('report-cycle-1')::uuid,md5('report-cycle-1')::uuid,'ed400000-0000-0000-0000-000000000003'::uuid],current_setting('test.report.saved')::uuid)::text,true) as report_state \gset
select pg_temp.check_reports(jsonb_array_length(current_setting('test.report.result')::jsonb->'archives')=1 and (current_setting('test.report.result')::jsonb->>'unavailable')::int=1,'No duplicates or cross-farm injection');
select pg_temp.check_reports((current_setting('test.report.result')::jsonb#>>'{archives,0,archive,financials,realized_harvest_revenue_rupees}')::numeric=6000 and (current_setting('test.report.result')::jsonb#>>'{archives,0,archive,financials,total_expenditure}')::numeric=1250,'Distinct partial and final sales and recorded costs');
select pg_temp.check_reports((select viewed_at is not null from public.farmer_report_selections),'View timestamp saved');
select pg_temp.check_reports((public.generate_farmer_cycle_report('ed200000-0000-0000-0000-000000000001',(select array_agg(md5('report-cycle-'||n)::uuid) from generate_series(1,100) n))->>'unavailable')::int=0,'100-cycle generation');
do $$ begin
 begin perform public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001','my report',array[md5('report-cycle-1')::uuid]); raise exception 'FAILED duplicate name'; exception when unique_violation then null; end;
 begin perform public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001','Wrong farm',array['ed400000-0000-0000-0000-000000000002'::uuid]); raise exception 'FAILED foreign cycle'; exception when insufficient_privilege then null; end;
 begin perform public.generate_farmer_cycle_report('ed200000-0000-0000-0000-000000000002',array['ed400000-0000-0000-0000-000000000002'::uuid]); raise exception 'FAILED farm switching'; exception when insufficient_privilege then null; end;
 begin perform public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001','Empty','{}'::uuid[]); raise exception 'FAILED empty'; exception when invalid_parameter_value then null; end;
 begin insert into public.farmer_report_selections(owner_user_id,farm_id,name,cycle_ids) values(auth.uid(),'ed200000-0000-0000-0000-000000000001','Direct write',array[md5('report-cycle-1')::uuid]); raise exception 'FAILED direct write'; exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ed300000-0000-0000-0000-000000000101','ed200000-0000-0000-0000-000000000001','Nursery source','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ed300000-0000-0000-0000-000000000102','ed200000-0000-0000-0000-000000000001','Grow-out destination','VANNAMEI',1,'acre',4,'feet',auth.uid());
set local role authenticated;
select public.start_pond_crop('ed300000-0000-0000-0000-000000000101','ed400000-0000-0000-0000-000000000101',100,current_date-10,date_trunc('month',current_date-10)::date,4,'Hatchery','VANNAMEI',0,false,'Report transfer');
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values('ed300000-0000-0000-0000-000000000101',current_date-1,'Labour',1000,auth.uid());
select public.add_inventory_purchase('ed900000-0000-0000-0000-000000000001','ed200000-0000-0000-0000-000000000001','Feed','Report feed','Report feed',1,100,'kg',25,'bags',250) as report_feed \gset
select public.save_pond_record_entries('ed300000-0000-0000-0000-000000000101',true,jsonb_build_array(jsonb_build_object('id','ed700000-0000-0000-0000-000000000001','date',current_date,'name','Feed','session',1,'quantity',100,'inventory_product_id',:'report_feed')));
select public.shift_nursery_crop_with_measurements('ed800000-0000-0000-0000-000000000001','ed300000-0000-0000-0000-000000000101','ed300000-0000-0000-0000-000000000102',10,current_date,0.1,10,'g') as report_destination \gset
select set_config('test.report.transfer',public.generate_farmer_cycle_report('ed200000-0000-0000-0000-000000000001',array['ed400000-0000-0000-0000-000000000101'::uuid,(public.get_pond_cycles(:'report_destination'::uuid)->0->>'id')::uuid])::text,true) as report_state \gset
select pg_temp.check_reports((current_setting('test.report.transfer')::jsonb->>'unavailable')::int=0 and jsonb_array_length(current_setting('test.report.transfer')::jsonb->'archives')=2,'Both source and destination cycle IDs are included');
select sum((a#>>'{archive,financials,total_expenditure}')::numeric) as combined_costs,sum((a#>>'{archive,financials,feed_cost_transfer_rupees}')::numeric) as feed_transfers,sum((a#>>'{archive,financials,other_expense_transfer_rupees}')::numeric) as other_transfers from jsonb_array_elements(current_setting('test.report.transfer')::jsonb->'archives') a;
select pg_temp.check_reports((select sum((a#>>'{archive,financials,total_expenditure}')::numeric)=2000 and sum((a#>>'{archive,financials,feed_cost_transfer_rupees}')::numeric)=0 and sum((a#>>'{archive,financials,other_expense_transfer_rupees}')::numeric)=0 from jsonb_array_elements(current_setting('test.report.transfer')::jsonb->'archives') a),'Nursery costs counted once and signed allocations cancel');
select pg_temp.check_reports((select sum((a#>>'{archive,cycle,total_feed_kg}')::numeric)=100 from jsonb_array_elements(current_setting('test.report.transfer')::jsonb->'archives') a),'Nursery feed counted once');
reset role;
insert into public.farm_members(id,farm_id,user_id,role,can_view_financials,status) values('ed600000-0000-0000-0000-000000000001','ed200000-0000-0000-0000-000000000001','ed100000-0000-0000-0000-000000000003','WORKER',false,'ACTIVE');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values('ed600000-0000-0000-0000-000000000001',md5('report-pond-1')::uuid,'READ');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000003',true);
set local role authenticated;
select pg_temp.check_reports(jsonb_array_length(public.get_farmer_report_cycles()->'cycles')=1,'Assigned pond restriction');
select pg_temp.check_reports((select count(*)=0 from public.farmer_report_selections),'Selections private to their owner');
select pg_temp.check_reports(public.generate_farmer_cycle_report('ed200000-0000-0000-0000-000000000001',array[md5('report-cycle-1')::uuid])#>'{archives,0,archive,financials}'='null'::jsonb,'Financial restrictions preserved');
do $$ begin
 begin perform public.save_farmer_report_selection('ed200000-0000-0000-0000-000000000001','Take over',array[md5('report-cycle-1')::uuid],current_setting('test.report.saved')::uuid); raise exception 'FAILED ownership'; exception when insufficient_privilege then null; end;
end $$;
select public.delete_farmer_report_selection('ed200000-0000-0000-0000-000000000001',current_setting('test.report.saved')::uuid);
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
select pg_temp.check_reports((select count(*)=1 from public.farmer_report_selections),'Member cannot delete owner selection');
select public.delete_farmer_report_selection('ed200000-0000-0000-0000-000000000001',current_setting('test.report.saved')::uuid);
select pg_temp.check_reports((select count(*)=0 from public.farmer_report_selections),'Owner deletion');
select pg_temp.check_reports((select count(*)=102 from public.pond_crop_cycles where pond_id in(select id from public.ponds where farm_id='ed200000-0000-0000-0000-000000000001')),'Reports do not alter cycles');
reset role;
rollback;
