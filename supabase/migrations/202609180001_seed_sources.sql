-- One farmer account; source provenance belongs to stocking entries, not users.
-- Purchase requests record PL actually collected. Confirmation is NOT coverage.
alter table public.ponds alter column stocking_date drop not null;
alter table public.ponds alter column purchased_pl set default 0;
alter table public.seed_agreements add column farm_id uuid references public.farms(id);
alter table public.seed_agreements add column farm_name_snapshot text;
alter table public.seed_agreements add column farmer_name_snapshot text;
alter table public.seed_agreements add column request_key uuid unique;
alter table public.seed_agreements add column response_note text;

create table public.pond_crop_cycles (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id),
  species public.species not null,
  stocking_date date not null,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index one_open_crop_per_pond on public.pond_crop_cycles(pond_id) where closed_at is null;
create table public.pond_seed_stockings (
  id uuid primary key default gen_random_uuid(),
  crop_id uuid not null references public.pond_crop_cycles(id),
  pond_id uuid not null references public.ponds(id),
  pond_name_snapshot text not null,
  seed_agreement_id uuid references public.seed_agreements(id),
  source_kind text not null check(source_kind in ('PARTNER','EXTERNAL','LEGACY')),
  supplier_name text not null,
  purchased_pl bigint not null check(purchased_pl>=0),
  bonus_pl bigint not null check(bonus_pl>=0),
  total_pl bigint generated always as (purchased_pl+bonus_pl) stored,
  stocking_date date not null,
  entered_by uuid not null references public.profiles(id),
  request_key uuid not null unique,
  created_at timestamptz not null default now(),
  check(purchased_pl+bonus_pl>0),
  check((source_kind='PARTNER')=(seed_agreement_id is not null))
);
create index stocking_purchase on public.pond_seed_stockings(seed_agreement_id);
create index stocking_pond on public.pond_seed_stockings(pond_id,stocking_date);

-- Preserve existing totals as unverified records: never invent hatchery provenance.
insert into public.pond_crop_cycles(pond_id,species,stocking_date)
select id,species,stocking_date from public.ponds where total_stocked_pl>0 and stocking_date is not null;
insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key)
select c.id,p.id,p.name,'LEGACY','Previously recorded · source not verified',p.purchased_pl,p.bonus_pl,p.stocking_date,p.created_by,gen_random_uuid()
from public.ponds p join public.pond_crop_cycles c on c.pond_id=p.id;

-- Older app versions may still create a stocked pond. Preserve, but do not verify, its source.
create function public.capture_initial_pond_stock() returns trigger language plpgsql security definer set search_path='' as $$
declare cid uuid;
begin
  if new.purchased_pl+new.bonus_pl>0 then
    if new.stocking_date is null then raise exception 'Stocking date required'; end if;
    insert into public.pond_crop_cycles(pond_id,species,stocking_date) values(new.id,new.species,new.stocking_date) returning id into cid;
    insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key)
    values(cid,new.id,new.name,'LEGACY','Previously recorded · source not verified',new.purchased_pl,new.bonus_pl,new.stocking_date,new.created_by,gen_random_uuid());
  end if;
  return new;
end $$;
create trigger capture_initial_stock after insert on public.ponds for each row execute function public.capture_initial_pond_stock();

alter table public.pond_crop_cycles enable row level security;
alter table public.pond_seed_stockings enable row level security;
revoke all on public.pond_crop_cycles,public.pond_seed_stockings from anon,authenticated;
grant select on public.pond_crop_cycles,public.pond_seed_stockings to authenticated;
create policy crop_read on public.pond_crop_cycles for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin());
create policy stocking_read on public.pond_seed_stockings for select to authenticated using(
  public.can_access_pond(pond_id) or public.is_platform_admin() or exists(
    select 1 from public.seed_agreements a join public.hatchery_profiles h on h.id=a.hatchery_id
    where a.id=seed_agreement_id and h.user_id=auth.uid()));

