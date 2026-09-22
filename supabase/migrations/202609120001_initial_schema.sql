create extension if not exists pgcrypto;

create type public.user_type as enum ('FARMER','BUYER','HATCHERY','ADMIN');
create type public.member_role as enum ('OWNER','MANAGER','WORKER');
create type public.species as enum ('VANNAMEI','TIGER');
create type public.pond_status as enum ('ACTIVE','FULLY_HARVESTED','CLOSED','FAILED');
create type public.verification_status as enum ('UNVERIFIED','PENDING','VERIFIED','SUSPENDED');
create type public.payment_type as enum ('SPOT','DELAYED','BOTH');
create type public.deal_status as enum ('REQUESTED','CONFIRMED','WITHDRAWN','DECLINED','HARVESTING','RECONCILIATION','COMPLETED','CANCELLED','DISPUTED');
create type public.harvest_status as enum ('OPEN','AWAITING_OTHER_PARTY','MISMATCH','MATCHED','COMPLETED','DISPUTED');
create type public.party_type as enum ('FARMER','BUYER');
create type public.agreement_status as enum ('DRAFT','PENDING','CONFIRMED','AMENDED','CANCELLED');
create type public.review_status as enum ('PUBLISHED','HIDDEN','UNDER_REVIEW');
create type public.review_subject_type as enum ('BUYER','HATCHERY');
create type public.catalog_scope as enum ('PLATFORM','FARM');

create or replace function public.set_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  mobile text,
  user_type public.user_type not null,
  preferred_language text not null default 'en',
  status text not null default 'ACTIVE' check (status in ('ACTIVE','SUSPENDED','CLOSED')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);


create or replace function public.handle_new_auth_user() returns trigger language plpgsql security definer set search_path=public as $$
declare requested_type text;
begin
  requested_type := upper(coalesce(new.raw_user_meta_data->>'user_type','FARMER'));
  -- Never trust client metadata to create an ADMIN. Only non-privileged public roles are accepted here.
  if requested_type not in ('FARMER','BUYER','HATCHERY') then requested_type := 'FARMER'; end if;
  insert into public.profiles(id,full_name,mobile,user_type)
  values(new.id,coalesce(nullif(new.raw_user_meta_data->>'full_name',''),'New user'),new.phone,requested_type::public.user_type)
  on conflict(id) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_auth_user();

create table public.farms (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id),
  name text not null check (char_length(name) between 1 and 120),
  location_text text,
  latitude numeric(9,6), longitude numeric(9,6),
  timezone text not null default 'Asia/Kolkata', currency text not null default 'INR',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), archived_at timestamptz
);

create table public.farm_members (
  id uuid primary key default gen_random_uuid(), farm_id uuid not null references public.farms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade, role public.member_role not null,
  can_view_financials boolean not null default false, can_view_market boolean not null default false,
  status text not null default 'ACTIVE' check(status in ('INVITED','ACTIVE','REMOVED')),
  invited_by uuid references public.profiles(id), joined_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(farm_id,user_id)
);

create table public.farm_invitations (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.farms(id) on delete cascade,
  mobile text not null,
  role public.member_role not null check(role in ('MANAGER','WORKER')),
  pond_ids uuid[] not null default '{}'::uuid[],
  permission_level text not null default 'WRITE' check(permission_level in ('READ','WRITE')),
  can_view_financials boolean not null default false,
  can_view_market boolean not null default false,
  invite_code text not null unique default encode(gen_random_bytes(8),'hex'),
  status text not null default 'PENDING' check(status in ('PENDING','CLAIMED','REVOKED','EXPIRED')),
  invited_by uuid not null references public.profiles(id),
  claimed_by uuid references public.profiles(id),
  expires_at timestamptz not null default (now()+interval '7 days'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  claimed_at timestamptz
);

create table public.ponds (
  id uuid primary key default gen_random_uuid(), farm_id uuid not null references public.farms(id) on delete cascade,
  name text not null, species public.species not null, area numeric(12,3), area_unit text,
  stocking_date date not null, purchased_pl bigint not null check(purchased_pl>=0), bonus_pl bigint not null default 0 check(bonus_pl>=0),
  total_stocked_pl bigint generated always as (purchased_pl + bonus_pl) stored,
  initial_survival_percent numeric(5,2) not null default 90 check(initial_survival_percent>0 and initial_survival_percent<=100),
  initial_estimated_survivors numeric generated always as ((purchased_pl + bonus_pl) * initial_survival_percent / 100.0) stored,
  status public.pond_status not null default 'ACTIVE', notes text, created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), closed_at timestamptz,
  unique(farm_id,name)
);

create table public.farm_member_pond_access (
  farm_member_id uuid not null references public.farm_members(id) on delete cascade,
  pond_id uuid not null references public.ponds(id) on delete cascade,
  permission_level text not null default 'WRITE' check(permission_level in ('READ','WRITE')),
  primary key(farm_member_id,pond_id)
);

create table public.feed_products (
  id uuid primary key default gen_random_uuid(), brand text not null, product_name text not null,
  species_scope public.species, stage text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(brand,product_name)
);
create table public.feed_prices (
  id uuid primary key default gen_random_uuid(), feed_product_id uuid not null references public.feed_products(id),
  price_per_kg numeric(12,2) not null check(price_per_kg>=0), currency text not null default 'INR',
  effective_from timestamptz not null, effective_to timestamptz, created_by_admin uuid not null references public.profiles(id),
  created_at timestamptz not null default now(), check(effective_to is null or effective_to>effective_from)
);

create table public.application_catalog_items (
  id uuid primary key default gen_random_uuid(), scope public.catalog_scope not null, farm_id uuid references public.farms(id) on delete cascade,
  name text not null, normalized_name text not null, default_unit text, sort_order integer not null default 100, active boolean not null default true,
  created_by uuid references public.profiles(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check((scope='PLATFORM' and farm_id is null) or (scope='FARM' and farm_id is not null))
);
create unique index application_catalog_unique_scope_name on public.application_catalog_items(coalesce(farm_id,'00000000-0000-0000-0000-000000000000'::uuid),normalized_name);

create table public.pond_feed_entries (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id) on delete cascade,
  feed_date date not null, session_number integer not null check(session_number>0), session_label text,
  feed_product_id uuid not null references public.feed_products(id), quantity_kg numeric(12,3) not null check(quantity_kg>0),
  unit_price_snapshot numeric(12,2) not null check(unit_price_snapshot>=0),
  cost_snapshot numeric(14,2) generated always as (round(quantity_kg * unit_price_snapshot,2)) stored,
  entered_by uuid not null references public.profiles(id), client_idempotency_key uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(pond_id,feed_date,session_number), unique(client_idempotency_key)
);

create table public.pond_application_entries (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id) on delete cascade,
  application_date timestamptz not null, catalog_item_id uuid references public.application_catalog_items(id), display_name_snapshot text not null,
  quantity numeric(12,3) not null check(quantity>0), unit text not null, amount numeric(14,2) not null check(amount>=0), currency text not null default 'INR',
  entered_by uuid not null references public.profiles(id), notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.count_samples (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id) on delete cascade,
  sample_date date not null, count_value numeric(10,2) not null check(count_value>0),
  average_body_weight_g numeric(10,3) generated always as (1000.0 / count_value) stored,
  sample_weight numeric(12,3), sample_quantity numeric(12,3), notes text,
  entered_by uuid not null references public.profiles(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(pond_id,sample_date), check(sample_date <= current_date)
);

