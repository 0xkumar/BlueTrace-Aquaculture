\set ON_ERROR_STOP on
begin;
create function pg_temp.check_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
-- A denial must have the expected SQLSTATE; syntax errors cannot pass a test.
create function pg_temp.denied(statement text,expected text default '42501') returns void
language plpgsql security invoker as $$
begin
  begin execute statement;
  exception when others then
    if sqlstate=expected then return; end if;
    raise exception 'Wrong denial (%): % for %',sqlstate,sqlerrm,statement;
  end;
  raise exception 'Unexpectedly allowed: %',statement;
end $$;
insert into auth.users(id,phone,phone_confirmed_at,raw_user_meta_data) values
 ('a1000000-0000-0000-0000-000000000001','919000000001',now(),'{"full_name":"Owner A"}'),
 ('a1000000-0000-0000-0000-000000000002','919000000002',now(),'{"full_name":"Owner B"}'),
 ('a1000000-0000-0000-0000-000000000003','919000000003',now(),'{"full_name":"Assigned manager"}');
insert into public.farms(id,owner_user_id,name) values
 ('a2000000-0000-0000-0000-000000000001','a1000000-0000-0000-0000-000000000001','Farm A'),
 ('a2000000-0000-0000-0000-000000000002','a1000000-0000-0000-0000-000000000002','Farm B');
insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by,boundary_geojson) values
 ('a4000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001','Pond 1','VANNAMEI',current_date-20,10000,'a1000000-0000-0000-0000-000000000001','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'),
 ('a4000000-0000-0000-0000-000000000002','a2000000-0000-0000-0000-000000000001','Pond 2','VANNAMEI',current_date-20,10000,'a1000000-0000-0000-0000-000000000001','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'),
 ('a4000000-0000-0000-0000-000000000003','a2000000-0000-0000-0000-000000000002','Pond 3','VANNAMEI',current_date-20,10000,'a1000000-0000-0000-0000-000000000002','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}');
insert into public.feed_products(id,brand,product_name) values
 ('a3000000-0000-0000-0000-000000000001','Test','Grower');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values
 ('a3000000-0000-0000-0000-000000000001',50,current_date-30,'a1000000-0000-0000-0000-000000000001');
insert into public.farm_members(id,farm_id,user_id,role,can_view_financials,status) values
 ('a5000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001','a1000000-0000-0000-0000-000000000003','MANAGER',true,'ACTIVE');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('a5000000-0000-0000-0000-000000000001','a4000000-0000-0000-0000-000000000001','WRITE');
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.check_true((select count(*)=2 from public.ponds),'Owner A sees only their ponds');
select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date,1,'a3000000-0000-0000-0000-000000000001',10);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('a4000000-0000-0000-0000-000000000001',current_date,50,auth.uid());
select pg_temp.check_true((select count(*)=1 from public.pond_feed_entries),'Owner can read their recorded feed');
select pg_temp.denied($$update public.ponds set farm_id='a2000000-0000-0000-0000-000000000002' where id='a4000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$update public.farms set owner_user_id='a1000000-0000-0000-0000-000000000002' where id='a2000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$update public.ponds set purchased_pl=90000 where id='a4000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$update public.ponds set status='CLOSED' where id='a4000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$update public.count_samples set pond_id='a4000000-0000-0000-0000-000000000002'$$);
select pg_temp.denied($$insert into public.farm_member_pond_access values('a5000000-0000-0000-0000-000000000001','a4000000-0000-0000-0000-000000000003','WRITE')$$,'23514');
select pg_temp.denied($$update public.farms set timezone='Mars/Invalid' where id='a2000000-0000-0000-0000-000000000001'$$,'22023');
select pg_temp.denied($$select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date-21,1,'a3000000-0000-0000-0000-000000000001',1)$$,'22023');
select pg_temp.denied($$select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date,2,'a3000000-0000-0000-0000-000000000001','NaN')$$,'22023');
insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,entered_by)
 values('a4000000-0000-0000-0000-000000000001',current_date-1,'08:00',true,auth.uid());
