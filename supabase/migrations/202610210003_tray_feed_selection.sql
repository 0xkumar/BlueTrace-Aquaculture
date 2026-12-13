begin;

-- Check feed-number uniqueness at the end of a batch so corrections can
-- move observations between feed numbers without depending on update order.
do $$ begin
  if not exists(select 1 from pg_constraint where conrelid='public.pond_tray_checks'::regclass and conname='tray_observation_feed_day') then
    drop index if exists public.tray_observation_feed_day;
    alter table public.pond_tray_checks add constraint tray_observation_feed_day unique(pond_id,feeding_date,feed_number) deferrable initially immediate;
  end if;
end $$;

-- The shared Edit footer saves its submitted observations atomically.
create or replace function public.validate_feeding_tray_observation() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; tz text; today date;
begin
  select * into p from public.ponds where id=new.pond_id for update;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if not found or p.status is distinct from 'ACTIVE' then raise exception 'Start a cycle before adding records' using errcode='22023'; end if;
  if tg_op='UPDATE' and (old.pond_id<>new.pond_id or old.crop_id<>c.id or old.feeding_date<>new.feeding_date or (old.feed_number<>new.feed_number and coalesce(current_setting('aqualedger.tray_selection_write',true),'')<>'yes')) then
    raise exception 'This observation belongs to another pond, day or crop' using errcode='22023'; end if;
  new.crop_id:=c.id;
  select timezone into tz from public.farms where id=p.farm_id;
  today:=(now() at time zone tz)::date;
  if new.feeding_at is not null then
    new.feeding_date:=(new.feeding_at at time zone tz)::date;
    if new.checking_at is null or new.checking_at>now() or new.checking_at<=new.feeding_at then
      raise exception 'Check the feeding and checking times' using errcode='22023'; end if;
  elsif new.checking_at is not null or new.check_after_minutes is null or new.check_after_minutes not in (60,75,90,105,120,135,150) then
    raise exception 'Choose a Check Tray Time from 1 hr to 2.30 hr' using errcode='22023'; end if;
  if new.feeding_date is null or new.feeding_date<c.stocking_date or new.feeding_date>today then
    raise exception 'Choose a date during the active cycle' using errcode='22023'; end if;
  if tg_op='INSERT' and new.feed_number is null then
    select coalesce(max(feed_number),0)+1 into new.feed_number from public.pond_tray_checks where pond_id=p.id and feeding_date=new.feeding_date;
  end if;
  if new.feed_number is null or new.feed_number<1 or p.check_tray_count<1
    or cardinality(new.readings)<>p.check_tray_count or array_ndims(new.readings) is distinct from 1
    or array_position(new.readings,null) is not null or not (new.readings <@ array['EMPTY','FEW','LOT']::text[]) then
    raise exception 'Record exactly one result for every configured tray' using errcode='22023'; end if;
  new.updated_at:=clock_timestamp();
  return new;
end $$;
revoke all on function public.validate_feeding_tray_observation() from public,anon,authenticated;

create or replace function public.save_feeding_tray_observations(p_pond uuid,p_entries jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pond public.ponds; previous public.pond_tray_checks; saved public.pond_tray_checks;
  entry jsonb; entry_id uuid; day date; num integer; minutes integer; results text[];
  same boolean; response jsonb:='[]'::jsonb; previous_setting text;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  if pond.status is distinct from 'ACTIVE' or not exists(select 1 from public.pond_crop_cycles where pond_id=pond.id and closed_at is null) then
    raise exception 'Start an active pond cycle first' using errcode='22023'; end if;
  if p_entries is null or jsonb_typeof(p_entries) is distinct from 'array' then raise exception 'Provide tray observations' using errcode='22023'; end if;
  if jsonb_array_length(p_entries) not between 1 and 100 then raise exception 'Save between 1 and 100 observations' using errcode='22023'; end if;
  if (select count(distinct e->>'id') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
    or (select count(distinct e->>'feed_number') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
    or (select count(distinct e->>'feeding_date') from jsonb_array_elements(p_entries) e)<>1 then
    raise exception 'Save distinct feed observations for one date' using errcode='22023'; end if;
  previous_setting:=coalesce(current_setting('aqualedger.tray_selection_write',true),'');
  perform set_config('aqualedger.tray_selection_write','yes',true);
  set constraints public.tray_observation_feed_day deferred;
  for entry in select value from jsonb_array_elements(p_entries) loop
    entry_id:=(entry->>'id')::uuid;day:=(entry->>'feeding_date')::date;num:=(entry->>'feed_number')::integer;minutes:=(entry->>'check_after_minutes')::integer;
    if entry_id is null or day is null or num is null or num<1 or minutes is null or minutes not in (60,75,90,105,120,135,150)
      or jsonb_typeof(entry->'readings') is distinct from 'array' then
      raise exception 'Choose a feed, Check Tray Time and tray readings' using errcode='22023'; end if;
    select array_agg(value order by ord) into results from jsonb_array_elements_text(entry->'readings') with ordinality a(value,ord);
    select * into previous from public.pond_tray_checks where id=entry_id;
    if previous.id is not null and (previous.pond_id<>pond.id or previous.feeding_date<>day) then
      raise exception 'Observation belongs to another pond or day' using errcode='22023'; end if;
    if exists(select 1 from public.pond_tray_checks where pond_id=pond.id and feeding_date=day and feed_number=num and id not in(select (e->>'id')::uuid from jsonb_array_elements(p_entries) e)) then
      raise exception 'Another tray observation was added. Reload this date before saving.' using errcode='40001'; end if;
    -- Historic observations remain correctable if their feed was removed later.
    if (previous.id is null or previous.feed_number<>num) and not exists(select 1 from public.pond_feed_entries where pond_id=pond.id and feed_date=day and session_number=num and quantity_kg>0) then
      raise exception 'Select a feed recorded for this pond and date' using errcode='22023'; end if;
    same:=previous.id is not null and previous.feed_number=num and previous.check_after_minutes=minutes and previous.readings=results;
    if previous.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from previous.updated_at and not same then
      raise exception 'This observation changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
    insert into public.pond_tray_checks(id,pond_id,feeding_date,feed_number,check_after_minutes,feeding_at,checking_at,readings,entered_by)
      values(entry_id,pond.id,day,num,minutes,null,null,results,auth.uid())
      on conflict(id) do update set feed_number=excluded.feed_number,check_after_minutes=excluded.check_after_minutes,feeding_at=null,checking_at=null,readings=excluded.readings,entered_by=auth.uid()
      returning * into saved;
    response:=response||jsonb_build_array(to_jsonb(saved));
  end loop;
  set constraints public.tray_observation_feed_day immediate;
  perform set_config('aqualedger.tray_selection_write',previous_setting,true);
  return response;
end $$;
revoke all on function public.save_feeding_tray_observations(uuid,jsonb) from public,anon;
grant execute on function public.save_feeding_tray_observations(uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
