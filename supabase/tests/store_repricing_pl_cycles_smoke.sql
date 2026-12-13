\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_pl_reprice(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a4e10000-0000-0000-0000-000000000001','+919700007881','{"full_name":"PL replay owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('a4e20000-0000-0000-0000-000000000001','PL replay farm','a4e10000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a4e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a4e30000-0000-0000-0000-000000000001',
 'farm_id','a4e20000-0000-0000-0000-000000000001','name','PL replay pond','species','VANNAMEI',
 'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record('a4e50000-0000-0000-0000-000000000001','a4e20000-0000-0000-0000-000000000001',
 current_date,false,1000,0,1,1000,0);
select public.start_pond_cycle('a4e30000-0000-0000-0000-000000000001','a4e40000-0000-0000-0000-000000000001',
 600,current_date,date_trunc('month',current_date)::date,2,'Replay hatchery','VANNAMEI',null,true);
select public.save_store_pl_record('a4e50000-0000-0000-0000-000000000002','a4e20000-0000-0000-0000-000000000001',
 current_date,false,600,0,3,1800,0);
select public.edit_running_pond_cycle('a4e30000-0000-0000-0000-000000000001','a4e40000-0000-0000-0000-000000000001',
 'a4e60000-0000-0000-0000-000000000001',800,current_date,date_trunc('month',current_date)::date,2,'Replay hatchery','VANNAMEI',null);
select public.edit_running_pond_cycle('a4e30000-0000-0000-0000-000000000001','a4e40000-0000-0000-0000-000000000001',
 'a4e60000-0000-0000-0000-000000000002',400,current_date,date_trunc('month',current_date)::date,2,'Replay hatchery','VANNAMEI',null);
select public.remove_store_pl_record('a4e50000-0000-0000-0000-000000000003','a4e20000-0000-0000-0000-000000000001',current_date,300,2,600);
-- Original: crop600*1 + additional200*2.2 - return400*1.3 =520.
select pg_temp.check_pl_reprice((select total_expenditure=520 from public.get_pond_cycle_financials('a4e30000-0000-0000-0000-000000000001')),
 'Initial cycle costs include mixed-price increase and source-valued return');
select public.edit_store_pl_record('a4e70000-0000-0000-0000-000000000001','a4e20000-0000-0000-0000-000000000001',
 'a4e50000-0000-0000-0000-000000000001',current_date,1000,0,2,2000,0,0);
-- Revised pool400*2+600*3=2600/1000=2.6. Increase200=520.
-- Crop1200+520=1720/800=2.15. Return400=860, cropnet860.
select pg_temp.check_pl_reprice((select amount=1200 from public.manual_expenses where id='a4e40000-0000-0000-0000-000000000001'),
 'Original stocking expense reprices');
reset role;
select pg_temp.check_pl_reprice((select cost_delta=520 from public.pond_cycle_edit_requests where id='a4e60000-0000-0000-0000-000000000001'),
 'Cycle increase uses corrected weighted pool');
select pg_temp.check_pl_reprice((select cost_delta=-860 from public.pond_cycle_edit_requests where id='a4e60000-0000-0000-0000-000000000002'),
 'Cycle return uses revised crop carrying cost');
select pg_temp.check_pl_reprice((select total_pl_price=860 from public.store_pl_records where id='a4e60000-0000-0000-0000-000000000002'),
 'Return ledger value matches its corrected carrying cost');
set local role authenticated;
select pg_temp.check_pl_reprice((select total_expenditure=860 from public.get_pond_cycle_financials('a4e30000-0000-0000-0000-000000000001')),
 'Cycle expenditure and profit use revised signed expenses');
reset role;
select pg_temp.check_pl_reprice((select sum(cost_delta)=2205 and sum(quantity_delta)=900 from public.store_pl_cost_movements
 where farm_id='a4e20000-0000-0000-0000-000000000001'),'Pool conserves revised values through cycle return and later manual removal');
select pg_temp.check_pl_reprice((select cost_delta=-735 from public.store_pl_cost_movements where store_pl_record_id='a4e50000-0000-0000-0000-000000000003'),
 'Subsequent manual removal uses revised weighted value including returned crop stock');
set local role authenticated;
select public.edit_running_pond_cycle('a4e30000-0000-0000-0000-000000000001','a4e40000-0000-0000-0000-000000000001',
 'a4e60000-0000-0000-0000-000000000003',300,current_date,date_trunc('month',current_date)::date,2,'Replay hatchery','VANNAMEI',null);
select pg_temp.check_pl_reprice((select amount=-215 from public.manual_expenses where id='a4e60000-0000-0000-0000-000000000003'),
 'A new crop correction uses repriced historical operational metadata');
select public.edit_store_pl_record('a4e70000-0000-0000-0000-000000000002','a4e20000-0000-0000-0000-000000000001',
 'a4e50000-0000-0000-0000-000000000001',current_date,1000,0,0,0,0,1);
select pg_temp.check_pl_reprice((select total_expenditure=135 from public.get_pond_cycle_financials('a4e30000-0000-0000-0000-000000000001')),
 'Repeated repricing replays later crop returns without stale values');
select pg_temp.check_pl_reprice((select total_stocked_pl=300 from public.ponds where id='a4e30000-0000-0000-0000-000000000001'),
 'Repricing does not alter corrected crop quantities');
do $$ begin
 begin update public.manual_expenses set amount=1 where store_pl_record_id='a4e40000-0000-0000-0000-000000000001';
 exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check_pl_reprice((select amount=0 from public.manual_expenses
 where store_pl_record_id='a4e40000-0000-0000-0000-000000000001'),'Direct client updates cannot change protected PL expenses');
rollback;
