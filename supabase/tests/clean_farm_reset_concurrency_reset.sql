\set ON_ERROR_STOP on
begin;
set local lock_timeout='8s';
select set_config('request.jwt.claim.sub','ad120000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.reset_farm_data_cleanly('ad620000-0000-0000-0000-000000000001','ad220000-0000-0000-0000-000000000001','Concurrent reset farm');
commit;
