-- Hatchery onboarding is an application reviewed by a platform admin.
-- Only an approved profile is visible in the farmer marketplace.
create type public.hatchery_join_status as enum ('PENDING','APPROVED','REJECTED');

create table public.hatchery_join_requests (
  id uuid primary key default gen_random_uuid(),
  applicant_user_id uuid not null unique references public.profiles(id) on delete cascade,
  hatchery_name text not null,
  contact_person text not null,
  mobile text not null,
  location text not null,
  full_address text,
  registration_number text,
  supports_vannamei boolean not null default true,
  supports_tiger boolean not null default false,
  applicant_notes text,
  status public.hatchery_join_status not null default 'PENDING',
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  review_note text,
  updated_at timestamptz not null default now(),
  check (supports_vannamei or supports_tiger)
);

alter table public.hatchery_join_requests enable row level security;
revoke all on public.hatchery_join_requests from anon, authenticated;
grant select on public.hatchery_join_requests to authenticated;
create policy hatchery_join_request_read on public.hatchery_join_requests
  for select to authenticated
  using (applicant_user_id=auth.uid() or public.is_platform_admin());

-- Preserve previously submitted, unverified hatchery profiles as pending applications.
insert into public.hatchery_join_requests(
  applicant_user_id,hatchery_name,contact_person,mobile,location,
  supports_vannamei,supports_tiger,status,submitted_at,updated_at
)
select h.user_id,h.company_name,coalesce(nullif(trim(p.full_name),''),h.company_name),h.mobile,
  coalesce(nullif(trim(h.location),''),'Location not supplied'),
  coalesce((select bool_or(a.is_available) from public.hatchery_species_availability a where a.hatchery_id=h.id and a.species='VANNAMEI'),true),
  coalesce((select bool_or(a.is_available) from public.hatchery_species_availability a where a.hatchery_id=h.id and a.species='TIGER'),false),
  'PENDING',h.created_at,h.updated_at
from public.hatchery_profiles h
join public.profiles p on p.id=h.user_id
where h.verification_status in ('UNVERIFIED','PENDING')
on conflict (applicant_user_id) do nothing;

create function public.submit_hatchery_join_request(
  p_hatchery_name text,
  p_contact_person text,
  p_mobile text,
  p_location text,
  p_full_address text default null,
  p_registration_number text default null,
  p_supports_vannamei boolean default true,
  p_supports_tiger boolean default false,
  p_notes text default null
) returns uuid
language plpgsql security definer set search_path='' as $$
declare v public.hatchery_join_requests; v_profile public.profiles;
begin
  select * into v_profile from public.profiles where id=auth.uid() and user_type='HATCHERY' and status='ACTIVE';
  if not found then raise exception 'Only an active hatchery account can apply' using errcode='42501'; end if;
  if exists(select 1 from public.hatchery_profiles where user_id=auth.uid() and verification_status='VERIFIED') then
    raise exception 'This hatchery is already approved';
  end if;
  if nullif(trim(p_hatchery_name),'') is null or length(trim(p_hatchery_name))>140
    or nullif(trim(p_contact_person),'') is null or length(trim(p_contact_person))>120
    or nullif(trim(p_mobile),'') is null or length(trim(p_mobile)) not between 8 and 20
    or nullif(trim(p_location),'') is null or length(trim(p_location))>160
    or length(coalesce(p_full_address,''))>500 or length(coalesce(p_registration_number,''))>120
    or length(coalesce(p_notes,''))>1000 or not (coalesce(p_supports_vannamei,false) or coalesce(p_supports_tiger,false)) then
    raise exception 'Check the hatchery name, contact, location and species';
  end if;
  insert into public.hatchery_join_requests(
    applicant_user_id,hatchery_name,contact_person,mobile,location,full_address,
    registration_number,supports_vannamei,supports_tiger,applicant_notes,status,
    submitted_at,reviewed_at,reviewed_by,review_note,updated_at
  ) values(
    auth.uid(),trim(p_hatchery_name),trim(p_contact_person),trim(p_mobile),trim(p_location),
    nullif(trim(p_full_address),''),nullif(trim(p_registration_number),''),
    p_supports_vannamei,p_supports_tiger,nullif(trim(p_notes),''),'PENDING',now(),null,null,null,now()
  ) on conflict (applicant_user_id) do update set
    hatchery_name=excluded.hatchery_name,contact_person=excluded.contact_person,mobile=excluded.mobile,
    location=excluded.location,full_address=excluded.full_address,registration_number=excluded.registration_number,
    supports_vannamei=excluded.supports_vannamei,supports_tiger=excluded.supports_tiger,
    applicant_notes=excluded.applicant_notes,status='PENDING',submitted_at=now(),reviewed_at=null,
    reviewed_by=null,review_note=null,updated_at=now()
  returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'HATCHERY_JOIN_SUBMITTED','hatchery_join_request',v.id,to_jsonb(v));
  return v.id;
end $$;