create table public.manual_expenses (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id) on delete cascade,
  expense_date date not null, category text not null, description text, amount numeric(14,2) not null check(amount>=0), currency text not null default 'INR',
  entered_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);

create table public.feed_rules (
  id uuid primary key default gen_random_uuid(), species public.species not null,
  min_abw_g numeric(10,3) not null check(min_abw_g>0), max_abw_g numeric(10,3) not null check(max_abw_g>=min_abw_g),
  feed_percent numeric(6,3) not null check(feed_percent>0 and feed_percent<=100), version integer not null,
  effective_from timestamptz not null, effective_to timestamptz, active boolean not null default true,
  created_by uuid not null references public.profiles(id), created_at timestamptz not null default now(),
  check(effective_to is null or effective_to>effective_from), unique(species,version,min_abw_g,max_abw_g)
);

create table public.reference_shrimp_prices (
  id uuid primary key default gen_random_uuid(), species public.species not null, count_value numeric(10,2) not null check(count_value>0),
  price_per_kg numeric(12,2) not null check(price_per_kg>=0), market_location text, price_date date not null,
  created_by uuid not null references public.profiles(id), created_at timestamptz not null default now(),
  unique(species,count_value,price_date,market_location)
);

create table public.pond_metric_snapshots (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id) on delete cascade,
  calculated_at timestamptz not null default now(), latest_count_sample_id uuid references public.count_samples(id),
  feed_window_days integer, average_daily_feed_kg numeric(12,3), estimated_biomass_kg numeric(14,3), estimated_population bigint,
  estimated_survival_percent numeric(6,2), daily_growth_g numeric(10,4), weekly_growth_g numeric(10,4), fcr numeric(10,4),
  total_feed_cost numeric(14,2), total_application_cost numeric(14,2), seed_cost numeric(14,2), other_expenses numeric(14,2),
  total_expenditure numeric(14,2), estimated_stock_value numeric(16,2), rule_version integer,
  calculation_payload_json jsonb not null default '{}'::jsonb
);

create table public.buyer_profiles (
  id uuid primary key default gen_random_uuid(), user_id uuid not null unique references public.profiles(id) on delete cascade,
  company_name text not null, mobile text not null, location text, supports_vannamei boolean not null default true,
  supports_tiger boolean not null default false, payment_type public.payment_type not null default 'SPOT',
  verification_status public.verification_status not null default 'UNVERIFIED', rating numeric(3,2),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.buyer_prices (
  id uuid primary key default gen_random_uuid(), buyer_id uuid not null references public.buyer_profiles(id) on delete cascade,
  species public.species not null, count_value numeric(10,2) not null check(count_value>0), price_per_kg numeric(12,2) check(price_per_kg>=0),
  price_date date not null, remarks text, is_available boolean not null default true, published_at timestamptz,
  status text not null default 'DRAFT' check(status in ('DRAFT','PUBLISHED')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(buyer_id,species,count_value,price_date)
);

create table public.buyer_deals (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id), farmer_user_id uuid not null references public.profiles(id),
  buyer_id uuid not null references public.buyer_profiles(id), species public.species not null, expected_count numeric(10,2),
  indicative_price numeric(12,2), payment_type public.payment_type not null, status public.deal_status not null default 'REQUESTED',
  farmer_accepted_at timestamptz, buyer_accepted_at timestamptz, withdrawn_at timestamptz, withdrawn_by uuid references public.profiles(id), notes text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index one_active_buyer_deal_per_pond on public.buyer_deals(pond_id)
where status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED');

create table public.harvests (
  id uuid primary key default gen_random_uuid(), pond_id uuid not null references public.ponds(id), deal_id uuid references public.buyer_deals(id),
  harvest_date date not null, status public.harvest_status not null default 'OPEN', created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), completed_at timestamptz
);
create table public.harvest_submissions (
  id uuid primary key default gen_random_uuid(), harvest_id uuid not null references public.harvests(id) on delete cascade,
  party_type public.party_type not null, party_user_id uuid not null references public.profiles(id), count_value numeric(10,2) not null check(count_value>0),
  weight_kg numeric(14,3) not null check(weight_kg>0), price_per_kg numeric(12,2) not null check(price_per_kg>0), notes text,
  revision integer not null default 1, submitted_at timestamptz not null default now(), superseded_at timestamptz
);
create unique index one_current_harvest_submission_per_party on public.harvest_submissions(harvest_id,party_type) where superseded_at is null;
create table public.harvest_finalizations (
  harvest_id uuid primary key references public.harvests(id) on delete cascade, final_count numeric(10,2) not null,
  final_weight_kg numeric(14,3) not null, final_price_per_kg numeric(12,2) not null,
  revenue numeric(16,2) generated always as (round(final_weight_kg * final_price_per_kg,2)) stored,
  farmer_final_accepted_at timestamptz, buyer_final_accepted_at timestamptz, completed_at timestamptz
);

create table public.hatchery_profiles (
  id uuid primary key default gen_random_uuid(), user_id uuid not null unique references public.profiles(id) on delete cascade,
  company_name text not null, mobile text not null, location text, verification_status public.verification_status not null default 'UNVERIFIED',
  rating numeric(3,2), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.hatchery_species_availability (
  id uuid primary key default gen_random_uuid(), hatchery_id uuid not null references public.hatchery_profiles(id) on delete cascade,
  species public.species not null, is_available boolean not null default false, quantity_available bigint, updated_at timestamptz not null default now(),
  unique(hatchery_id,species)
);
create table public.seed_agreements (
  id uuid primary key default gen_random_uuid(), hatchery_id uuid not null references public.hatchery_profiles(id), farmer_user_id uuid not null references public.profiles(id),
  species public.species not null, purchase_date date not null, purchased_seed bigint not null check(purchased_seed>=0), bonus_seed bigint not null default 0 check(bonus_seed>=0),
  price_per_seed numeric(14,6) check(price_per_seed>=0), pricing_unit text not null default 'PER_PL', total_packets integer check(total_packets>=0),
  seed_per_packet bigint check(seed_per_packet>=0), batch_lot text, notes text, farmer_accepted_at timestamptz, hatchery_accepted_at timestamptz,
  status public.agreement_status not null default 'PENDING', created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.seed_pond_allocations (
  id uuid primary key default gen_random_uuid(), seed_agreement_id uuid not null references public.seed_agreements(id) on delete cascade,
  pond_id uuid not null references public.ponds(id), quantity_allocated bigint not null check(quantity_allocated>0), created_at timestamptz not null default now(),
  unique(seed_agreement_id,pond_id)
);

create table public.reviews (
  id uuid primary key default gen_random_uuid(), reviewer_user_id uuid not null references public.profiles(id),
  subject_type public.review_subject_type not null, subject_id uuid not null, source_transaction_type text not null, source_transaction_id uuid not null,
  rating integer not null check(rating between 1 and 5), review_text text, dimensions jsonb not null default '{}'::jsonb,
  status public.review_status not null default 'PUBLISHED', created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(reviewer_user_id,source_transaction_type,source_transaction_id)
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null, title text not null, body text not null, entity_type text, entity_id uuid, read_at timestamptz, created_at timestamptz not null default now()
);
create table public.audit_logs (
  id uuid primary key default gen_random_uuid(), actor_user_id uuid references public.profiles(id), action text not null,
  entity_type text not null, entity_id uuid, before_json jsonb, after_json jsonb, request_metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.platform_settings (
  id boolean primary key default true check(id),
  max_count_age_days integer not null default 8 check(max_count_age_days between 1 and 30),
  feed_average_days integer not null default 3 check(feed_average_days between 1 and 14),
  feature_flags jsonb not null default '{"buyerMarketplace":true,"hatcheries":true,"workerAccounts":false,"advancedPnl":false}'::jsonb,
  updated_by uuid references public.profiles(id),
  updated_at timestamptz not null default now()
);
insert into public.platform_settings(id) values(true) on conflict do nothing;

-- Access helper functions are SECURITY DEFINER and search_path pinned.
create or replace function public.is_platform_admin() returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.profiles p where p.id=auth.uid() and p.user_type='ADMIN' and p.status='ACTIVE');
$$;

create or replace function public.set_initial_user_type(p_type public.user_type) returns public.profiles language plpgsql security definer set search_path=public as $$
declare v public.profiles;
begin
  if p_type='ADMIN' then raise exception 'Admin role cannot be self-assigned' using errcode='42501'; end if;
  select * into v from public.profiles where id=auth.uid() for update;
  if not found then raise exception 'Profile not found'; end if;
  if exists(select 1 from public.farms where owner_user_id=auth.uid())
     or exists(select 1 from public.buyer_profiles where user_id=auth.uid())
     or exists(select 1 from public.hatchery_profiles where user_id=auth.uid()) then
    raise exception 'Role is locked after business setup';
  end if;
  update public.profiles set user_type=p_type where id=auth.uid() returning * into v;
  return v;
end $$;

create or replace function public.is_farm_member(p_farm uuid) returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.farms f where f.id=p_farm and f.owner_user_id=auth.uid())
  or exists(select 1 from public.farm_members fm where fm.farm_id=p_farm and fm.user_id=auth.uid() and fm.status='ACTIVE');
$$;
create or replace function public.can_access_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE'
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or a.pond_id=p.id)
    ))
  );
