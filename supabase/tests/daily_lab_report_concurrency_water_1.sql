\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
select set_config('request.jwt.claim.sub','f1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.pond_water_reports(id,pond_id,report_date,ph,salinity,carbonates,bicarbonates,total_alkalinity,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,notes,entered_by)
 values('f1500000-0000-0000-0000-000000000001','f1300000-0000-0000-0000-000000000001',current_date,8,15,10,120,130,40,80,429.32,20,200,0.1,0.0123,0.2,'',auth.uid());
select pg_sleep(1);
commit;
