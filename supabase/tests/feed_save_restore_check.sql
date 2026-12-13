do $$
begin
  if to_regprocedure(
    'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)'
  ) is null then
    raise exception 'The current feed save RPC was not restored';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)',
    'EXECUTE'
  ) then
    raise exception 'Authenticated users cannot execute the restored feed RPC';
  end if;
  if has_function_privilege(
    'anon',
    'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)',
    'EXECUTE'
  ) then
    raise exception 'Anonymous users must not execute the restored feed RPC';
  end if;
  if not exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'save_daily_feed_record'
      and p.oid = to_regprocedure(
        'public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time,boolean,text)'
      ) and p.proargnames[2] = 'p_feed_date'
  ) then
    raise exception 'The restored RPC must accept p_feed_date by name';
  end if;
end $$;
