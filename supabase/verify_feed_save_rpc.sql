-- Read-only verification for Supabase SQL Editor after applying
-- 202610040001_restore_daily_feed_save_rpc.sql. Every readiness column
-- should return true. This query reads schema metadata only.
with target as (
  select to_regprocedure(
    'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)'
  ) as fn
)
select
  fn is not null as current_feed_save_function_exists,
  coalesce((
    select p.proargnames[2] = 'p_feed_date'
    from pg_proc p where p.oid = fn
  ), false) as date_argument_matches_app,
  coalesce(has_function_privilege('authenticated', fn, 'EXECUTE'), false)
    as authenticated_can_execute,
  not coalesce(has_function_privilege('anon', fn, 'EXECUTE'), false)
    as anonymous_cannot_execute,
  to_regprocedure(
    'public.record_daily_feed(uuid,date,uuid,numeric[],numeric)'
  ) is not null as feed_records_prerequisite_exists,
  to_regclass('public.pond_feed_day_details') is not null
    as feed_details_prerequisite_exists
from target;
