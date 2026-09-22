-- Admin-mediated harvest marketplace. No farmer-to-buyer contact directory.
create function public.valid_mobile(p text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p ~ '^[+][1-9][0-9]{7,14}$' and (p not like '+91%' or p ~ '^[+]91[6-9][0-9]{9}$'),false)
$$;
-- Buyer onboarding is an application reviewed by a platform admin.
-- Buyer contacts are private to the buyer and platform admin.
create type public.buyer_join_status as enum ('PENDING','APPROVED','REJECTED');

create table public.buyer_join_requests (
  id uuid primary key default gen_random_uuid(),
  applicant_user_id uuid not null unique references public.profiles(id) on delete cascade,
  buyer_name text not null,
  contact_person text not null,
  mobile text not null,
  location text not null,
  full_address text,
  registration_number text,
  supports_vannamei boolean not null default true,
  supports_tiger boolean not null default false,
  applicant_notes text,
  status public.buyer_join_status not null default 'PENDING',
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  review_note text,
  updated_at timestamptz not null default now(),
  check (supports_vannamei or supports_tiger)
);

alter table public.buyer_join_requests enable row level security;
revoke all on public.buyer_join_requests from anon, authenticated;
grant select on public.buyer_join_requests to authenticated;
create policy buyer_join_request_read on public.buyer_join_requests
  for select to authenticated
  using (applicant_user_id=auth.uid() or public.is_platform_admin());

-- Preserve previously submitted, unverified buyer profiles as pending applications.
insert into public.buyer_join_requests(
  applicant_user_id,buyer_name,contact_person,mobile,location,
  supports_vannamei,supports_tiger,status,submitted_at,updated_at
)
select h.user_id,h.company_name,coalesce(nullif(trim(p.full_name),''),h.company_name),h.mobile,
  coalesce(nullif(trim(h.location),''),'Location not supplied'),
  h.supports_vannamei,h.supports_tiger,
  'PENDING',h.created_at,h.updated_at
from public.buyer_profiles h
join public.profiles p on p.id=h.user_id
where h.verification_status <> 'SUSPENDED'
on conflict (applicant_user_id) do nothing;

-- Old profiles allowed self-writes to verification_status. Require real admin review.
update public.buyer_profiles set verification_status='PENDING' where verification_status<>'SUSPENDED';

create function public.submit_buyer_join_request(
  p_buyer_name text,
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
declare v public.buyer_join_requests; v_profile public.profiles;
begin
  select * into v_profile from public.profiles where id=auth.uid() and user_type='BUYER' and status='ACTIVE';
  if not found then raise exception 'Only an active buyer account can apply' using errcode='42501'; end if;
  if exists(select 1 from public.buyer_profiles where user_id=auth.uid() and verification_status='VERIFIED') then
    raise exception 'This buyer is already approved';
  end if;
  if nullif(trim(p_buyer_name),'') is null or length(trim(p_buyer_name))>140
    or nullif(trim(p_contact_person),'') is null or length(trim(p_contact_person))>120
    or nullif(trim(p_mobile),'') is null or not public.valid_mobile(p_mobile)
    or nullif(trim(p_location),'') is null or length(trim(p_location))>160
    or length(coalesce(p_full_address,''))>500 or length(coalesce(p_registration_number,''))>120
    or length(coalesce(p_notes,''))>1000 or not (coalesce(p_supports_vannamei,false) or coalesce(p_supports_tiger,false)) then
    raise exception 'Check the buyer name, contact, location and species';
  end if;
  insert into public.buyer_join_requests(
    applicant_user_id,buyer_name,contact_person,mobile,location,full_address,
    registration_number,supports_vannamei,supports_tiger,applicant_notes,status,
    submitted_at,reviewed_at,reviewed_by,review_note,updated_at
  ) values(
    auth.uid(),trim(p_buyer_name),trim(p_contact_person),trim(p_mobile),trim(p_location),
    nullif(trim(p_full_address),''),nullif(trim(p_registration_number),''),
    p_supports_vannamei,p_supports_tiger,nullif(trim(p_notes),''),'PENDING',now(),null,null,null,now()
  ) on conflict (applicant_user_id) do update set
    buyer_name=excluded.buyer_name,contact_person=excluded.contact_person,mobile=excluded.mobile,
    location=excluded.location,full_address=excluded.full_address,registration_number=excluded.registration_number,
    supports_vannamei=excluded.supports_vannamei,supports_tiger=excluded.supports_tiger,
    applicant_notes=excluded.applicant_notes,status='PENDING',submitted_at=now(),reviewed_at=null,
    reviewed_by=null,review_note=null,updated_at=now()
  returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'BUYER_JOIN_SUBMITTED','buyer_join_request',v.id,to_jsonb(v));
  return v.id;
