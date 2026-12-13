-- Admin prices are a current complete list, valid until the admin edits it.
-- Keep dated legacy lists for compatibility, and retain empty publications so
-- removed counts never reappear from an older publication.
begin;
lock table public.reference_shrimp_prices in share row exclusive mode;

create table if not exists public.reference_price_lists (
  species public.species not null,
  market_key text not null,
  price_date date not null,
  updated_at timestamptz not null default now(),
  is_published boolean not null default false,
  primary key(species,market_key,price_date)
);
alter table public.reference_price_lists add column if not exists is_published boolean not null default false;
alter table public.reference_price_lists enable row level security;
revoke all on public.reference_price_lists from public,anon,authenticated;
grant select on public.reference_price_lists to authenticated;
drop policy if exists reference_price_lists_read on public.reference_price_lists;
create policy reference_price_lists_read on public.reference_price_lists
  for select to authenticated using(public.has_app_data_access());

-- Existing data becomes whole-list publications without rewriting any prices.
-- DO NOTHING also preserves empty lists when this repair is applied again.
insert into public.reference_price_lists(species,market_key,price_date,updated_at,is_published)
select species,coalesce(market_location,''),price_date,max(created_at),
  price_date<=(now() at time zone 'Asia/Kolkata')::date
from public.reference_shrimp_prices
 group by species,coalesce(market_location,''),price_date
on conflict(species,market_key,price_date) do nothing;

create or replace function public.track_reference_price_list()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op<>'INSERT' then
    insert into public.reference_price_lists(species,market_key,price_date,updated_at,is_published)
    values(old.species,coalesce(old.market_location,''),old.price_date,now(),
      old.price_date<=(now() at time zone 'Asia/Kolkata')::date)
    on conflict(species,market_key,price_date) do update set updated_at=excluded.updated_at,
      is_published=public.reference_price_lists.is_published or excluded.is_published;
  end if;
  if tg_op<>'DELETE' then
    insert into public.reference_price_lists(species,market_key,price_date,updated_at,is_published)
    values(new.species,coalesce(new.market_location,''),new.price_date,now(),
      new.price_date<=(now() at time zone 'Asia/Kolkata')::date)
    on conflict(species,market_key,price_date) do update set updated_at=excluded.updated_at,
      is_published=public.reference_price_lists.is_published or excluded.is_published;
    return new;
  end if;
  return old;
end $$;
revoke all on function public.track_reference_price_list() from public,anon,authenticated;
drop trigger if exists reference_price_list_tracking on public.reference_shrimp_prices;
create trigger reference_price_list_tracking
  after insert or update or delete on public.reference_shrimp_prices
  for each row execute function public.track_reference_price_list();

-- Publication eligibility is recorded only during an explicit nonfuture write.
-- A legacy future row cannot silently replace the current list at midnight.
-- Include empty lists here so Admin can retain their market in the selector.
create or replace view public.current_reference_price_lists
with (security_invoker=true) as
select lists.species,lists.market_key,lists.price_date,lists.updated_at
from public.reference_price_lists lists
join (
  select species,market_key,max(price_date) as price_date
  from public.reference_price_lists
  where is_published and price_date<=(now() at time zone 'Asia/Kolkata')::date
  group by species,market_key
) latest on latest.species=lists.species and latest.market_key=lists.market_key
  and latest.price_date=lists.price_date;
revoke all on public.current_reference_price_lists from public,anon,authenticated;
grant select on public.current_reference_price_lists to authenticated;

-- Select one whole publication per species/market. Its retained empty marker
-- prevents an older publication or removed count from appearing again.
create or replace view public.current_reference_shrimp_prices
with (security_invoker=true) as
select prices.*
from public.reference_shrimp_prices prices
join public.current_reference_price_lists lists on lists.species=prices.species
  and lists.market_key=coalesce(prices.market_location,'')
  and lists.price_date=prices.price_date;
revoke all on public.current_reference_shrimp_prices from public,anon,authenticated;
grant select on public.current_reference_shrimp_prices to authenticated;

create or replace function public.save_reference_price_batch(
  p_species public.species, p_date date, p_market text,
  p_expected jsonb, p_rows jsonb
) returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_existing jsonb;
  v_current jsonb;
  v_expected jsonb;
  v_result jsonb;
