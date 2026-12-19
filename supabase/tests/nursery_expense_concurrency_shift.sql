\set ON_ERROR_STOP on
begin;
set local lock_timeout='10s';
select set_config('request.jwt.claim.sub','de010000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.shift_nursery_crop_with_measurements('de050000-0000-0000-0000-000000000002',
 'de030000-0000-0000-0000-000000000002','de030000-0000-0000-0000-000000000003',50000,current_date,125,2.5,'g');
commit;