end $$;

create function public.review_buyer_join_request(
  p_request_id uuid,
  p_approve boolean,
  p_review_note text default null
) returns void
language plpgsql security definer set search_path='' as $$
declare v public.buyer_join_requests; v_buyer_id uuid; v_before jsonb;
begin
  if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
  select * into v from public.buyer_join_requests where id=p_request_id for update;
  if not found then raise exception 'Buyer application not found'; end if;
  if p_approve is null then raise exception 'Choose approve or reject'; end if;
  if v.status=(case when p_approve then 'APPROVED'::public.buyer_join_status else 'REJECTED'::public.buyer_join_status end) then return; end if;
  if v.status<>'PENDING' then raise exception 'This application has already been reviewed'; end if;
  if not p_approve and nullif(trim(p_review_note),'') is null then raise exception 'Give a reason for rejection'; end if;
  if length(coalesce(p_review_note,''))>1000 then raise exception 'Review note is too long'; end if;
  v_before:=to_jsonb(v);
  update public.buyer_join_requests set
    status=case when p_approve then 'APPROVED'::public.buyer_join_status else 'REJECTED'::public.buyer_join_status end,
    reviewed_at=now(),reviewed_by=auth.uid(),review_note=nullif(trim(p_review_note),''),updated_at=now()
  where id=v.id;
  if p_approve and not public.valid_mobile(v.mobile) then raise exception 'Applicant must correct the mobile number before approval'; end if;
  if p_approve then
    insert into public.buyer_profiles(user_id,company_name,mobile,location,verification_status,supports_vannamei,supports_tiger)
      values(v.applicant_user_id,v.buyer_name,v.mobile,v.location,'VERIFIED',v.supports_vannamei,v.supports_tiger)
      on conflict(user_id) do update set company_name=excluded.company_name,mobile=excluded.mobile,
        location=excluded.location,verification_status='VERIFIED',supports_vannamei=excluded.supports_vannamei,supports_tiger=excluded.supports_tiger,updated_at=now()
      returning id into v_buyer_id;

  else
    update public.buyer_profiles set verification_status='UNVERIFIED',updated_at=now()
      where user_id=v.applicant_user_id and verification_status<>'VERIFIED';
  end if;
  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(v.applicant_user_id,
      case when p_approve then 'BUYER_APPROVED' else 'BUYER_REJECTED' end,
      case when p_approve then 'Buyer approved' else 'Buyer application needs changes' end,
      case when p_approve then 'You can now receive private harvest invitations from BlueTrace.' else coalesce(nullif(trim(p_review_note),''),'Your application was not approved.') end,
      'buyer_join_request',v.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),case when p_approve then 'BUYER_JOIN_APPROVED' else 'BUYER_JOIN_REJECTED' end,
      'buyer_join_request',v.id,v_before,
      (select to_jsonb(r) from public.buyer_join_requests r where r.id=v.id));
end $$;


-- Restrict legacy directories and prevent client-side approval.
revoke insert,update on public.buyer_profiles from authenticated;
grant update(company_name,mobile,location) on public.buyer_profiles to authenticated;
drop policy buyers_read on public.buyer_profiles;
drop policy buyer_self_write on public.buyer_profiles;
create policy buyers_read on public.buyer_profiles for select to authenticated
 using(user_id=auth.uid() or public.is_platform_admin());
create policy buyer_contact_update on public.buyer_profiles for update to authenticated
 using(user_id=auth.uid() and verification_status='VERIFIED')
 with check(user_id=auth.uid() and verification_status='VERIFIED');
create function public.validate_buyer_mobile() returns trigger language plpgsql set search_path='' as $$
begin
 if not public.valid_mobile(new.mobile) then raise exception 'Enter a valid mobile number with country code'; end if;
 return new;
