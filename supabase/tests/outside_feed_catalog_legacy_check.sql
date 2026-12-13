\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
select set_config('request.jwt.claim.sub','a2100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 begin
  perform public.save_pond_record_entries('a2300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
   'id','a2700000-0000-0000-0000-000000000002','date',current_date,'session',2,
   'name','Repair catalog Grower','quantity',5,'feed_product_id','a2500000-0000-0000-0000-000000000001'
  )));
  raise exception 'FAILED: Expected the exact legacy outside-catalog rejection';
 exception when sqlstate '22023' then
  if sqlerrm<>'Choose a Store product or type an outside product name' then raise; end if;
 end;
 if exists(select 1 from public.pond_feed_entries where id='a2700000-0000-0000-0000-000000000002') then
  raise exception 'FAILED: Legacy rejection wrote a partial feed';
 end if;
 if (select sum(remaining) from public.inventory_receipts where id in ('a2600000-0000-0000-0000-000000000001','a2600000-0000-0000-0000-000000000002'))<>40 then
  raise exception 'FAILED: Legacy rejection changed existing Store stock';
 end if;
end $$;
rollback;
