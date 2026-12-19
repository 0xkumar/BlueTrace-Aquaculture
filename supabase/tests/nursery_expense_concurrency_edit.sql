\set ON_ERROR_STOP on
begin;
set local lock_timeout='10s';
select set_config('request.jwt.claim.sub','de010000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.save_other_expense_inputs('de030000-0000-0000-0000-000000000001','de040000-0000-0000-0000-000000000001',current_date,
 jsonb_build_array(jsonb_build_object('id','de060000-0000-0000-0000-000000000001','type','Electricity','amount',200,
 'revision',(select updated_at from public.manual_expenses where id='de060000-0000-0000-0000-000000000001'))));
select pg_sleep(1);
commit;