create function public.review_hatchery_join_request(
  p_request_id uuid,
  p_approve boolean,
  p_review_note text default null
) returns void
language plpgsql security definer set search_path='' as $$
declare v public.hatchery_join_requests; v_hatchery_id uuid; v_before jsonb;
begin
  if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
  select * into v from public.hatchery_join_requests where id=p_request_id for update;
  if not found then raise exception 'Hatchery application not found'; end if;
  if p_approve is null then raise exception 'Choose approve or reject'; end if;
  if v.status=(case when p_approve then 'APPROVED'::public.hatchery_join_status else 'REJECTED'::public.hatchery_join_status end) then return; end if;
  if v.status<>'PENDING' then raise exception 'This application has already been reviewed'; end if;
  if not p_approve and nullif(trim(p_review_note),'') is null then raise exception 'Give a reason for rejection'; end if;
  if length(coalesce(p_review_note,''))>1000 then raise exception 'Review note is too long'; end if;
  v_before:=to_jsonb(v);
  update public.hatchery_join_requests set
    status=case when p_approve then 'APPROVED'::public.hatchery_join_status else 'REJECTED'::public.hatchery_join_status end,
    reviewed_at=now(),reviewed_by=auth.uid(),review_note=nullif(trim(p_review_note),''),updated_at=now()
  where id=v.id;
  if p_approve then
    insert into public.hatchery_profiles(user_id,company_name,mobile,location,verification_status)
      values(v.applicant_user_id,v.hatchery_name,v.mobile,v.location,'VERIFIED')
      on conflict(user_id) do update set company_name=excluded.company_name,mobile=excluded.mobile,
        location=excluded.location,verification_status='VERIFIED',updated_at=now()
      returning id into v_hatchery_id;
    insert into public.hatchery_species_availability(hatchery_id,species,is_available,updated_at)
      values(v_hatchery_id,'VANNAMEI',v.supports_vannamei,now()),(v_hatchery_id,'TIGER',v.supports_tiger,now())
      on conflict(hatchery_id,species) do update set is_available=excluded.is_available,updated_at=now();
  else
    update public.hatchery_profiles set verification_status='UNVERIFIED',updated_at=now()
      where user_id=v.applicant_user_id and verification_status<>'VERIFIED';
  end if;
  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(v.applicant_user_id,
      case when p_approve then 'HATCHERY_APPROVED' else 'HATCHERY_REJECTED' end,
      case when p_approve then 'Hatchery approved' else 'Hatchery application needs changes' end,
      case when p_approve then 'Your hatchery is now listed for farmers.' else coalesce(nullif(trim(p_review_note),''),'Your application was not approved.') end,
      'hatchery_join_request',v.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),case when p_approve then 'HATCHERY_JOIN_APPROVED' else 'HATCHERY_JOIN_REJECTED' end,
      'hatchery_join_request',v.id,v_before,
      (select to_jsonb(r) from public.hatchery_join_requests r where r.id=v.id));
end $$;

-- A hatchery may update its approved public contact details, but never its verification status.
revoke insert, update on public.hatchery_profiles from authenticated;
grant update(company_name,mobile,location) on public.hatchery_profiles to authenticated;
drop policy hatcheries_read on public.hatchery_profiles;
create policy hatcheries_read on public.hatchery_profiles for select to authenticated using(
  (verification_status='VERIFIED' and public.can_view_marketplace()) or user_id=auth.uid() or public.is_platform_admin());
drop policy hatch_availability_read on public.hatchery_species_availability;
create policy hatch_availability_read on public.hatchery_species_availability for select to authenticated using(
  exists(select 1 from public.hatchery_profiles h where h.id=hatchery_id and
    ((h.verification_status='VERIFIED' and public.can_view_marketplace()) or h.user_id=auth.uid()))
  or public.is_platform_admin());

revoke all on function public.submit_hatchery_join_request(text,text,text,text,text,text,boolean,boolean,text) from public,anon;
revoke all on function public.review_hatchery_join_request(uuid,boolean,text) from public,anon;
grant execute on function public.submit_hatchery_join_request(text,text,text,text,text,text,boolean,boolean,text) to authenticated;
grant execute on function public.review_hatchery_join_request(uuid,boolean,text) to authenticated;

create or replace function public.set_initial_user_type(p_type public.user_type) returns public.profiles
language plpgsql security definer set search_path='' as $$
declare v public.profiles;
begin
  if p_type='ADMIN' then raise exception 'Admin role cannot be self-assigned' using errcode='42501'; end if;
  select * into v from public.profiles where id=auth.uid() for update;
  if not found then raise exception 'Profile not found'; end if;
  if exists(select 1 from public.farms where owner_user_id=auth.uid())
     or exists(select 1 from public.buyer_profiles where user_id=auth.uid())
     or exists(select 1 from public.hatchery_profiles where user_id=auth.uid())
     or exists(select 1 from public.hatchery_join_requests where applicant_user_id=auth.uid()) then
    raise exception 'Role is locked after business setup';
  end if;
  update public.profiles set user_type=p_type where id=auth.uid() returning * into v;
  return v;
end $$;

