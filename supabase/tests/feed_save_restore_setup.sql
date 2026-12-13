-- Reproduce a live project where the later pond-cost alias exists, but the
-- eight-argument feed RPC it calls was never installed.
drop function public.save_daily_feed_record(
  uuid,date,uuid,numeric[],numeric,time,boolean,text
);
do $$
begin
  if to_regprocedure(
    'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)'
  ) is not null then
    raise exception 'The missing-feed-RPC setup did not remove the function';
  end if;
end $$;
