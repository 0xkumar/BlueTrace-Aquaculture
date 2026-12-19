\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
do $$ declare expected jsonb; c uuid:='ac040000-0000-0000-0000-000000000002'; p uuid:='ac030000-0000-0000-0000-000000000002'; begin
 select payload into strict expected from public.nursery_calculation_upgrade_fixture;
 if (select to_jsonb(u)-'source_key' from public.inventory_usage u where pond_id=p) is distinct from expected->'usage'
 or (select to_jsonb(r) from public.inventory_receipts r where id='ac050000-0000-0000-0000-000000000002') is distinct from expected->'receipt'
 or (select jsonb_agg(to_jsonb(a) order by a.id) from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id where u.pond_id=p) is distinct from expected->'allocation'
 or (select to_jsonb(e)-'crop_id' from public.pond_feed_entries e where id='ac060000-0000-0000-0000-000000000002') is distinct from expected->'feed'
 or (select to_jsonb(e)-'crop_id' from public.count_samples e where id='ac070000-0000-0000-0000-000000000002') is distinct from expected->'sample' then
  raise exception 'FAIL upgrade changed stored stock, FIFO allocations, prices, observations or feed instead of metadata';
 end if;
 if (select crop_id from public.pond_feed_entries where id='ac060000-0000-0000-0000-000000000002') is distinct from c
 or (select crop_id from public.count_samples where id='ac070000-0000-0000-0000-000000000002') is distinct from c
 or not exists(select 1 from public.pond_cycle_record_links where source_table='pond_feed_day_details' and crop_id=c and record_id=p||':'||c||':'||current_date)
 or not exists(select 1 from public.inventory_usage where pond_id=p and source_key='feed:'||p||':'||c||':'||current_date||':'||product_id) then
  raise exception 'FAIL upgrade lost canonical crop identity';
 end if;
end $$;
rollback;