select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date-1,1,'a3000000-0000-0000-0000-000000000001',10);
select pg_temp.check_true((select not fasting from public.pond_feed_day_details),'Adding feed clears fasting');
select pg_temp.denied($$insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('a4000000-0000-0000-0000-000000000001',current_date-1,'NaN',auth.uid())$$,'23514');
select pg_temp.denied($$update public.count_samples set entered_by='a1000000-0000-0000-0000-000000000002'
 where pond_id='a4000000-0000-0000-0000-000000000001'$$);
-- Mirror PostgREST's full-column upsert, including its conflict columns.
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('a4000000-0000-0000-0000-000000000001',current_date,55,auth.uid())
 on conflict(pond_id,sample_date) do update set pond_id=excluded.pond_id,
 sample_date=excluded.sample_date,count_value=excluded.count_value,entered_by=excluded.entered_by;
insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,entered_by)
 values('a4000000-0000-0000-0000-000000000001',current_date-1,'09:00',false,auth.uid())
 on conflict(pond_id,feed_date) do update set pond_id=excluded.pond_id,
 feed_date=excluded.feed_date,feeding_time=excluded.feeding_time,fasting=excluded.fasting,entered_by=excluded.entered_by;
select public.save_daily_feed_record('a4000000-0000-0000-0000-000000000002',current_date,
 'a3000000-0000-0000-0000-000000000001',array[1,2,3,4],12,'08:00',false,'Daily record');
select pg_temp.check_true((select sum(quantity_kg)=12 from public.pond_feed_entries where pond_id='a4000000-0000-0000-0000-000000000002'),'Atomic daily record saves feed total');
select pg_temp.denied($$select public.save_daily_feed_record('a4000000-0000-0000-0000-000000000002',current_date,
 'a3000000-0000-0000-0000-000000000001',array[1,2,3,4],20,null,false,'Invalid time')$$,'22023');
select pg_temp.check_true((select sum(quantity_kg)=12 from public.pond_feed_entries where pond_id='a4000000-0000-0000-0000-000000000002'),'Failed details cannot partly change feed');
select public.recalculate_pond_metrics('a4000000-0000-0000-0000-000000000001');
select pg_temp.check_true((select estimated_biomass_kg>0 from public.get_pond_operational_metrics('a4000000-0000-0000-0000-000000000001')),'Owner recalculation succeeds');
select public.delete_feed('a4000000-0000-0000-0000-000000000001',current_date,1);
select public.delete_feed('a4000000-0000-0000-0000-000000000001',current_date-1,1);
select pg_temp.check_true((select estimated_biomass_kg is null from public.get_pond_operational_metrics('a4000000-0000-0000-0000-000000000001')),'Deleting last feed clears stale biomass');
select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date,1,'a3000000-0000-0000-0000-000000000001',10);
select pg_temp.denied($$select public.correct_pond_stocking(
 (select id from public.pond_seed_stockings where pond_id='a4000000-0000-0000-0000-000000000001'),10000,0,current_date)$$,'22023');
select public.close_pond_cycle('a4000000-0000-0000-0000-000000000002');
select pg_temp.denied($$select public.delete_feed('a4000000-0000-0000-0000-000000000002',current_date,1)$$,'22023');
select pg_temp.denied($$select public.correct_pond_stocking(
 (select id from public.pond_seed_stockings where pond_id='a4000000-0000-0000-0000-000000000002'),10000,0,current_date-20)$$,'22023');
