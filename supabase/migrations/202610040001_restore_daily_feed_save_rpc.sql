-- The pond setup cost migration added aliases for older APKs, but those
-- aliases call the eight-argument RPC introduced by pond_access_hardening.
-- Restore that RPC for projects where setup costs were applied manually
-- without the earlier hardening migration. This is safe to rerun.
create or replace function public.save_daily_feed_record(
  p_pond_id uuid,
  p_feed_date date,
  p_feed_product_id uuid,
  p_sessions numeric[],
  p_total numeric,
  p_feeding_time time,
  p_fasting boolean,
  p_notes text
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_stocking_date date;
  v_today date;
  v_status text;
  v_total_stocked_pl bigint;
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select p.stocking_date, p.status::text, p.total_stocked_pl,
         (now() at time zone f.timezone)::date
    into v_stocking_date, v_status, v_total_stocked_pl, v_today
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = p_pond_id
    for update of p;
  if v_status is distinct from 'ACTIVE' or v_stocking_date is null
      or coalesce(v_total_stocked_pl, 0) <= 0 or p_feed_date is null
      or p_feed_date < v_stocking_date or p_feed_date > v_today then
    raise exception 'Choose a feeding date during the active cycle'
      using errcode = '22023';
  end if;
  if p_feeding_time is null or p_fasting is null or p_notes is null
      or length(p_notes) > 200 then
    raise exception 'Check feeding time and notes' using errcode = '22023';
  end if;
  if not p_fasting then
    perform public.record_daily_feed(
      p_pond_id, p_feed_date, p_feed_product_id, p_sessions, p_total
    );
  elsif coalesce(p_total, 0) <> 0 or exists (
    select 1 from unnest(p_sessions) q where coalesce(q, 0) <> 0
  ) then
    raise exception 'A fasting day cannot contain feed' using errcode = '22023';
  end if;
  if p_fasting and exists (
    select 1 from public.pond_feed_entries
    where pond_id = p_pond_id and feed_date = p_feed_date
  ) then
    raise exception 'Remove feed before marking a fasting day'
      using errcode = '22023';
  end if;
  insert into public.pond_feed_day_details(
    pond_id, feed_date, feeding_time, fasting, notes, entered_by
  ) values (
    p_pond_id, p_feed_date, p_feeding_time, p_fasting, btrim(p_notes), auth.uid()
  ) on conflict (pond_id, feed_date) do update set
    feeding_time = excluded.feeding_time,
    fasting = excluded.fasting,
    notes = excluded.notes,
    entered_by = auth.uid();
end $$;

revoke all on function public.save_daily_feed_record(
  uuid,date,uuid,numeric[],numeric,time,boolean,text
) from public, anon;
grant execute on function public.save_daily_feed_record(
  uuid,date,uuid,numeric[],numeric,time,boolean,text
) to authenticated;
notify pgrst, 'reload schema';
