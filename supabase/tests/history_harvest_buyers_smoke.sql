\set ON_ERROR_STOP on
begin;
create function pg_temp.check_buyer(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values ('e8100000-0000-0000-0000-000000000001','+919810000001','{"user_type":"BUYER","full_name":"History buyer"}');
insert into public.buyer_profiles(id,user_id,company_name,mobile,verification_status) values ('e8200000-0000-0000-0000-000000000001','e8100000-0000-0000-0000-000000000001','Recorded Seafood Buyer','+919810000001','VERIFIED');
insert into public.buyer_deals(id,pond_id,farmer_user_id,buyer_id,species,payment_type,status) values ('e8300000-0000-0000-0000-000000000001','af300000-0000-0000-0000-000000000001','af100000-0000-0000-0000-000000000001','e8200000-0000-0000-0000-000000000001','VANNAMEI','SPOT','COMPLETED');
update public.harvests set deal_id='e8300000-0000-0000-0000-000000000001' where id='af700000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');
 perform pg_temp.check_buyer(exists(select 1 from jsonb_array_elements(h->'harvests') x where x->>'source'='DEAL_FINALIZATION' and x->>'buyer_name'='Recorded Seafood Buyer'),'Owner sees the actual deal buyer');
 perform pg_temp.check_buyer((h->'financials'->>'realized_harvest_revenue_rupees')::numeric=200,'Buyer enrichment does not count overlapping revenue twice');
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');
 perform pg_temp.check_buyer(not exists(select 1 from jsonb_array_elements(h->'harvests') x where x ? 'buyer_name' or x ? 'total_price' or x ? 'price_per_kg'),'Read-only member receives no buyer or financial details');
end $$;
rollback;
