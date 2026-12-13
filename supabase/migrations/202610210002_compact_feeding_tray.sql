begin;
alter table public.pond_tray_checks add column if not exists feeding_date date;
alter table public.pond_tray_checks add column if not exists feed_number integer;
alter table public.pond_tray_checks add column if not exists check_after_minutes integer;
alter table public.pond_tray_checks add column if not exists updated_at timestamptz not null default clock_timestamp();
-- Legacy observations keep their real timestamps. New observations store only
-- the day, feed number and selected interval, without invented clock times.
update public.pond_tray_checks t set feeding_date=(t.feeding_at at time zone f.timezone)::date
  from public.ponds p join public.farms f on f.id=p.farm_id where t.pond_id=p.id and t.feeding_date is null;
with numbered as (
  select id,row_number() over(partition by pond_id,feeding_date order by feeding_at,created_at,id)::integer as n
  from public.pond_tray_checks where feed_number is null
) update public.pond_tray_checks t set feed_number=n.n from numbered n where t.id=n.id;
alter table public.pond_tray_checks alter column feeding_at drop not null;
alter table public.pond_tray_checks alter column checking_at drop not null;
alter table public.pond_tray_checks alter column feeding_date set not null;
alter table public.pond_tray_checks alter column feed_number set not null;
alter table public.pond_tray_checks drop constraint if exists tray_observation_shape;
alter table public.pond_tray_checks add constraint tray_observation_shape check (
  feed_number>0 and ((feeding_at is not null and checking_at is not null and check_after_minutes is null)
  or (feeding_at is null and checking_at is null and check_after_minutes is not null and check_after_minutes in (60,75,90,105,120,135,150))));
create unique index if not exists tray_observation_feed_day on public.pond_tray_checks(pond_id,feeding_date,feed_number);

create or replace function public.validate_feeding_tray_observation() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; tz text; today date;
begin
  select * into p from public.ponds where id=new.pond_id for update;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if not found or p.status is distinct from 'ACTIVE' then raise exception 'Start a cycle before adding records' using errcode='22023'; end if;
  if tg_op='UPDATE' and (old.pond_id<>new.pond_id or old.crop_id<>c.id or old.feeding_date<>new.feeding_date or old.feed_number<>new.feed_number) then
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
drop trigger if exists validate_quick_record on public.pond_tray_checks;
drop trigger if exists nursery_tray_start on public.pond_tray_checks;
drop trigger if exists validate_feeding_tray_observation on public.pond_tray_checks;
create trigger validate_feeding_tray_observation before insert or update on public.pond_tray_checks for each row execute function public.validate_feeding_tray_observation();
revoke all on function public.validate_feeding_tray_observation() from public,anon,authenticated;

create or replace function public.save_feeding_tray_observation(p_pond uuid,p_entry jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pond public.ponds; previous public.pond_tray_checks; saved public.pond_tray_checks;
  entry_id uuid; day date; num integer; minutes integer; results text[]; same boolean;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  entry_id:=(p_entry->>'id')::uuid;day:=(p_entry->>'feeding_date')::date;num:=(p_entry->>'feed_number')::integer;minutes:=(p_entry->>'check_after_minutes')::integer;
  if entry_id is null or num is null or num<1 or minutes is null or minutes not in (60,75,90,105,120,135,150)
    or jsonb_typeof(p_entry->'readings') is distinct from 'array' then
    raise exception 'Choose a feed number, Check Tray Time and results' using errcode='22023'; end if;
  select array_agg(value order by ord) into results from jsonb_array_elements_text(p_entry->'readings') with ordinality a(value,ord);
  select * into previous from public.pond_tray_checks where id=entry_id;
  if previous.id is not null and (previous.pond_id<>pond.id or previous.feeding_date<>day or previous.feed_number<>num) then
    raise exception 'Observation belongs to another pond, day or crop' using errcode='22023'; end if;
  if exists(select 1 from public.pond_tray_checks where pond_id=pond.id and feeding_date=day and feed_number=num and id<>entry_id) then
    raise exception 'Another tray observation was added. Reload this date before saving.' using errcode='40001'; end if;
  same:=previous.id is not null and previous.check_after_minutes=minutes and previous.readings=results;
  if previous.id is not null and nullif(p_entry->>'expected_revision','')::timestamptz is distinct from previous.updated_at and not same then
    raise exception 'This observation changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  insert into public.pond_tray_checks(id,pond_id,feeding_date,feed_number,check_after_minutes,feeding_at,checking_at,readings,entered_by)
    values(entry_id,pond.id,day,num,minutes,null,null,results,auth.uid())
    on conflict(id) do update set check_after_minutes=excluded.check_after_minutes,feeding_at=null,checking_at=null,readings=excluded.readings,entered_by=auth.uid()
    returning * into saved;
  return to_jsonb(saved);
end $$;
revoke all on function public.save_feeding_tray_observation(uuid,jsonb) from public,anon;
grant execute on function public.save_feeding_tray_observation(uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