$$;
create or replace function public.can_write_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.role in ('MANAGER','WORKER')
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or (a.pond_id=p.id and a.permission_level='WRITE'))
    ))
  );
$$;


create or replace function public.can_view_marketplace() returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.farms f where f.owner_user_id=auth.uid() and f.archived_at is null)
  or exists(select 1 from public.farm_members fm where fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_market=true);
$$;

create or replace function public.can_view_pond_financials(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond and f.owner_user_id=auth.uid())
  or exists(select 1 from public.ponds p join public.farm_members fm on fm.farm_id=p.farm_id where p.id=p_pond and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_financials=true);
$$;

create or replace function public.get_pond_financials(p_pond uuid)
returns table(feed_cost numeric,application_cost numeric,other_expenses numeric,total_expenditure numeric,estimated_stock_value numeric)
language plpgsql stable security definer set search_path=public as $$
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then raise exception 'Financial access not granted' using errcode='42501'; end if;
  return query
  with f as (select coalesce(sum(cost_snapshot),0)::numeric v from public.pond_feed_entries where pond_id=p_pond),
       a as (select coalesce(sum(amount),0)::numeric v from public.pond_application_entries where pond_id=p_pond),
       o as (select coalesce(sum(amount),0)::numeric v from public.manual_expenses where pond_id=p_pond),
       m as (select pms.estimated_stock_value from public.pond_metric_snapshots pms where pms.pond_id=p_pond order by calculated_at desc limit 1)
  select f.v,a.v,o.v,(f.v+a.v+o.v)::numeric,coalesce(m.estimated_stock_value,0)::numeric from f,a,o left join m on true;
end $$;

create or replace function public.get_pond_operational_metrics(p_pond uuid)
returns table(calculated_at timestamptz,latest_count_sample_id uuid,feed_window_days integer,average_daily_feed_kg numeric,estimated_biomass_kg numeric,estimated_population bigint,estimated_survival_percent numeric,daily_growth_g numeric,weekly_growth_g numeric,fcr numeric,rule_version integer,calculation_payload_json jsonb)
language plpgsql stable security definer set search_path=public as $$
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then raise exception 'Pond access not granted' using errcode='42501'; end if;
  return query select m.calculated_at,m.latest_count_sample_id,m.feed_window_days,m.average_daily_feed_kg,m.estimated_biomass_kg,m.estimated_population,m.estimated_survival_percent,m.daily_growth_g,m.weekly_growth_g,m.fcr,m.rule_version,m.calculation_payload_json
  from public.pond_metric_snapshots m where m.pond_id=p_pond order by m.calculated_at desc limit 1;
end $$;

create or replace function public.create_farm_invitation(
  p_farm_id uuid,p_mobile text,p_role public.member_role,p_pond_ids uuid[] default '{}'::uuid[],
  p_permission_level text default 'WRITE',p_can_view_financials boolean default false,p_can_view_market boolean default false
) returns public.farm_invitations language plpgsql security definer set search_path=public as $$
declare v public.farm_invitations;
begin
  if p_role='OWNER' then raise exception 'Owner invitations are not supported'; end if;
  if not exists(select 1 from public.farms f where f.id=p_farm_id and f.owner_user_id=auth.uid()) then raise exception 'Farm owner required' using errcode='42501'; end if;
  if p_mobile is null or length(regexp_replace(p_mobile,'[^0-9+]','','g'))<8 then raise exception 'Valid mobile number required'; end if;
  if exists(select 1 from unnest(p_pond_ids) x where not exists(select 1 from public.ponds p where p.id=x and p.farm_id=p_farm_id)) then raise exception 'Invitation contains a pond outside this farm'; end if;
  insert into public.farm_invitations(farm_id,mobile,role,pond_ids,permission_level,can_view_financials,can_view_market,invited_by)
  values(p_farm_id,regexp_replace(p_mobile,'[^0-9+]','','g'),p_role,p_pond_ids,p_permission_level,p_can_view_financials,p_can_view_market,auth.uid()) returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CREATED','farm_invitation',v.id,to_jsonb(v));
  return v;
end $$;