-- Price is intentionally optional; quantity and both-party confirmation remain authoritative.
create or replace function public.request_seed_purchase(p_farm_id uuid,p_hatchery_id uuid,p_species public.species,
  p_purchased bigint,p_bonus bigint,p_unit_price numeric,p_pricing_unit text,p_purchase_date date,p_batch text,p_request_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; a public.seed_agreements; v_id uuid;
begin
  select * into f from public.farms where id=p_farm_id and owner_user_id=auth.uid() and archived_at is null;
  if not found then raise exception 'Choose a farm you own' using errcode='42501'; end if;
  if not exists(select 1 from public.hatchery_profiles where id=p_hatchery_id and verification_status='VERIFIED' and user_id<>auth.uid()) then
    raise exception 'Choose a listed, approved hatchery'; end if;
  if p_request_key is null or p_species is null or p_purchased is null or p_bonus is null or p_purchased<=0 or p_bonus<0
    or p_purchased>1000000000 or p_bonus>1000000000
    or (p_unit_price is not null and (p_unit_price<0 or p_unit_price>1000000 or p_unit_price::text in ('NaN','Infinity','-Infinity')))
    or p_pricing_unit is null or p_pricing_unit not in ('PER_PL','PER_1000_PL')
    or p_purchase_date is null or p_purchase_date>(now() at time zone f.timezone)::date or p_purchase_date<'2015-01-01'::date
    or length(coalesce(p_batch,''))>120 then raise exception 'Check purchase quantities, date and optional price'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,0));
  select * into a from public.seed_agreements where request_key=p_request_key;
  if found then
    if a.farmer_user_id<>auth.uid() or a.farm_id<>p_farm_id or a.hatchery_id<>p_hatchery_id or a.species<>p_species
      or a.purchased_seed<>p_purchased or a.bonus_seed<>p_bonus or a.price_per_seed is distinct from p_unit_price or a.pricing_unit<>p_pricing_unit
      or a.purchase_date<>p_purchase_date or coalesce(a.batch_lot,'')<>coalesce(trim(p_batch),'') then raise exception 'Request already used with different details'; end if;
    return a.id;
  end if;
  insert into public.seed_agreements(farm_id,farm_name_snapshot,farmer_name_snapshot,hatchery_id,farmer_user_id,species,purchase_date,purchased_seed,bonus_seed,price_per_seed,pricing_unit,batch_lot,farmer_accepted_at,status,request_key)
  values(f.id,f.name,(select full_name from public.profiles where id=auth.uid()),p_hatchery_id,auth.uid(),p_species,p_purchase_date,p_purchased,p_bonus,p_unit_price,p_pricing_unit,nullif(trim(p_batch),''),now(),'PENDING',p_request_key)
  returning id into v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'SEED_PURCHASE_REQUESTED','seed_agreement',v_id);
  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select h.user_id,'SEED_PURCHASE_REQUEST','New PL purchase confirmation',
      f.name||' sent a request for '||(p_purchased+p_bonus)::text||' PL. Review purchased and bonus quantities before accepting.',
      'seed_agreement',v_id
    from public.hatchery_profiles h where h.id=p_hatchery_id;
  return v_id;
end $$;

create or replace function public.respond_seed_purchase(p_agreement_id uuid,p_accept boolean,p_reason text default null)
returns void language plpgsql security definer set search_path='' as $$
declare a public.seed_agreements;
begin
  select * into a from public.seed_agreements where id=p_agreement_id for update;
  if not found or not exists(select 1 from public.hatchery_profiles where id=a.hatchery_id and user_id=auth.uid() and verification_status='VERIFIED') then
    raise exception 'Only this approved hatchery can respond' using errcode='42501'; end if;
  if p_accept is null then raise exception 'Choose accept or decline'; end if;
  if (a.status='CONFIRMED' and p_accept) or (a.status='CANCELLED' and not p_accept) then return; end if;
  if a.status<>'PENDING' then raise exception 'This request has already been resolved'; end if;
  if not p_accept and (nullif(trim(p_reason),'') is null or length(p_reason)>500) then raise exception 'Give a reason for declining'; end if;
  update public.seed_agreements set status=case when p_accept then 'CONFIRMED'::public.agreement_status else 'CANCELLED'::public.agreement_status end,
    hatchery_accepted_at=case when p_accept then now() else null end,response_note=case when p_accept then null else trim(p_reason) end where id=a.id;
  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(a.farmer_user_id,
      case when p_accept then 'SEED_PURCHASE_ACCEPTED' else 'SEED_PURCHASE_DECLINED' end,
      case when p_accept then 'PL purchase confirmed' else 'PL purchase needs correction' end,
      case when p_accept then 'The hatchery accepted your PL purchase details. You can now assign the PL to ponds.' else trim(p_reason) end,
      'seed_agreement',a.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when p_accept then 'SEED_PURCHASE_ACCEPTED' else 'SEED_PURCHASE_DECLINED' end,'seed_agreement',a.id,jsonb_build_object('reason',p_reason));
end $$;