begin
  if not public.is_platform_admin() then
    raise exception 'Admin required' using errcode='42501';
  end if;
  if p_species is null or p_date is null or length(coalesce(p_market,''))>120
    or jsonb_typeof(p_expected) is distinct from 'array'
    or jsonb_typeof(p_rows) is distinct from 'array' then
    raise exception 'Invalid price list' using errcode='22023';
  end if;
  if jsonb_array_length(p_expected)>500 or jsonb_array_length(p_rows)>500 then
    raise exception 'A price list may contain at most 500 counts' using errcode='22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_rows) r
    where jsonb_typeof(r) is distinct from 'object'
      or jsonb_typeof(r->'count_value') is distinct from 'number'
      or jsonb_typeof(r->'price_per_kg') is distinct from 'number'
  ) or exists (
    select 1 from jsonb_array_elements(p_expected) r
    where jsonb_typeof(r) is distinct from 'object'
      or jsonb_typeof(r->'id') is distinct from 'string'
      or jsonb_typeof(r->'count_value') is distinct from 'number'
      or jsonb_typeof(r->'price_per_kg') is distinct from 'number'
  ) then
    raise exception 'Invalid count or price' using errcode='22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) r(id uuid,count_value numeric,price_per_kg numeric)
    where count_value<=0 or count_value>99999999.99 or price_per_kg<0 or price_per_kg>9999999999.99
      or round(count_value,2)<>count_value or round(price_per_kg,2)<>price_per_kg
  ) or exists (
    select 1 from jsonb_to_recordset(p_rows) r(count_value numeric)
    group by count_value having count(*)>1
  ) or exists (
    select 1 from jsonb_to_recordset(p_rows) r(id uuid)
    where id is not null group by id having count(*)>1
  ) or exists (
    select 1 from jsonb_to_recordset(p_expected) r(id uuid)
    group by id having count(*)>1
  ) then
    raise exception 'Counts must be unique and values must fit two decimal places' using errcode='22023';
  end if;

  -- This small admin-only master table also has legacy direct-write clients.
  -- A table lock covers those writers, including insertion into an empty list.
  lock table public.reference_shrimp_prices in share row exclusive mode;
  -- A deliberate empty list is still the published list. Retain its marker so
  -- removing the final count cannot bring an older list back into the app.
  insert into public.reference_price_lists(species,market_key,price_date,updated_at,is_published)
  values(p_species,coalesce(p_market,''),p_date,now(),
    p_date<=(now() at time zone 'Asia/Kolkata')::date)
  on conflict(species,market_key,price_date) do update set updated_at=excluded.updated_at,
    is_published=public.reference_price_lists.is_published or excluded.is_published;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.id),'[]'::jsonb) into v_existing
  from public.reference_shrimp_prices r
  where r.species=p_species and r.price_date=p_date
    and coalesce(r.market_location,'')=coalesce(p_market,'');
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg) order by id),'[]'::jsonb)
  into v_current from jsonb_to_recordset(v_existing) r(id uuid,count_value numeric,price_per_kg numeric);
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg) order by id),'[]'::jsonb)
  into v_expected from jsonb_to_recordset(p_expected) r(id uuid,count_value numeric,price_per_kg numeric);
  if v_current<>v_expected then
    raise exception 'Price list changed; reload before saving' using errcode='40001';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) r(id uuid)
    where r.id is not null and not exists (
      select 1 from jsonb_to_recordset(v_existing) e(id uuid) where e.id=r.id
    )
  ) then
    raise exception 'Price row is outside the selected list' using errcode='22023';
  end if;

  -- Remove changed rows before inserting their replacements so count swaps
  -- cannot hit the existing immediate uniqueness constraint. IDs and original
  -- author/timestamp survive edits; unchanged rows are left in place.
  delete from public.reference_shrimp_prices existing
  where existing.species=p_species and existing.price_date=p_date
    and coalesce(existing.market_location,'')=coalesce(p_market,'')
    and not exists (
      select 1 from jsonb_to_recordset(p_rows) r(id uuid,count_value numeric,price_per_kg numeric)
      where r.id=existing.id and r.count_value=existing.count_value and r.price_per_kg=existing.price_per_kg
    );
  insert into public.reference_shrimp_prices(id,species,count_value,price_per_kg,market_location,price_date,created_by,created_at)
  select coalesce(r.id,gen_random_uuid()),p_species,r.count_value,r.price_per_kg,
    case when e.id is null then nullif(p_market,'') else e.market_location end,
    p_date,coalesce(e.created_by,auth.uid()),coalesce(e.created_at,now())
  from jsonb_to_recordset(p_rows) r(id uuid,count_value numeric,price_per_kg numeric)
  left join jsonb_to_recordset(v_existing) e(id uuid,count_value numeric,price_per_kg numeric,market_location text,created_by uuid,created_at timestamptz) on e.id=r.id
  where e.id is null or r.count_value<>e.count_value or r.price_per_kg<>e.price_per_kg;

  select coalesce(jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg) order by count_value,id),'[]'::jsonb)
  into v_result from public.reference_shrimp_prices
  where species=p_species and price_date=p_date and coalesce(market_location,'')=coalesce(p_market,'');
  return v_result;
end $$;

revoke all on function public.save_reference_price_batch(public.species,date,text,jsonb,jsonb) from public,anon;
grant execute on function public.save_reference_price_batch(public.species,date,text,jsonb,jsonb) to authenticated;