create function public.request_seed_purchase(p_farm_id uuid,p_hatchery_id uuid,p_species public.species,
  p_purchased bigint,p_bonus bigint,p_unit_price numeric,p_pricing_unit text,p_purchase_date date,p_batch text,p_request_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; a public.seed_agreements; v_id uuid;
begin
  select * into f from public.farms where id=p_farm_id and owner_user_id=auth.uid() and archived_at is null;
  if not found then raise exception 'Choose a farm you own' using errcode='42501'; end if;
  if not exists(select 1 from public.hatchery_profiles where id=p_hatchery_id and verification_status='VERIFIED' and user_id<>auth.uid()) then
    raise exception 'Choose a listed, verified hatchery'; end if;
  if p_request_key is null or p_species is null or p_purchased is null or p_bonus is null or p_purchased<=0 or p_bonus<0
    or p_purchased>1000000000 or p_bonus>1000000000 or p_unit_price is null or p_unit_price<0 or p_unit_price>1000000
    or p_unit_price::text in ('NaN','Infinity','-Infinity') or p_pricing_unit is null or p_pricing_unit not in ('PER_PL','PER_1000_PL')
    or p_purchase_date is null or p_purchase_date>(now() at time zone f.timezone)::date or p_purchase_date<'2015-01-01'::date
    or length(coalesce(p_batch,''))>120 then raise exception 'Check purchase quantities, date and price'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,0));
  select * into a from public.seed_agreements where request_key=p_request_key;
  if found then
    if a.farmer_user_id<>auth.uid() or a.farm_id<>p_farm_id or a.hatchery_id<>p_hatchery_id or a.species<>p_species
      or a.purchased_seed<>p_purchased or a.bonus_seed<>p_bonus or a.price_per_seed<>p_unit_price or a.pricing_unit<>p_pricing_unit
      or a.purchase_date<>p_purchase_date or coalesce(a.batch_lot,'')<>coalesce(trim(p_batch),'') then raise exception 'Request already used with different details'; end if;
    return a.id;
  end if;
  insert into public.seed_agreements(farm_id,farm_name_snapshot,farmer_name_snapshot,hatchery_id,farmer_user_id,species,purchase_date,purchased_seed,bonus_seed,price_per_seed,pricing_unit,batch_lot,farmer_accepted_at,status,request_key)
  values(f.id,f.name,(select full_name from public.profiles where id=auth.uid()),p_hatchery_id,auth.uid(),p_species,p_purchase_date,p_purchased,p_bonus,p_unit_price,p_pricing_unit,nullif(trim(p_batch),''),now(),'PENDING',p_request_key)
  returning id into v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'SEED_PURCHASE_REQUESTED','seed_agreement',v_id);
  return v_id;
end $$;

create function public.respond_seed_purchase(p_agreement_id uuid,p_accept boolean,p_reason text default null)
returns void language plpgsql security definer set search_path='' as $$
declare a public.seed_agreements;
begin
  select * into a from public.seed_agreements where id=p_agreement_id for update;
  if not found or not exists(select 1 from public.hatchery_profiles where id=a.hatchery_id and user_id=auth.uid() and verification_status='VERIFIED') then
    raise exception 'Only this hatchery can respond' using errcode='42501'; end if;
  if p_accept is null then raise exception 'Choose accept or decline'; end if;
  if (a.status='CONFIRMED' and p_accept) or (a.status='CANCELLED' and not p_accept) then return; end if;
  if a.status<>'PENDING' then raise exception 'This request has already been resolved'; end if;
  if not p_accept and (nullif(trim(p_reason),'') is null or length(p_reason)>500) then raise exception 'Give a reason for declining'; end if;
  update public.seed_agreements set status=case when p_accept then 'CONFIRMED'::public.agreement_status else 'CANCELLED'::public.agreement_status end,
    hatchery_accepted_at=case when p_accept then now() else null end,response_note=case when p_accept then null else trim(p_reason) end where id=a.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when p_accept then 'SEED_PURCHASE_ACCEPTED' else 'SEED_PURCHASE_DECLINED' end,'seed_agreement',a.id,jsonb_build_object('reason',p_reason));
end $$;