create or replace function public.claim_farm_invitation(p_invite_code text) returns public.farm_members language plpgsql security definer set search_path=public as $$
declare v_i public.farm_invitations; v_p public.profiles; v_m public.farm_members; v_pond uuid;
begin
  select * into v_p from public.profiles where id=auth.uid();
  select * into v_i from public.farm_invitations where invite_code=lower(trim(p_invite_code)) for update;
  if not found or v_i.status<>'PENDING' then raise exception 'Invitation is invalid or no longer active'; end if;
  if v_i.expires_at<now() then update public.farm_invitations set status='EXPIRED' where id=v_i.id; raise exception 'Invitation has expired'; end if;
  if regexp_replace(coalesce(v_p.mobile,''),'[^0-9+]','','g')<>v_i.mobile then raise exception 'Sign in with the mobile number that received this invitation' using errcode='42501'; end if;
  insert into public.farm_members(farm_id,user_id,role,can_view_financials,can_view_market,status,invited_by,joined_at)
  values(v_i.farm_id,auth.uid(),v_i.role,v_i.can_view_financials,v_i.can_view_market,'ACTIVE',v_i.invited_by,now())
  on conflict(farm_id,user_id) do update set role=excluded.role,can_view_financials=excluded.can_view_financials,can_view_market=excluded.can_view_market,status='ACTIVE',joined_at=now()
  returning * into v_m;
  if cardinality(v_i.pond_ids)>0 then
    foreach v_pond in array v_i.pond_ids loop
      insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values(v_m.id,v_pond,v_i.permission_level)
      on conflict(farm_member_id,pond_id) do update set permission_level=excluded.permission_level;
    end loop;
  end if;
  update public.farm_invitations set status='CLAIMED',claimed_by=auth.uid(),claimed_at=now() where id=v_i.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CLAIMED','farm_member',v_m.id,to_jsonb(v_m));
  return v_m;
end $$;

-- Trigger timestamps.
do $$ declare t text; begin
  foreach t in array array['profiles','farms','farm_members','farm_invitations','ponds','feed_products','application_catalog_items','pond_feed_entries','pond_application_entries','count_samples','buyer_profiles','buyer_prices','buyer_deals','harvests','hatchery_profiles','seed_agreements','reviews'] loop
    execute format('create trigger %I_set_updated_at before update on public.%I for each row execute function public.set_updated_at()', t, t);
  end loop;
end $$;

-- Critical transactional RPCs.
-- Feed writes go through a server function so the client cannot choose accounting snapshots.
create or replace function public.record_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer,
  p_feed_product_id uuid,
  p_quantity_kg numeric,
  p_session_label text default null,
  p_idempotency_key uuid default gen_random_uuid()
) returns public.pond_feed_entries language plpgsql security definer set search_path=public as $$
declare v_entry public.pond_feed_entries; v_price numeric; v_existing public.pond_feed_entries;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  if p_feed_date > current_date then raise exception 'Feed date cannot be in the future'; end if;
  if p_session_number <= 0 or p_quantity_kg <= 0 then raise exception 'Session and quantity must be positive'; end if;

  select * into v_existing from public.pond_feed_entries
  where pond_id=p_pond_id and feed_date=p_feed_date and session_number=p_session_number for update;

  if found and v_existing.feed_product_id=p_feed_product_id then
    v_price := v_existing.unit_price_snapshot;
  else
    select fp.price_per_kg into v_price
    from public.feed_prices fp
    where fp.feed_product_id=p_feed_product_id
      and fp.effective_from <= (p_feed_date::timestamp + interval '23 hours 59 minutes 59 seconds')
      and (fp.effective_to is null or fp.effective_to > p_feed_date::timestamp)
    order by fp.effective_from desc limit 1;
    if v_price is null then raise exception 'No effective feed price exists for this product/date'; end if;
  end if;

  insert into public.pond_feed_entries(
    pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,entered_by,client_idempotency_key
  ) values(
    p_pond_id,p_feed_date,p_session_number,p_session_label,p_feed_product_id,p_quantity_kg,v_price,auth.uid(),p_idempotency_key
  )
  on conflict(pond_id,feed_date,session_number) do update set
    session_label=excluded.session_label,
    feed_product_id=excluded.feed_product_id,
    quantity_kg=excluded.quantity_kg,
    unit_price_snapshot=v_price,
    entered_by=auth.uid(),
    updated_at=now()
  returning * into v_entry;

  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
  values(auth.uid(),case when v_existing.id is null then 'FEED_RECORDED' else 'FEED_CORRECTED' end,'pond_feed_entry',v_entry.id,to_jsonb(v_entry));
  return v_entry;
end $$;

create or replace function public.create_buyer_deal(
  p_pond_id uuid, p_buyer_id uuid, p_expected_count numeric, p_indicative_price numeric, p_payment_type public.payment_type, p_notes text default null
) returns public.buyer_deals language plpgsql security definer set search_path=public as $$
declare v_pond public.ponds; v_deal public.buyer_deals; v_buyer public.buyer_profiles;
begin
  if not exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond_id and f.owner_user_id=auth.uid()) then raise exception 'Only the farm owner can create a buyer commitment' using errcode='42501'; end if;
  if p_expected_count is null or p_expected_count<=0 or p_indicative_price is null or p_indicative_price<=0 then raise exception 'Expected count and indicative price must be positive'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_pond_id::text,0));
  if exists(select 1 from public.buyer_deals where pond_id=p_pond_id and status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED')) then
    raise exception 'This pond already has an active buyer commitment' using errcode='23505';
  end if;
  select * into v_pond from public.ponds where id=p_pond_id and status='ACTIVE';
  if not found then raise exception 'Active pond not found'; end if;
  select * into v_buyer from public.buyer_profiles where id=p_buyer_id and verification_status='VERIFIED';
  if not found then raise exception 'Verified buyer not found'; end if;
  if (v_pond.species='VANNAMEI' and not v_buyer.supports_vannamei) or (v_pond.species='TIGER' and not v_buyer.supports_tiger) then
    raise exception 'Buyer does not purchase this pond species';
  end if;
  insert into public.buyer_deals(pond_id,farmer_user_id,buyer_id,species,expected_count,indicative_price,payment_type,status,farmer_accepted_at,notes)
  values(p_pond_id,auth.uid(),p_buyer_id,v_pond.species,p_expected_count,p_indicative_price,p_payment_type,'REQUESTED',now(),p_notes)
  returning * into v_deal;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'DEAL_REQUESTED','buyer_deal',v_deal.id,to_jsonb(v_deal));
  return v_deal;
end $$;

create or replace function public.respond_to_buyer_deal(p_deal_id uuid, p_accept boolean) returns public.buyer_deals language plpgsql security definer set search_path=public as $$
declare v_deal public.buyer_deals; v_buyer uuid;
begin
  select id into v_buyer from public.buyer_profiles where user_id=auth.uid();
  select * into v_deal from public.buyer_deals where id=p_deal_id for update;
  if not found or v_deal.buyer_id is distinct from v_buyer then raise exception 'Deal not found or unauthorized' using errcode='42501'; end if;
  if v_deal.status <> 'REQUESTED' then raise exception 'Deal is no longer awaiting response'; end if;
  update public.buyer_deals set status=case when p_accept then 'CONFIRMED'::public.deal_status else 'DECLINED'::public.deal_status end,
    buyer_accepted_at=case when p_accept then now() else null end where id=p_deal_id returning * into v_deal;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),case when p_accept then 'DEAL_ACCEPTED' else 'DEAL_DECLINED' end,'buyer_deal',v_deal.id,to_jsonb(v_deal));
  return v_deal;
end $$;

