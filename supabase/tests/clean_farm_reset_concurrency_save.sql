\set ON_ERROR_STOP on
begin;
set local lock_timeout='8s';
select set_config('request.jwt.claim.sub','ad120000-0000-0000-0000-000000000001',true);
set local role authenticated;
-- Direct report validators lock a pond before their provenance trigger runs.
select id from public.ponds where id='ad320000-0000-0000-0000-000000000001' for share;
select pg_advisory_xact_lock(845321,1);
select pg_sleep(2);
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by)
 values('ad420000-0000-0000-0000-000000000001','ad320000-0000-0000-0000-000000000001',current_date,5,10,auth.uid());
commit;