create function public.record_pond_stocking(p_pond_id uuid,p_agreement_id uuid,p_supplier text,p_species public.species,
  p_purchased bigint,p_bonus bigint,p_stocking_date date,p_request_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.ponds; a public.seed_agreements; c public.pond_crop_cycles; s public.pond_seed_stockings;
  used_p bigint; used_b bigint; v_id uuid; v_supplier text; v_today date;
begin
  -- All stock mutations serialize on the pond; purchase lock also prevents cross-pond overspending.
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can stock this pond' using errcode='42501'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if p.status<>'ACTIVE' or p_request_key is null or p_species is null or p_purchased is null or p_bonus is null
    or p_purchased<0 or p_bonus<0 or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then raise exception 'Check stocking quantities and date'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,0));
  select * into s from public.pond_seed_stockings where request_key=p_request_key;
  if found then
    if s.pond_id<>p_pond_id or s.entered_by<>auth.uid() or s.seed_agreement_id is distinct from p_agreement_id or s.purchased_pl<>p_purchased
      or s.bonus_pl<>p_bonus or s.stocking_date<>p_stocking_date or (p_agreement_id is null and s.supplier_name<>coalesce(nullif(trim(p_supplier),''),'Other supplier'))
      or not exists(select 1 from public.pond_crop_cycles where id=s.crop_id and species=p_species) then raise exception 'Request already used with different details'; end if;
    return s.id;
  end if;
  if p_agreement_id is not null then
    select * into a from public.seed_agreements where id=p_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Choose a confirmed purchase for this farm'; end if;
    if a.species<>p_species or p_stocking_date<a.purchase_date then raise exception 'Species or stocking date does not match the purchase'; end if;
    if exists(select 1 from public.seed_pond_allocations where seed_agreement_id=a.id) then raise exception 'This older purchase needs allocation reconciliation before further stocking'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0) into used_p,used_b from public.pond_seed_stockings where seed_agreement_id=a.id;
    if used_p+p_purchased>a.purchased_seed or used_b+p_bonus>a.bonus_seed then raise exception 'Stocking exceeds the remaining purchased or bonus PL'; end if;
    select company_name into v_supplier from public.hatchery_profiles where id=a.hatchery_id;
  else
    v_supplier:=coalesce(nullif(trim(p_supplier),''),'Other supplier');
    if length(v_supplier)>120 then raise exception 'Supplier name is too long'; end if;
  end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if found then
    if c.species<>p_species then raise exception 'Species must match the current crop'; end if;
    if p_stocking_date<c.stocking_date then raise exception 'Stocking cannot predate the current crop'; end if;
  else
    insert into public.pond_crop_cycles(pond_id,species,stocking_date) values(p.id,p_species,p_stocking_date) returning * into c;
  end if;
  insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,seed_agreement_id,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key)
    values(c.id,p.id,p.name,a.id,case when a.id is null then 'EXTERNAL' else 'PARTNER' end,v_supplier,p_purchased,p_bonus,p_stocking_date,auth.uid(),p_request_key) returning id into v_id;
  update public.ponds set species=c.species,stocking_date=c.stocking_date,
    purchased_pl=(select sum(purchased_pl) from public.pond_seed_stockings where crop_id=c.id),
    bonus_pl=(select sum(bonus_pl) from public.pond_seed_stockings where crop_id=c.id) where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKED','pond_seed_stocking',v_id,jsonb_build_object('pond_id',p.id,'agreement_id',a.id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return v_id;
end $$;

-- Retire old entry points: old clients must not bypass the farm/split checks.
create or replace function public.allocate_seed_to_pond(p_agreement_id uuid,p_pond_id uuid,p_quantity bigint)
returns public.seed_pond_allocations language plpgsql security definer set search_path='' as $$
begin raise exception 'Update the app and use Stock pond to record purchased and bonus PL separately'; end $$;
create or replace function public.confirm_seed_agreement(p_agreement_id uuid) returns public.seed_agreements
language plpgsql security definer set search_path='' as $$
declare a public.seed_agreements;
begin
  perform public.respond_seed_purchase(p_agreement_id,true,null);
  select * into a from public.seed_agreements where id=p_agreement_id;
  return a;
end $$;
revoke execute on function public.create_seed_agreement(uuid,public.species,date,bigint,bigint,numeric,text,integer,bigint,text,text) from public,anon,authenticated;
revoke all on function public.capture_initial_pond_stock() from public,anon,authenticated;
revoke all on function public.request_seed_purchase(uuid,uuid,public.species,bigint,bigint,numeric,text,date,text,uuid) from public,anon;
revoke all on function public.respond_seed_purchase(uuid,boolean,text) from public,anon;
revoke all on function public.record_pond_stocking(uuid,uuid,text,public.species,bigint,bigint,date,uuid) from public,anon;
grant execute on function public.request_seed_purchase(uuid,uuid,public.species,bigint,bigint,numeric,text,date,text,uuid) to authenticated;
grant execute on function public.respond_seed_purchase(uuid,boolean,text) to authenticated;
grant execute on function public.record_pond_stocking(uuid,uuid,text,public.species,bigint,bigint,date,uuid) to authenticated;

-- Clients cannot change the authoritative totals after stocking. The definer RPC owns these writes.
revoke update on public.ponds from authenticated;
grant update(name,notes,boundary_geojson,area,area_unit,area_square_meters,centroid_latitude,centroid_longitude,location_created_at,location_updated_at) on public.ponds to authenticated;