create or replace function public.withdraw_buyer_deal(p_deal_id uuid) returns public.buyer_deals language plpgsql security definer set search_path=public as $$
declare v_deal public.buyer_deals;
begin
  select * into v_deal from public.buyer_deals where id=p_deal_id for update;
  if not found or v_deal.farmer_user_id<>auth.uid() then raise exception 'Deal not found or unauthorized' using errcode='42501'; end if;
  if v_deal.status not in ('REQUESTED','CONFIRMED') then raise exception 'Deal cannot be withdrawn in its current state'; end if;
  update public.buyer_deals set status='WITHDRAWN',withdrawn_at=now(),withdrawn_by=auth.uid() where id=p_deal_id returning * into v_deal;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'DEAL_WITHDRAWN','buyer_deal',v_deal.id,to_jsonb(v_deal));
  return v_deal;
end $$;

create or replace function public.submit_harvest(
  p_harvest_id uuid,p_count numeric,p_weight_kg numeric,p_price_per_kg numeric,p_notes text default null
) returns public.harvests language plpgsql security definer set search_path=public as $$
declare v_h public.harvests; v_deal public.buyer_deals; v_party public.party_type; v_other public.harvest_submissions; v_current public.harvest_submissions;
begin
  if p_count<=0 or p_weight_kg<=0 or p_price_per_kg<=0 then raise exception 'Count, weight and price must be positive'; end if;
  select * into v_h from public.harvests where id=p_harvest_id for update;
  select * into v_deal from public.buyer_deals where id=v_h.deal_id;
  if v_deal.farmer_user_id=auth.uid() then v_party='FARMER';
  elsif exists(select 1 from public.buyer_profiles b where b.id=v_deal.buyer_id and b.user_id=auth.uid()) then v_party='BUYER';
  else raise exception 'Not a harvest participant' using errcode='42501'; end if;
  select * into v_current from public.harvest_submissions where harvest_id=p_harvest_id and party_type=v_party and superseded_at is null for update;
  if found then update public.harvest_submissions set superseded_at=now() where id=v_current.id; end if;
  insert into public.harvest_submissions(harvest_id,party_type,party_user_id,count_value,weight_kg,price_per_kg,notes,revision)
    values(p_harvest_id,v_party,auth.uid(),p_count,p_weight_kg,p_price_per_kg,p_notes,coalesce(v_current.revision,0)+1);
  select * into v_other from public.harvest_submissions where harvest_id=p_harvest_id and party_type<>v_party and superseded_at is null;
  if not found then update public.harvests set status='AWAITING_OTHER_PARTY' where id=p_harvest_id returning * into v_h;
  elsif v_other.count_value=p_count and v_other.weight_kg=p_weight_kg and v_other.price_per_kg=p_price_per_kg then
    update public.harvests set status='MATCHED' where id=p_harvest_id returning * into v_h;
    insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg) values(p_harvest_id,p_count,p_weight_kg,p_price_per_kg)
      on conflict(harvest_id) do update set final_count=excluded.final_count,final_weight_kg=excluded.final_weight_kg,final_price_per_kg=excluded.final_price_per_kg;
  else update public.harvests set status='MISMATCH' where id=p_harvest_id returning * into v_h; end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'HARVEST_SUBMITTED','harvest',v_h.id,to_jsonb(v_h));
  return v_h;
end $$;

create or replace function public.accept_harvest_finalization(p_harvest_id uuid) returns public.harvests language plpgsql security definer set search_path=public as $$
declare v_h public.harvests; v_d public.buyer_deals; v_f public.harvest_finalizations; v_is_farmer boolean; v_is_buyer boolean;
begin
  select * into v_h from public.harvests where id=p_harvest_id for update;
  if v_h.status<>'MATCHED' then raise exception 'Harvest details are not matched'; end if;
  select * into v_d from public.buyer_deals where id=v_h.deal_id;
  v_is_farmer := v_d.farmer_user_id=auth.uid();
  v_is_buyer := exists(select 1 from public.buyer_profiles where id=v_d.buyer_id and user_id=auth.uid());
  if not (v_is_farmer or v_is_buyer) then raise exception 'Not authorized' using errcode='42501'; end if;
  update public.harvest_finalizations set
    farmer_final_accepted_at=case when v_is_farmer then coalesce(farmer_final_accepted_at,now()) else farmer_final_accepted_at end,
    buyer_final_accepted_at=case when v_is_buyer then coalesce(buyer_final_accepted_at,now()) else buyer_final_accepted_at end
    where harvest_id=p_harvest_id returning * into v_f;
  if v_f.farmer_final_accepted_at is not null and v_f.buyer_final_accepted_at is not null then
    update public.harvest_finalizations set completed_at=now() where harvest_id=p_harvest_id;
    update public.harvests set status='COMPLETED',completed_at=now() where id=p_harvest_id returning * into v_h;
    update public.buyer_deals set status='COMPLETED' where id=v_h.deal_id;
  end if;
  return v_h;
end $$;

create or replace function public.confirm_seed_agreement(p_agreement_id uuid) returns public.seed_agreements language plpgsql security definer set search_path=public as $$
declare v_a public.seed_agreements; v_is_farmer boolean; v_is_hatchery boolean;
begin
  select * into v_a from public.seed_agreements where id=p_agreement_id for update;
  v_is_farmer:=v_a.farmer_user_id=auth.uid();
  v_is_hatchery:=exists(select 1 from public.hatchery_profiles h where h.id=v_a.hatchery_id and h.user_id=auth.uid());
  if not (v_is_farmer or v_is_hatchery) then raise exception 'Not authorized' using errcode='42501'; end if;
  update public.seed_agreements set
    farmer_accepted_at=case when v_is_farmer then coalesce(farmer_accepted_at,now()) else farmer_accepted_at end,
    hatchery_accepted_at=case when v_is_hatchery then coalesce(hatchery_accepted_at,now()) else hatchery_accepted_at end
  where id=p_agreement_id returning * into v_a;
  if v_a.farmer_accepted_at is not null and v_a.hatchery_accepted_at is not null then
    update public.seed_agreements set status='CONFIRMED' where id=p_agreement_id returning * into v_a;
  end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'SEED_AGREEMENT_CONFIRMED','seed_agreement',v_a.id,to_jsonb(v_a));
  return v_a;
end $$;


create or replace function public.start_harvest(p_deal_id uuid, p_harvest_date date default current_date) returns public.harvests language plpgsql security definer set search_path=public as $$
declare v_d public.buyer_deals; v_h public.harvests; v_authorized boolean;
begin
  select * into v_d from public.buyer_deals where id=p_deal_id for update;
  if not found or v_d.status<>'CONFIRMED' then raise exception 'Confirmed deal required'; end if;
  v_authorized := v_d.farmer_user_id=auth.uid() or exists(select 1 from public.buyer_profiles b where b.id=v_d.buyer_id and b.user_id=auth.uid());
  if not v_authorized then raise exception 'Not authorized' using errcode='42501'; end if;
  select * into v_h from public.harvests where deal_id=p_deal_id and status<>'COMPLETED' order by created_at desc limit 1;
  if found then return v_h; end if;
  insert into public.harvests(pond_id,deal_id,harvest_date) values(v_d.pond_id,p_deal_id,p_harvest_date) returning * into v_h;
  update public.buyer_deals set status='HARVESTING' where id=p_deal_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'HARVEST_STARTED','harvest',v_h.id,to_jsonb(v_h));
  return v_h;