end $$;
create trigger buyer_mobile_valid before insert or update of mobile on public.buyer_profiles
 for each row execute function public.validate_buyer_mobile();
drop policy buyer_prices_read on public.buyer_prices;
drop policy buyer_prices_self_write on public.buyer_prices;
create policy buyer_prices_private on public.buyer_prices for select to authenticated
 using(public.is_platform_admin() or exists(select 1 from public.buyer_profiles b where b.id=buyer_id and b.user_id=auth.uid() and b.verification_status='VERIFIED'));
revoke insert,update on public.buyer_prices from authenticated;

-- These old direct-trading RPCs are retired; preserve their historical rows.
revoke execute on function public.create_buyer_deal(uuid,uuid,numeric,numeric,public.payment_type,text),
 public.respond_to_buyer_deal(uuid,boolean),public.withdraw_buyer_deal(uuid),
 public.start_harvest(uuid,date),public.submit_harvest(uuid,numeric,numeric,numeric,text),
 public.accept_harvest_finalization(uuid) from public,anon,authenticated;

create or replace function public.set_initial_user_type(p_type public.user_type) returns public.profiles
language plpgsql security definer set search_path='' as $$
declare v public.profiles;
begin
 if p_type is null or p_type='ADMIN' then raise exception 'Invalid role' using errcode='42501'; end if;
 select * into v from public.profiles where id=auth.uid() for update;
 if not found then raise exception 'Profile not found'; end if;
 if exists(select 1 from public.farms where owner_user_id=auth.uid())
 or exists(select 1 from public.buyer_profiles where user_id=auth.uid())
 or exists(select 1 from public.hatchery_profiles where user_id=auth.uid())
 or exists(select 1 from public.hatchery_join_requests where applicant_user_id=auth.uid())
 or exists(select 1 from public.buyer_join_requests where applicant_user_id=auth.uid()) then
 raise exception 'Role is locked after business setup'; end if;
 update public.profiles set user_type=p_type where id=auth.uid() returning * into v;
 return v;
end $$;

create function public.is_approved_buyer(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.buyer_profiles b join public.profiles p on p.id=b.user_id
 where b.id=p_id and b.user_id=auth.uid() and b.verification_status='VERIFIED' and p.user_type='BUYER' and p.status='ACTIVE')
$$;

create table public.harvest_opportunities (
 id uuid primary key default gen_random_uuid(),
 pond_id uuid not null references public.ponds(id),
 farm_name text not null, pond_name text not null, location text,
 species public.species not null,
 count_per_kg numeric not null check(count_per_kg>0 and count_per_kg<=1000),
 estimated_biomass_kg numeric not null check(estimated_biomass_kg>0 and estimated_biomass_kg<=100000000),
 harvest_date date not null, details text not null default '' check(length(details)<=2000),
 status text not null default 'OPEN' check(status in ('OPEN','COMPLETED','CANCELLED')),
 winning_price_per_kg numeric check(winning_price_per_kg>0 and winning_price_per_kg<=1000000),
 created_by uuid not null references public.profiles(id), created_at timestamptz not null default now(),
 closed_at timestamptz,
 check((status='COMPLETED')=(winning_price_per_kg is not null))
);
create unique index one_open_harvest_opportunity_per_pond on public.harvest_opportunities(pond_id) where status='OPEN';
create table public.harvest_invites (
 id uuid primary key default gen_random_uuid(),
 opportunity_id uuid not null references public.harvest_opportunities(id),
 buyer_id uuid not null references public.buyer_profiles(id),
 outcome text not null default 'INVITED' check(outcome in ('INVITED','SELECTED','NOT_SELECTED','CANCELLED')),
 unique(opportunity_id,buyer_id)
);
create table public.harvest_messages (
 id uuid primary key default gen_random_uuid(),
 invite_id uuid not null references public.harvest_invites(id),
 sender_role text not null check(sender_role in ('ADMIN','BUYER')),
 body text not null check(length(trim(body)) between 1 and 2000),
 price_per_kg numeric check(price_per_kg>0 and price_per_kg<=1000000),
 created_at timestamptz not null default clock_timestamp(),
 check(price_per_kg is null or sender_role='BUYER')
);
-- Winner identity and accepted quote snapshot are NEVER readable by competing buyers.
create table public.harvest_awards (
 opportunity_id uuid primary key references public.harvest_opportunities(id),
 invite_id uuid not null references public.harvest_invites(id),
 message_id uuid not null references public.harvest_messages(id),
 price_per_kg numeric not null, confirmed_by uuid not null references public.profiles(id),
 confirmed_at timestamptz not null default now()
);
create index harvest_invites_buyer on public.harvest_invites(buyer_id);
create index harvest_messages_thread on public.harvest_messages(invite_id,created_at);

