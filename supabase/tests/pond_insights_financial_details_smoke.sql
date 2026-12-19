\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_financial(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('fd100000-0000-4000-8000-000000000001','+919700009921','{"full_name":"Insights owner"}'),
 ('fd100000-0000-4000-8000-000000000002','+919700009922','{"full_name":"Other owner"}'),
 ('fd100000-0000-4000-8000-000000000003','+919700009923','{"full_name":"Non financial staff"}');
insert into public.farms(id,name,owner_user_id) values
 ('fd200000-0000-4000-8000-000000000001','Insights costs','fd100000-0000-4000-8000-000000000001');
insert into public.farm_members(farm_id,user_id,role,can_view_financials) values
 ('fd200000-0000-4000-8000-000000000001','fd100000-0000-4000-8000-000000000003','MANAGER',false);
select set_config('request.jwt.claim.sub','fd100000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$ declare src uuid; dst uuid; crop uuid; f record; old record;
begin
 src:=public.create_pond_with_initial_costs(jsonb_build_object('farm_id','fd200000-0000-4000-8000-000000000001',
   'name','PL cost split source','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),100000,10000);
 dst:=public.create_pond_with_initial_costs(jsonb_build_object('farm_id','fd200000-0000-4000-8000-000000000001',
   'name','PL cost split recipient','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 select * into f from public.get_pond_insight_financials(src);
 perform pg_temp.check_financial(f.pl_cost=100000 and f.other_expenses=10000 and f.total_expenditure=110000,
   'Ready pond splits initial PL from transport');
 perform pg_temp.check_financial(f.valuation_count is null and f.valuation_price_per_kg is null and f.estimated_stock_value is null,
   'No crop has no invented valuation basis');
 perform public.save_other_expense_inputs(src,null,current_date,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Labour','amount',1500)));
 crop:=gen_random_uuid();
 perform public.start_pond_crop(src,crop,500000,current_date-25,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false,'Financial test');
 select * into f from public.get_pond_insight_financials(src);
 select * into old from public.get_pond_cycle_financials(src);
 perform pg_temp.check_financial(f.pl_cost=100000 and f.other_expenses=11500 and f.total_expenditure=111500,
   'Starting the first crop retains PL and preparation expenses once');
 perform pg_temp.check_financial(f.feed_cost=old.feed_cost and f.application_cost=old.application_cost and
   f.pl_cost+f.other_expenses=old.other_expenses and f.total_expenditure=old.total_expenditure,
   'New cost breakdown reconciles with the existing financial ledger');
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 select * into f from public.get_pond_insight_financials(src);
 perform pg_temp.check_financial(f.pl_cost=80000 and f.other_expenses=9200 and f.total_expenditure=89200,
   'Source subtracts transferred PL, transport and other costs');
 select * into f from public.get_pond_insight_financials(dst);
 perform pg_temp.check_financial(f.pl_cost=20000 and f.other_expenses=2300 and f.total_expenditure=22300,
   'Recipient receives its PL and remaining expense allocation');
 perform pg_temp.check_financial(f.feed_cost+f.application_cost+f.pl_cost+f.other_expenses=f.total_expenditure,
   'Visible rows add up to Total costs');
end $$;
select set_config('test.insights_source',(select id::text from public.ponds where name='PL cost split source'),true);
select set_config('request.jwt.claim.sub','fd100000-0000-4000-8000-000000000002',true);
do $$ begin
 begin perform public.get_pond_insight_financials(current_setting('test.insights_source')::uuid);
 raise exception 'FAILED: foreign owner financial access'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','fd100000-0000-4000-8000-000000000003',true);
do $$ begin
 begin perform public.get_pond_insight_financials(current_setting('test.insights_source')::uuid);
 raise exception 'FAILED: staff financial access'; exception when insufficient_privilege then null; end;
 begin perform public.pond_stock_valuation_details(gen_random_uuid());
 raise exception 'FAILED: direct internal helper access'; exception when insufficient_privilege then null; end;
end $$;
set local role anon;
do $$ begin
 begin perform public.get_pond_insight_financials(gen_random_uuid());
 raise exception 'FAILED: anonymous financial access'; exception when insufficient_privilege then null; end;
end $$;
rollback;