end $$;

create or replace function public.create_seed_agreement(
 p_hatchery_id uuid,p_species public.species,p_purchase_date date,p_purchased_seed bigint,p_bonus_seed bigint,
 p_price_per_seed numeric,p_pricing_unit text,p_total_packets integer default null,p_seed_per_packet bigint default null,p_batch_lot text default null,p_notes text default null
) returns public.seed_agreements language plpgsql security definer set search_path=public as $$
declare v public.seed_agreements;
begin
  if not exists(select 1 from public.farms f where f.owner_user_id=auth.uid() and f.archived_at is null) then raise exception 'Only a farm owner can create a seed agreement' using errcode='42501'; end if;
  if p_purchased_seed<0 or p_bonus_seed<0 then raise exception 'Seed quantities cannot be negative'; end if;
  if p_price_per_seed is not null and p_price_per_seed<0 then raise exception 'Price cannot be negative'; end if;
  insert into public.seed_agreements(hatchery_id,farmer_user_id,species,purchase_date,purchased_seed,bonus_seed,price_per_seed,pricing_unit,total_packets,seed_per_packet,batch_lot,notes,farmer_accepted_at,status)
  values(p_hatchery_id,auth.uid(),p_species,p_purchase_date,p_purchased_seed,p_bonus_seed,p_price_per_seed,p_pricing_unit,p_total_packets,p_seed_per_packet,p_batch_lot,p_notes,now(),'PENDING') returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'SEED_AGREEMENT_CREATED','seed_agreement',v.id,to_jsonb(v));
  return v;
end $$;

create or replace function public.allocate_seed_to_pond(p_agreement_id uuid,p_pond_id uuid,p_quantity bigint) returns public.seed_pond_allocations language plpgsql security definer set search_path=public as $$
declare v_a public.seed_agreements; v_alloc public.seed_pond_allocations; v_used bigint;
begin
  if p_quantity<=0 then raise exception 'Allocation must be positive'; end if;
  select * into v_a from public.seed_agreements where id=p_agreement_id for update;
  if not found or v_a.farmer_user_id<>auth.uid() or v_a.status<>'CONFIRMED' then raise exception 'Confirmed farmer agreement required' using errcode='42501'; end if;
  if not exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond_id and f.owner_user_id=v_a.farmer_user_id and f.owner_user_id=auth.uid()) then raise exception 'Pond must belong to the agreement farmer' using errcode='42501'; end if;
  select coalesce(sum(quantity_allocated),0) into v_used from public.seed_pond_allocations where seed_agreement_id=p_agreement_id and pond_id<>p_pond_id;
  if v_used+p_quantity > v_a.purchased_seed+v_a.bonus_seed then raise exception 'Allocation exceeds received seed'; end if;
  insert into public.seed_pond_allocations(seed_agreement_id,pond_id,quantity_allocated) values(p_agreement_id,p_pond_id,p_quantity)
  on conflict(seed_agreement_id,pond_id) do update set quantity_allocated=excluded.quantity_allocated returning * into v_alloc;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'SEED_ALLOCATED_TO_POND','seed_pond_allocation',v_alloc.id,to_jsonb(v_alloc));
  return v_alloc;
end $$;

create or replace function public.submit_review(
 p_subject_type public.review_subject_type,p_subject_id uuid,p_source_transaction_type text,p_source_transaction_id uuid,p_rating integer,p_review_text text default null,p_dimensions jsonb default '{}'::jsonb
) returns public.reviews language plpgsql security definer set search_path=public as $$
declare eligible boolean:=false; v public.reviews;
begin
  if p_rating<1 or p_rating>5 then raise exception 'Rating must be 1–5'; end if;
  if p_subject_type='BUYER' and p_source_transaction_type='HARVEST' then
    select exists(select 1 from public.harvests h join public.buyer_deals d on d.id=h.deal_id where h.id=p_source_transaction_id and h.status='COMPLETED' and d.farmer_user_id=auth.uid() and d.buyer_id=p_subject_id) into eligible;
  elsif p_subject_type='HATCHERY' and p_source_transaction_type='SEED_AGREEMENT' then
    select exists(select 1 from public.seed_agreements a where a.id=p_source_transaction_id and a.status='CONFIRMED' and a.farmer_user_id=auth.uid() and a.hatchery_id=p_subject_id) into eligible;
  end if;
  if not eligible then raise exception 'A completed qualifying transaction is required to review this business' using errcode='42501'; end if;
  insert into public.reviews(reviewer_user_id,subject_type,subject_id,source_transaction_type,source_transaction_id,rating,review_text,dimensions)
  values(auth.uid(),p_subject_type,p_subject_id,p_source_transaction_type,p_source_transaction_id,p_rating,p_review_text,p_dimensions)
  on conflict(reviewer_user_id,source_transaction_type,source_transaction_id) do update set rating=excluded.rating,review_text=excluded.review_text,dimensions=excluded.dimensions,updated_at=now()
  returning * into v;
  return v;
end $$;

create or replace function public.moderate_review(p_review_id uuid,p_status public.review_status) returns public.reviews language plpgsql security definer set search_path=public as $$
declare v public.reviews;
begin
  if not public.is_platform_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  update public.reviews set status=p_status where id=p_review_id returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'REVIEW_MODERATED','review',v.id,to_jsonb(v));
  return v;
end $$;

create or replace function public.update_platform_settings(p_max_count_age_days integer,p_feed_average_days integer,p_feature_flags jsonb) returns public.platform_settings language plpgsql security definer set search_path=public as $$
declare v_before public.platform_settings; v_after public.platform_settings;
begin
  if not public.is_platform_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if p_max_count_age_days not between 1 and 30 or p_feed_average_days not between 1 and 14 then raise exception 'Settings are outside allowed bounds'; end if;
  select * into v_before from public.platform_settings where id=true for update;
  update public.platform_settings set max_count_age_days=p_max_count_age_days,feed_average_days=p_feed_average_days,feature_flags=coalesce(p_feature_flags,'{}'::jsonb),updated_by=auth.uid(),updated_at=now() where id=true returning * into v_after;
  insert into public.audit_logs(actor_user_id,action,entity_type,before_json,after_json) values(auth.uid(),'PLATFORM_SETTINGS_UPDATED','platform_settings',to_jsonb(v_before),to_jsonb(v_after));
  return v_after;
end $$;

-- RLS: enable on every exposed business table.
do $$ declare t text; begin
  foreach t in array array['profiles','farms','farm_members','farm_invitations','ponds','farm_member_pond_access','feed_products','feed_prices','application_catalog_items','pond_feed_entries','pond_application_entries','count_samples','manual_expenses','feed_rules','reference_shrimp_prices','pond_metric_snapshots','buyer_profiles','buyer_prices','buyer_deals','harvests','harvest_submissions','harvest_finalizations','hatchery_profiles','hatchery_species_availability','seed_agreements','seed_pond_allocations','reviews','notifications','audit_logs','platform_settings'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from anon, authenticated',t);
  end loop;
end $$;

-- Profiles.
grant select on public.profiles to authenticated;
grant update(full_name,mobile,preferred_language) on public.profiles to authenticated;
grant execute on function public.set_initial_user_type(public.user_type) to authenticated;
create policy profiles_self_select on public.profiles for select to authenticated using(id=auth.uid() or public.is_platform_admin());
create policy profiles_self_update on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());