alter table public.harvest_opportunities enable row level security;
alter table public.harvest_invites enable row level security;
alter table public.harvest_messages enable row level security;
alter table public.harvest_awards enable row level security;
revoke all on public.harvest_opportunities,public.harvest_invites,public.harvest_messages,public.harvest_awards from anon,authenticated;
grant select on public.harvest_opportunities,public.harvest_invites,public.harvest_messages,public.harvest_awards to authenticated;
-- Hide internal pond/admin IDs from buyers as well as award identity.
revoke select on public.harvest_opportunities from authenticated;
grant select(id,farm_name,pond_name,location,species,count_per_kg,estimated_biomass_kg,harvest_date,details,status,winning_price_per_kg,created_at,closed_at) on public.harvest_opportunities to authenticated;
create policy opportunity_read on public.harvest_opportunities for select to authenticated using(
 public.is_platform_admin() or exists(select 1 from public.harvest_invites i where i.opportunity_id=harvest_opportunities.id and public.is_approved_buyer(i.buyer_id)));
create policy invite_read on public.harvest_invites for select to authenticated using(public.is_platform_admin() or public.is_approved_buyer(buyer_id));
create policy message_read on public.harvest_messages for select to authenticated using(
 public.is_platform_admin() or exists(select 1 from public.harvest_invites i where i.id=invite_id and public.is_approved_buyer(i.buyer_id)));
create policy award_admin_read on public.harvest_awards for select to authenticated using(public.is_platform_admin());

create function public.publish_harvest_opportunity(p_pond_id uuid,p_count numeric,p_biomass numeric,p_date date,p_details text,p_buyers uuid[])
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.ponds; f public.farms; v_id uuid; b uuid;
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select * into p from public.ponds where id=p_pond_id and status='ACTIVE' for update;
 select * into f from public.farms where id=p.farm_id and archived_at is null;
 if f.id is null then raise exception 'Choose an active pond'; end if;
 if p_count is null or p_biomass is null or p_date is null or p_date<current_date or p_date>current_date+365
 or coalesce(cardinality(p_buyers),0)=0 then raise exception 'Enter count, biomass, date and at least one buyer'; end if;
 -- Row constraints reject NaN, infinity, zero and excessive numeric values.
 foreach b in array p_buyers loop
  if not exists(select 1 from public.buyer_profiles bp join public.profiles u on u.id=bp.user_id
    where bp.id=b and bp.verification_status='VERIFIED' and u.status='ACTIVE' and u.user_type='BUYER') then
   raise exception 'Only approved active buyers can be invited'; end if;
 end loop;
 insert into public.harvest_opportunities(pond_id,farm_name,pond_name,location,species,count_per_kg,estimated_biomass_kg,harvest_date,details,created_by)
 values(p.id,f.name,p.name,f.location_text,p.species,p_count,p_biomass,p_date,coalesce(trim(p_details),''),auth.uid()) returning id into v_id;
 insert into public.harvest_invites(opportunity_id,buyer_id) select v_id,x from (select distinct unnest(p_buyers) x) q;
 insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
 select bp.user_id,'HARVEST_INVITATION','New harvest available','BlueTrace invited you to quote privately.','harvest_opportunity',v_id
 from public.buyer_profiles bp where bp.id=any(p_buyers);
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
 values(auth.uid(),'HARVEST_PUBLISHED','harvest_opportunity',v_id);
 return v_id;
end $$;

