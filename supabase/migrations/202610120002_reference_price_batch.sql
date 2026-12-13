-- One atomic save for an admin's date/species/market price list.
-- Expected rows prevent an older editor from overwriting a newer saved list.
begin;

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
notify pgrst,'reload schema';
commit;