-- Farm data.
grant select,insert,update on public.farms,public.farm_members,public.ponds,public.farm_member_pond_access to authenticated;
grant select on public.farm_invitations to authenticated;
grant execute on function public.create_farm_invitation(uuid,text,public.member_role,uuid[],text,boolean,boolean) to authenticated;
grant execute on function public.claim_farm_invitation(text) to authenticated;
create policy farms_member_select on public.farms for select to authenticated using(public.is_farm_member(id) or public.is_platform_admin());
create policy farms_owner_insert on public.farms for insert to authenticated with check(owner_user_id=auth.uid());
create policy farms_owner_update on public.farms for update to authenticated using(owner_user_id=auth.uid() or public.is_platform_admin());
create policy members_member_select on public.farm_members for select to authenticated using(public.is_farm_member(farm_id) or public.is_platform_admin());
create policy members_owner_write on public.farm_members for all to authenticated using(exists(select 1 from public.farms f where f.id=farm_id and f.owner_user_id=auth.uid()) or public.is_platform_admin()) with check(exists(select 1 from public.farms f where f.id=farm_id and f.owner_user_id=auth.uid()) or public.is_platform_admin());
create policy invitations_owner_select on public.farm_invitations for select to authenticated using(exists(select 1 from public.farms f where f.id=farm_id and f.owner_user_id=auth.uid()) or public.is_platform_admin());
create policy ponds_member_select on public.ponds for select to authenticated using(public.can_access_pond(id) or public.is_platform_admin());
create policy ponds_owner_insert on public.ponds for insert to authenticated with check(exists(select 1 from public.farms f where f.id=farm_id and f.owner_user_id=auth.uid()) or public.is_platform_admin());
create policy ponds_member_update on public.ponds for update to authenticated using(public.can_write_pond(id) or public.is_platform_admin());
create policy pond_access_member_select on public.farm_member_pond_access for select to authenticated using(exists(select 1 from public.farm_members fm where fm.id=farm_member_id and public.is_farm_member(fm.farm_id)) or public.is_platform_admin());
create policy pond_access_owner_write on public.farm_member_pond_access for all to authenticated using(exists(select 1 from public.farm_members fm join public.farms f on f.id=fm.farm_id where fm.id=farm_member_id and f.owner_user_id=auth.uid()) or public.is_platform_admin()) with check(exists(select 1 from public.farm_members fm join public.farms f on f.id=fm.farm_id where fm.id=farm_member_id and f.owner_user_id=auth.uid()) or public.is_platform_admin());

-- Operational pond records.
grant insert,update on public.pond_application_entries,public.count_samples,public.manual_expenses to authenticated;
grant execute on function public.record_feed(uuid,date,integer,uuid,numeric,text,uuid) to authenticated;
grant select(id,pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,entered_by,created_at,updated_at) on public.pond_feed_entries to authenticated;
grant select on public.pond_application_entries,public.count_samples,public.manual_expenses to authenticated;
create policy feed_member_select on public.pond_feed_entries for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin());
create policy apps_member_select on public.pond_application_entries for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin());
create policy apps_member_insert on public.pond_application_entries for insert to authenticated with check(public.can_write_pond(pond_id) and entered_by=auth.uid());
create policy apps_member_update on public.pond_application_entries for update to authenticated using(public.can_write_pond(pond_id));
create policy counts_member_select on public.count_samples for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin());
create policy counts_member_insert on public.count_samples for insert to authenticated with check(public.can_write_pond(pond_id) and entered_by=auth.uid());
create policy counts_member_update on public.count_samples for update to authenticated using(public.can_write_pond(pond_id));
create policy expenses_member_select on public.manual_expenses for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin());
create policy expenses_member_insert on public.manual_expenses for insert to authenticated with check(public.can_write_pond(pond_id) and entered_by=auth.uid());

-- Catalogs/reference data are readable authenticated; only admins can write platform values.
grant select on public.feed_products,public.feed_prices,public.feed_rules,public.reference_shrimp_prices to authenticated;
grant select,insert,update on public.application_catalog_items to authenticated;
create policy feed_products_read on public.feed_products for select to authenticated using(true);
create policy feed_prices_read on public.feed_prices for select to authenticated using(true);
create policy feed_rules_read on public.feed_rules for select to authenticated using(true);
create policy reference_prices_read on public.reference_shrimp_prices for select to authenticated using(true);
create policy app_catalog_read on public.application_catalog_items for select to authenticated using(scope='PLATFORM' or (farm_id is not null and public.is_farm_member(farm_id)) or public.is_platform_admin());
create policy app_catalog_farm_write on public.application_catalog_items for insert to authenticated with check((scope='FARM' and farm_id is not null and public.is_farm_member(farm_id) and created_by=auth.uid()) or public.is_platform_admin());

-- Metrics access follows pond authorization.
grant select on public.pond_metric_snapshots to authenticated;
create policy metrics_financial_select on public.pond_metric_snapshots for select to authenticated using(public.can_view_pond_financials(pond_id) or public.is_platform_admin());
grant execute on function public.get_pond_financials(uuid) to authenticated;
grant execute on function public.get_pond_operational_metrics(uuid) to authenticated;

-- Marketplace public-to-authenticated data.
grant select on public.buyer_profiles,public.buyer_prices,public.hatchery_profiles,public.hatchery_species_availability to authenticated;
grant insert,update on public.buyer_profiles,public.buyer_prices,public.hatchery_profiles,public.hatchery_species_availability to authenticated;
create policy buyers_read on public.buyer_profiles for select to authenticated using((verification_status<>'SUSPENDED' and (public.can_view_marketplace() or user_id=auth.uid())) or public.is_platform_admin());
create policy buyer_self_write on public.buyer_profiles for all to authenticated using(user_id=auth.uid() or public.is_platform_admin()) with check(user_id=auth.uid() or public.is_platform_admin());
create policy buyer_prices_read on public.buyer_prices for select to authenticated using((status='PUBLISHED' and public.can_view_marketplace()) or exists(select 1 from public.buyer_profiles b where b.id=buyer_id and b.user_id=auth.uid()) or public.is_platform_admin());
create policy buyer_prices_self_write on public.buyer_prices for all to authenticated using(exists(select 1 from public.buyer_profiles b where b.id=buyer_id and b.user_id=auth.uid()) or public.is_platform_admin()) with check(exists(select 1 from public.buyer_profiles b where b.id=buyer_id and b.user_id=auth.uid()) or public.is_platform_admin());
create policy hatcheries_read on public.hatchery_profiles for select to authenticated using((verification_status<>'SUSPENDED' and (public.can_view_marketplace() or user_id=auth.uid())) or public.is_platform_admin());
create policy hatchery_self_write on public.hatchery_profiles for all to authenticated using(user_id=auth.uid() or public.is_platform_admin()) with check(user_id=auth.uid() or public.is_platform_admin());
create policy hatch_availability_read on public.hatchery_species_availability for select to authenticated using(public.can_view_marketplace() or exists(select 1 from public.hatchery_profiles h where h.id=hatchery_id and h.user_id=auth.uid()) or public.is_platform_admin());
create policy hatch_availability_write on public.hatchery_species_availability for all to authenticated using(exists(select 1 from public.hatchery_profiles h where h.id=hatchery_id and h.user_id=auth.uid()) or public.is_platform_admin()) with check(exists(select 1 from public.hatchery_profiles h where h.id=hatchery_id and h.user_id=auth.uid()) or public.is_platform_admin());

