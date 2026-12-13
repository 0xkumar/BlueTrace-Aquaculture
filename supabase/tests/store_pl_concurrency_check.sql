\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','a7100000-0000-0000-0000-000000000001',false);
set role authenticated;
do $$ begin
  if (public.get_store_pl_balance('a7200000-0000-0000-0000-000000000001')-'remaining_cost')<>
    '{"purchased_pl":300,"bonus_pl":30,"total_pl":330}'::jsonb then
    raise exception 'FAILED: Concurrent PL removals did not preserve available stock';
  end if;
  if (select count(id) from public.store_pl_records where farm_id='a7200000-0000-0000-0000-000000000001' and removing)<>1 then
    raise exception 'FAILED: Concurrent PL removals saved more than one successful removal';
  end if;
end $$;