create function public.send_harvest_message(p_invite_id uuid,p_body text,p_price numeric default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare i public.harvest_invites; o public.harvest_opportunities; v_id uuid; v_admin boolean;
begin
 select * into i from public.harvest_invites where id=p_invite_id;
 v_admin:=public.is_platform_admin();
 if i.id is null or not (v_admin or public.is_approved_buyer(i.buyer_id)) then raise exception 'Private conversation' using errcode='42501'; end if;
 select * into o from public.harvest_opportunities where id=i.opportunity_id for update;
 if o.status<>'OPEN' then raise exception 'This offer is closed'; end if;
 if v_admin and p_price is not null then raise exception 'Only a buyer can submit a quote'; end if;
 insert into public.harvest_messages(invite_id,sender_role,body,price_per_kg)
 values(i.id,case when v_admin then 'ADMIN' else 'BUYER' end,trim(p_body),p_price) returning id into v_id;
 return v_id;
end $$;

create function public.confirm_harvest_offer(p_message_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare m public.harvest_messages; i public.harvest_invites; o public.harvest_opportunities;
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select * into m from public.harvest_messages where id=p_message_id and sender_role='BUYER' and price_per_kg is not null;
 select * into i from public.harvest_invites where id=m.invite_id;
 if i.id is null then raise exception 'Select a buyer quote'; end if;
 select * into o from public.harvest_opportunities where id=i.opportunity_id for update;
 if exists(select 1 from public.harvest_awards where opportunity_id=o.id and message_id=m.id) then return; end if;
 if o.status<>'OPEN' then raise exception 'This offer has already closed'; end if;
 if not exists(select 1 from public.buyer_profiles b join public.profiles p on p.id=b.user_id
 where b.id=i.buyer_id and b.verification_status='VERIFIED' and p.status='ACTIVE' and p.user_type='BUYER') then raise exception 'Buyer is no longer approved'; end if;
 -- All quotes remain immutable. Confirm the most recent price from this buyer.
 if exists(select 1 from public.harvest_messages where invite_id=i.id and price_per_kg is not null and created_at>m.created_at) then
 raise exception 'This buyer has a newer quote. Refresh before confirming'; end if;
 insert into public.harvest_awards(opportunity_id,invite_id,message_id,price_per_kg,confirmed_by) values(o.id,i.id,m.id,m.price_per_kg,auth.uid());
 update public.harvest_opportunities set status='COMPLETED',winning_price_per_kg=m.price_per_kg,closed_at=now() where id=o.id;
 update public.harvest_invites set outcome=case when id=i.id then 'SELECTED' else 'NOT_SELECTED' end where opportunity_id=o.id;
 insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
 select b.user_id,'HARVEST_CLOSED','Harvest offer completed',
 case when j.id=i.id then 'Your quote was selected. Contact BlueTrace for collection arrangements.'
 else 'This offer is completed. The confirmed price is INR '||m.price_per_kg::text||'/kg.' end,
 'harvest_opportunity',o.id from public.harvest_invites j join public.buyer_profiles b on b.id=j.buyer_id where j.opportunity_id=o.id;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
 values(auth.uid(),'HARVEST_OFFER_CONFIRMED','harvest_opportunity',o.id,jsonb_build_object('message_id',m.id,'price_per_kg',m.price_per_kg));
end $$;

create function public.cancel_harvest_opportunity(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 perform 1 from public.harvest_opportunities where id=p_id and status='OPEN' for update;
 if not found then raise exception 'Only an open offer can be cancelled'; end if;
 update public.harvest_opportunities set status='CANCELLED',closed_at=now() where id=p_id;
 update public.harvest_invites set outcome='CANCELLED' where opportunity_id=p_id;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'HARVEST_OFFER_CANCELLED','harvest_opportunity',p_id);
end $$;

revoke all on function public.submit_buyer_join_request(text,text,text,text,text,text,boolean,boolean,text),
 public.review_buyer_join_request(uuid,boolean,text),
 public.publish_harvest_opportunity(uuid,numeric,numeric,date,text,uuid[]),
 public.send_harvest_message(uuid,text,numeric),public.confirm_harvest_offer(uuid),public.cancel_harvest_opportunity(uuid)
 from public,anon;
grant execute on function public.submit_buyer_join_request(text,text,text,text,text,text,boolean,boolean,text),
 public.review_buyer_join_request(uuid,boolean,text),
 public.publish_harvest_opportunity(uuid,numeric,numeric,date,text,uuid[]),
 public.send_harvest_message(uuid,text,numeric),public.confirm_harvest_offer(uuid),public.cancel_harvest_opportunity(uuid)
 to authenticated;