-- Deals/harvest participants only. Direct insert/update is not granted: use RPCs for state transitions.
grant select on public.buyer_deals,public.harvests,public.harvest_submissions,public.harvest_finalizations to authenticated;
grant execute on function public.create_buyer_deal(uuid,uuid,numeric,numeric,public.payment_type,text) to authenticated;
grant execute on function public.respond_to_buyer_deal(uuid,boolean) to authenticated;
grant execute on function public.withdraw_buyer_deal(uuid) to authenticated;
grant execute on function public.submit_harvest(uuid,numeric,numeric,numeric,text) to authenticated;
grant execute on function public.accept_harvest_finalization(uuid) to authenticated;
grant execute on function public.start_harvest(uuid,date) to authenticated;
create policy deals_participants on public.buyer_deals for select to authenticated using(farmer_user_id=auth.uid() or exists(select 1 from public.buyer_profiles b where b.id=buyer_id and b.user_id=auth.uid()) or public.is_platform_admin());
create policy harvest_participants on public.harvests for select to authenticated using(exists(select 1 from public.buyer_deals d where d.id=deal_id and (d.farmer_user_id=auth.uid() or exists(select 1 from public.buyer_profiles b where b.id=d.buyer_id and b.user_id=auth.uid()))) or public.is_platform_admin());
create policy harvest_submissions_participants on public.harvest_submissions for select to authenticated using(exists(select 1 from public.harvests h join public.buyer_deals d on d.id=h.deal_id where h.id=harvest_id and (d.farmer_user_id=auth.uid() or exists(select 1 from public.buyer_profiles b where b.id=d.buyer_id and b.user_id=auth.uid()))) or public.is_platform_admin());
create policy harvest_final_participants on public.harvest_finalizations for select to authenticated using(exists(select 1 from public.harvests h join public.buyer_deals d on d.id=h.deal_id where h.id=harvest_id and (d.farmer_user_id=auth.uid() or exists(select 1 from public.buyer_profiles b where b.id=d.buyer_id and b.user_id=auth.uid()))) or public.is_platform_admin());

-- Seed agreements participants. Mutations through RPC.
grant select on public.seed_agreements,public.seed_pond_allocations to authenticated;
grant execute on function public.confirm_seed_agreement(uuid) to authenticated;
grant execute on function public.create_seed_agreement(uuid,public.species,date,bigint,bigint,numeric,text,integer,bigint,text,text) to authenticated;
grant execute on function public.allocate_seed_to_pond(uuid,uuid,bigint) to authenticated;
create policy seed_participants on public.seed_agreements for select to authenticated using(farmer_user_id=auth.uid() or exists(select 1 from public.hatchery_profiles h where h.id=hatchery_id and h.user_id=auth.uid()) or public.is_platform_admin());
create policy allocations_farmer on public.seed_pond_allocations for select to authenticated using(exists(select 1 from public.seed_agreements a where a.id=seed_agreement_id and (a.farmer_user_id=auth.uid() or exists(select 1 from public.hatchery_profiles h where h.id=a.hatchery_id and h.user_id=auth.uid()))) or public.is_platform_admin());

-- Reviews and notifications.
grant select on public.reviews to authenticated;
grant execute on function public.submit_review(public.review_subject_type,uuid,text,uuid,integer,text,jsonb) to authenticated;
grant execute on function public.moderate_review(uuid,public.review_status) to authenticated;
grant select,update on public.notifications to authenticated;
create policy reviews_read on public.reviews for select to authenticated using(status='PUBLISHED' or reviewer_user_id=auth.uid() or public.is_platform_admin());
create policy reviews_owner_update on public.reviews for update to authenticated using(reviewer_user_id=auth.uid() or public.is_platform_admin());
create policy notifications_self on public.notifications for select to authenticated using(user_id=auth.uid() or public.is_platform_admin());
create policy notifications_self_update on public.notifications for update to authenticated using(user_id=auth.uid());

-- Audit logs are admin-only through the client. Inserts happen through trusted functions/triggers.
grant select on public.audit_logs to authenticated;
create policy audit_admin_read on public.audit_logs for select to authenticated using(public.is_platform_admin());
grant select on public.platform_settings to authenticated;
grant execute on function public.update_platform_settings(integer,integer,jsonb) to authenticated;
create policy platform_settings_read on public.platform_settings for select to authenticated using(true);

-- Admin write policies for master data.
grant insert,update,delete on public.feed_products,public.feed_prices,public.feed_rules,public.reference_shrimp_prices to authenticated;
create policy feed_products_admin on public.feed_products for all to authenticated using(public.is_platform_admin()) with check(public.is_platform_admin());
create policy feed_prices_admin on public.feed_prices for all to authenticated using(public.is_platform_admin()) with check(public.is_platform_admin());
create policy feed_rules_admin on public.feed_rules for all to authenticated using(public.is_platform_admin()) with check(public.is_platform_admin());
create policy reference_prices_admin on public.reference_shrimp_prices for all to authenticated using(public.is_platform_admin()) with check(public.is_platform_admin());


-- Business logos: private write namespace per user; authenticated read for marketplace presentation.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('business-logos','business-logos',false,5242880,array['image/png','image/jpeg','image/webp'])
on conflict(id) do nothing;
create policy "business logos authenticated read" on storage.objects for select to authenticated using(bucket_id='business-logos');
create policy "business logos owner insert" on storage.objects for insert to authenticated with check(bucket_id='business-logos' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "business logos owner update" on storage.objects for update to authenticated using(bucket_id='business-logos' and (storage.foldername(name))[1]=auth.uid()::text) with check(bucket_id='business-logos' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "business logos owner delete" on storage.objects for delete to authenticated using(bucket_id='business-logos' and (storage.foldername(name))[1]=auth.uid()::text);

-- Core indexes.
create index idx_ponds_farm_status on public.ponds(farm_id,status);
create index idx_feed_pond_date on public.pond_feed_entries(pond_id,feed_date desc);
create index idx_apps_pond_date on public.pond_application_entries(pond_id,application_date desc);
create index idx_counts_pond_date on public.count_samples(pond_id,sample_date desc);
create index idx_metrics_pond_date on public.pond_metric_snapshots(pond_id,calculated_at desc);
create index idx_buyer_prices_lookup on public.buyer_prices(species,count_value,price_date desc) where status='PUBLISHED';
create index idx_deals_buyer_status on public.buyer_deals(buyer_id,status);
create index idx_notifications_user_date on public.notifications(user_id,created_at desc);
create index idx_audit_date on public.audit_logs(created_at desc);
