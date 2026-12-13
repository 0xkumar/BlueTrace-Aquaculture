\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
select set_config('request.jwt.claim.sub','f1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,notes,entered_by)
 values('af510000-0000-0000-0000-000000000002','f1300000-0000-0000-0000-000000000001',current_date,20,5,'',auth.uid());
select pg_sleep(1);
commit;