-- Current editors do not choose a date or create a new daily list. The active
-- publication is edited in place, preserving row IDs and original metadata.
-- Take the same lock as the dated API before choosing its active publication,
-- so legacy writes and other current editors participate in conflict detection.
create or replace function public.save_current_reference_price_batch(
  p_species public.species,p_market text,p_expected jsonb,p_rows jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_date date;
begin
  if not public.is_platform_admin() then
    raise exception 'Admin required' using errcode='42501';
  end if;
  lock table public.reference_shrimp_prices in share row exclusive mode;
  select max(price_date) into v_date from public.reference_price_lists
  where species=p_species and market_key=coalesce(p_market,'') and is_published
    and price_date<=(now() at time zone 'Asia/Kolkata')::date;
  if v_date is null then
    -- A legacy future list may now have today's date while remaining unpublished.
    -- It was never shown to this editor, so it must not conflict with expected[].
    -- All changes, including these deletes, roll back if batch validation fails.
    delete from public.reference_shrimp_prices
    where species=p_species and coalesce(market_location,'')=coalesce(p_market,'')
      and price_date=(now() at time zone 'Asia/Kolkata')::date;
  end if;
  return public.save_reference_price_batch(
    p_species,coalesce(v_date,(now() at time zone 'Asia/Kolkata')::date),
    p_market,p_expected,p_rows
  );
end $$;
revoke all on function public.save_current_reference_price_batch(public.species,text,jsonb,jsonb) from public,anon;
grant execute on function public.save_current_reference_price_batch(public.species,text,jsonb,jsonb) to authenticated;

-- Live valuation uses the same current publications as Today Prices, keeping
-- the existing financial authorization, snapshot selection and count rules.
create or replace function public.get_live_pond_stock_value(p_pond uuid)
returns numeric language plpgsql stable security definer set search_path='' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_metric public.pond_metric_snapshots;
  v_count public.count_samples;
  v_timezone text;
  v_today date;
  v_price_day date;
  v_start date;
  v_species public.species;
  v_max_count_age integer;
  v_anchor numeric;
  v_price numeric;
  v_lower numeric;
  v_upper numeric;
  v_lower_price numeric;
  v_upper_price numeric;
  v_extra numeric;
  v_deduction numeric:=0;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_pond from public.ponds where id=p_pond;
  if not found then return null; end if;
  if v_pond.status<>'ACTIVE' then return 0; end if;
  if v_pond.stocking_date is null then return null; end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond order by stocking_date desc limit 1;
  if v_crop.closed_at is not null then return 0; end if;
  v_start:=coalesce(v_crop.stocking_date,v_pond.stocking_date);
  v_species:=coalesce(v_crop.species,v_pond.species);
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return null; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  -- Today Prices is published on the India date, independently of DB timezone.
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Use exactly the current estimate selected for Pond insights, including
  -- a retained matching count result behind a later waiting placeholder.
  select * into v_metric from public.pond_insights_selected_snapshot(p_pond);
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return null;
  end if;
  select * into v_count from public.count_samples
    where id=v_metric.latest_count_sample_id and pond_id=p_pond
      and sample_date>=v_start and sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return null; end if;
  select max_count_age_days into v_max_count_age from public.platform_settings where id=true;

  -- Below 100: exact published rates; otherwise Rs 5 per extra count
  -- above the lower anchor for a maximum of three counts. Switch earlier
  -- when the reduced rate reaches the upper rate. At +4 use the upper rate.
  -- Above 100/below 160 still uses Rs 1/count; 160+ uses the 200-count rate.
  if v_count.count_value<=100 then
    select count_value into v_anchor from public.current_reference_shrimp_prices
      where species=v_species and price_date<=v_price_day
        and count_value=v_count.count_value
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      limit 1;
    if v_anchor is null then
      select max(count_value) into v_lower from public.current_reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>0 and count_value<v_count.count_value
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      select min(count_value) into v_upper from public.current_reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>v_count.count_value and count_value<=100
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      if v_lower is null or v_upper is null then return null; end if;
      select price_per_kg into v_lower_price from public.current_reference_shrimp_prices
        where species=v_species and count_value=v_lower and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      select price_per_kg into v_upper_price from public.current_reference_shrimp_prices
        where species=v_species and count_value=v_upper and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      v_extra:=v_count.count_value-v_lower;
      if v_extra<=3 and round(v_lower_price-5*v_extra,2)>v_upper_price then
        v_anchor:=v_lower;
        v_deduction:=5*v_extra;
      else v_anchor:=v_upper;
      end if;
    end if;
  elsif v_count.count_value<160 then
    v_anchor:=100;
    v_deduction:=v_count.count_value-100;
  else v_anchor:=200;
  end if;
  if v_anchor is null then return null; end if;
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return null; end if;
  return round(v_metric.estimated_biomass_kg*v_price,2);
end $$;
revoke all on function public.get_live_pond_stock_value(uuid) from public,anon;
grant execute on function public.get_live_pond_stock_value(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
