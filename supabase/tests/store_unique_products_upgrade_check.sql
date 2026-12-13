\set ON_ERROR_STOP on
begin;
create function pg_temp.check_it(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select pg_temp.check_it((select count(*)=4 and count(distinct public.store_product_name_key(name))=4
 from public.inventory_products where farm_id='ca200000-0000-0000-0000-000000000001'),'all old products have unique names');
select pg_temp.check_it(exists(select 1 from public.inventory_products where farm_id='ca200000-0000-0000-0000-000000000001'
 and name='XYZ' and category='Probiotics' and package_weight=0.5),'first definition retained');
select pg_temp.check_it(exists(select 1 from public.inventory_products where farm_id='ca200000-0000-0000-0000-000000000001'
 and name='XYZ (2)' and category='Minerals' and package_weight=1),'other category renamed');
select pg_temp.check_it(exists(select 1 from public.inventory_products where farm_id='ca200000-0000-0000-0000-000000000001'
 and brand='Avanti' and feed_code='1 (2)' and package_weight=20),'Feed variant has distinct code');
select pg_temp.check_it((select count(*)=4 and sum(quantity)=105 and sum(total_cost)=3950
 from public.inventory_receipts where id::text like 'ca500000%'),'receipt quantities and costs preserved');
select pg_temp.check_it((select value from public.unique_store_upgrade_snapshot)=jsonb_build_object(
 'receipts',(select jsonb_agg(to_jsonb(r) order by id) from public.inventory_receipts r),
 'allocations',(select jsonb_agg(to_jsonb(a) order by id) from public.inventory_allocations a),
 'usage',(select jsonb_agg(to_jsonb(u) order by id) from public.inventory_usage u),
 'feed_entries',(select jsonb_agg(to_jsonb(e) order by id) from public.pond_feed_entries e)),'all receipt, usage, allocation and pond Feed records unchanged');
rollback;