select public.create_farm_invitation('a2000000-0000-0000-0000-000000000001','+919000000003','MANAGER',array['a4000000-0000-0000-0000-000000000002'::uuid],'READ',true,false);
reset role;
update public.farm_invitations set invite_code='audit-specific';
set local role authenticated;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000002',true);
select pg_temp.check_true((select count(*)=1 from public.ponds),'Owner B sees only their pond');
update public.profiles set mobile='+919000000003' where id=auth.uid();
select pg_temp.denied($$select public.claim_farm_invitation('audit-specific')$$);
select pg_temp.check_true((select count(*)=0 from public.pond_feed_entries where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_feed_entries read denied');
select pg_temp.check_true((select count(*)=0 from public.count_samples where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner count_samples read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_application_entries where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_application_entries read denied');
select pg_temp.check_true((select count(*)=0 from public.manual_expenses where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner manual_expenses read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_metric_snapshots where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_metric_snapshots read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_crop_cycles where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_crop_cycles read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_seed_stockings where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_seed_stockings read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_growth_observations where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_growth_observations read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_feed_day_details where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_feed_day_details read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_tray_checks where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_tray_checks read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_water_reports where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_water_reports read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_vibrio_reports where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_vibrio_reports read denied');
select pg_temp.check_true((select count(*)=0 from public.pond_harvest_records where pond_id='a4000000-0000-0000-0000-000000000001'),'Cross-owner pond_harvest_records read denied');
select pg_temp.denied($$select public.get_pond_financials('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.get_pond_operational_metrics('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date,1,'a3000000-0000-0000-0000-000000000001',100)$$);
select pg_temp.denied($$select public.recalculate_pond_metrics('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.save_daily_feed_record('a4000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0],0,'08:00',true,'')$$);
select pg_temp.denied($$select public.delete_feed('a4000000-0000-0000-0000-000000000001',current_date,1)$$);
select pg_temp.denied($$select public.close_pond_cycle('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.start_quick_cycle('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$insert into public.count_samples(pond_id,sample_date,count_value,entered_by) values('a4000000-0000-0000-0000-000000000001',current_date,99,auth.uid())$$);
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000003',true);
select pg_temp.check_true((select count(*)=1 from public.ponds),'Manager sees only assigned pond');
select public.get_pond_financials('a4000000-0000-0000-0000-000000000001');
select pg_temp.denied($$select public.get_pond_financials('a4000000-0000-0000-0000-000000000002')$$);
select public.claim_farm_invitation('audit-specific');
select pg_temp.check_true(not public.can_access_pond('a4000000-0000-0000-0000-000000000001'),'Reinvitation removes stale pond grants');
select pg_temp.check_true(public.can_access_pond('a4000000-0000-0000-0000-000000000002'),'Reinvitation grants requested pond');
select pg_temp.check_true(not public.can_write_pond('a4000000-0000-0000-0000-000000000002'),'READ invitation cannot write');
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
select public.create_farm_invitation('a2000000-0000-0000-0000-000000000001','+919000000003','MANAGER','{}','READ',false,false);
reset role;
update public.farm_invitations set invite_code='audit-all' where status='PENDING';
set local role authenticated;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000003',true);
select public.claim_farm_invitation('audit-all');
select pg_temp.check_true((select count(*)=2 from public.ponds),'All-pond READ invitation sees farm ponds');
select pg_temp.check_true(not public.can_write_pond('a4000000-0000-0000-0000-000000000001'),'All-pond READ invitation cannot become WRITE');
reset role;
update public.farm_members set status='REMOVED';
set local role authenticated;
select pg_temp.check_true((select count(*)=0 from public.ponds),'Removed manager loses access');
reset role;
update public.profiles set status='SUSPENDED' where id='a1000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
select pg_temp.check_true((select count(*)=0 from public.ponds),'Suspended owner cannot read ponds');
select pg_temp.denied($$select public.record_feed('a4000000-0000-0000-0000-000000000001',current_date,1,'a3000000-0000-0000-0000-000000000001',5)$$);
reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
select pg_temp.denied($$select public.get_pond_financials('a4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.claim_farm_invitation('audit-all')$$);
reset role;
select pg_temp.check_true(not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prosecdef and has_function_privilege('anon',p.oid,'EXECUTE')),'No anonymous privileged RPC execution');
rollback;
