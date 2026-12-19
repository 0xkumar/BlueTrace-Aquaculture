\set ON_ERROR_STOP on
begin;
create function pg_temp.check_clean_upgrade(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select pg_temp.check_clean_upgrade((select not platform_managed from public.feed_products where brand='Upgrade Store brand'),'Existing provable Store definitions gain farm provenance');
select set_config('request.jwt.claim.sub','ad110000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.reset_farm_data_cleanly('ad610000-0000-0000-0000-000000000001','ad210000-0000-0000-0000-000000000001','Upgrade reset farm');
reset role;
select pg_temp.check_clean_upgrade(not exists(select 1 from public.audit_logs where entity_id='ad410000-0000-0000-0000-000000000001'),'Report deleted before migration loses its old snapshot on reset');
select pg_temp.check_clean_upgrade(not exists(select 1 from public.feed_products where brand='Upgrade Store brand'),'Existing Store-created custom feed is removed');
select pg_temp.check_clean_upgrade(exists(select 1 from public.feed_products where id='ad710000-0000-0000-0000-000000000001' and platform_managed),'Existing platform catalog stays intact');
commit;
