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
insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,entered_by)
 values('a1300000-0000-0000-0000-000000000001',current_date,0,0,auth.uid()),
 ('a1300000-0000-0000-0000-000000000001',current_date,.1,.2,auth.uid());
select pg_temp.check_it((select count(*)=2 and min(total_vibrio_count)=0 and max(total_vibrio_count)=.3 and bool_and(total_bacteria_count is null and notes='') from public.pond_vibrio_reports),'Generated sums retain zeros and decimals without an invented plate count');
insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,total_bacteria_count,notes,entered_by)
 values('a1300000-0000-0000-0000-000000000001',current_date,20,5,100,'Earlier lab note',auth.uid());
select pg_temp.check_it((select total_vibrio_count=25 and total_bacteria_count=100 and notes='Earlier lab note' from public.pond_vibrio_reports where notes<>'') ,'Older clients keep independent plate counts and notes');
do $$ begin
 begin insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,entered_by) values('a1300000-0000-0000-0000-000000000001',current_date,-1,1,auth.uid()); raise exception 'FAILED: negative count saved'; exception when check_violation then null;end;
 begin insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,entered_by) values('a1300000-0000-0000-0000-000000000001',current_date,1,null,auth.uid()); raise exception 'FAILED: missing count saved'; exception when not_null_violation then null;end;
end $$;
select set_config('request.jwt.claim.sub','a1100000-0000-0000-0000-000000000002',true);
do $$ begin begin
 insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,entered_by) values('a1300000-0000-0000-0000-000000000001',current_date,1,2,auth.uid());
 raise exception 'FAILED: other farmer saved a report'; exception when insufficient_privilege then null;end;end $$;
rollback;
