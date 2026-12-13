\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$ begin if v is distinct from true then raise exception 'FAILED: %',label;end if;end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1100000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Inline owner"}'),
 ('a1100000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values('a1200000-0000-0000-0000-000000000001','Inline farm','a1100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1300000-0000-0000-0000-000000000001','farm_id','a1200000-0000-0000-0000-000000000001','name','Inline pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
do $$ begin
 if to_regprocedure('public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric)') is not null then
  perform public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI',0);
 else
  perform public.create_pond_cycle('a1300000-0000-0000-0000-000000000001','a1400000-0000-0000-0000-000000000001',10000,current_date-30,date_trunc('month',current_date-30)::date,4,'Test','VANNAMEI');
 end if;
end $$;
reset role;
-- Model an existing unmapped pond; the new UI does not collect a made-up area.
alter table public.ponds disable trigger ponds_validate_boundary;
insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by)
 values('a1300000-0000-0000-0000-000000000002','a1200000-0000-0000-0000-000000000001','Legacy unmapped water pond','VANNAMEI',current_date-30,10000,'a1100000-0000-0000-0000-000000000001');
alter table public.ponds enable trigger ponds_validate_boundary;
set local role authenticated;
create function pg_temp.add_panel(p_carbonates numeric default 10,p_ph numeric default 8,p_day date default current_date,p_alkalinity numeric default 130,p_pond uuid default 'a1300000-0000-0000-0000-000000000002') returns uuid
language plpgsql security invoker as $$ declare saved uuid; begin
 insert into public.pond_water_reports(pond_id,report_date,ph,salinity,carbonates,bicarbonates,total_alkalinity,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,entered_by)
 values(p_pond,p_day,p_ph,15,p_carbonates,120,p_alkalinity,40,80,429.32,20,200,.1,.0123,.2,auth.uid()) returning id into saved;
 return saved;
end $$;
select pg_temp.add_panel();
select pg_temp.add_panel(45.5,6.8,current_date,150);
select pg_temp.check_it((select count(*)=2 and min(carbonates)=10 and max(total_alkalinity)=150 from public.pond_water_reports),'Manual pH/carbonates and alkalinity override persist');
select pg_temp.check_it((select bool_and(ionised_ammonia is null and pond_area_acres is null and water_depth_feet is null and days_of_culture>=0 and total_hardness=429.32) from public.pond_water_reports),'No invented area, depth or ionised ammonia; DOC and hardness retained');
do $$ begin
 begin perform pg_temp.add_panel(-1); raise exception 'FAILED: negative carbonates saved'; exception when check_violation then null;end;
 begin perform pg_temp.add_panel('NaN'::numeric); raise exception 'FAILED: non-finite carbonates saved'; exception when check_violation then null;end;
 begin perform pg_temp.add_panel(10,15); raise exception 'FAILED: invalid pH saved'; exception when check_violation then null;end;
 begin perform pg_temp.add_panel(10,8,(now() at time zone 'Asia/Kolkata')::date+1); raise exception 'FAILED: future report saved'; exception when raise_exception then if sqlerrm like 'FAILED:%' then raise;end if;end;
 begin perform pg_temp.add_panel(10,8,current_date-31); raise exception 'FAILED: previous-crop report saved'; exception when others then if sqlerrm like 'FAILED:%' then raise;end if;end;
 begin perform pg_temp.add_panel(null,8,current_date,130,'a1300000-0000-0000-0000-000000000001'); raise exception 'FAILED: incomplete new panel saved'; exception when check_violation then null;end;
end $$;
select pg_temp.add_panel(0,7,current_date,120,'a1300000-0000-0000-0000-000000000001');
select pg_temp.check_it((select pond_area_acres>0 and carbonates=0 from public.pond_water_reports where pond_id='a1300000-0000-0000-0000-000000000001'),'Mapped area still comes from pond boundary and measured zero is retained');
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin perform pg_temp.add_panel(); raise exception 'FAILED: another farmer saved a report'; exception when insufficient_privilege then null;end;end $$;
select pg_temp.check_it((select count(*)=0 from public.pond_water_reports),'Other farmer cannot read water reports');
rollback;
