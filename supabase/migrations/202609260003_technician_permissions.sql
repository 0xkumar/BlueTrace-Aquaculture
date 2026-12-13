-- Explicit technician exclusions for existing authenticated catalogs and participant tables.
-- Business RPCs retain their existing permissions; shared farm helpers also reject technicians.

create policy technician_exclusion on public.farms as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.feed_products as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.feed_prices as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.feed_rules as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.reference_shrimp_prices as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.application_catalog_items as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.growth_benchmarks as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.growth_benchmark_days as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.reviews as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.notifications as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.platform_settings as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.buyer_profiles as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.buyer_prices as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.hatchery_profiles as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.hatchery_species_availability as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.buyer_deals as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.harvests as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.harvest_submissions as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.harvest_finalizations as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.seed_agreements as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.seed_pond_allocations as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.pond_seed_stockings as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.hatchery_join_requests as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on public.buyer_join_requests as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create policy technician_exclusion on storage.objects as restrictive for all to authenticated
  using(public.has_app_data_access()) with check(public.has_app_data_access());

create or replace function public.is_farm_member(p_farm uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(select 1 from public.farms f where f.id=p_farm and f.owner_user_id=auth.uid())
  or exists(select 1 from public.farm_members fm where fm.farm_id=p_farm and fm.user_id=auth.uid() and fm.status='ACTIVE'));
$$;

create or replace function public.can_access_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE'
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or a.pond_id=p.id)
    ))
  ));
$$;

create or replace function public.can_write_pond(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.role in ('MANAGER','WORKER')
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or (a.pond_id=p.id and a.permission_level='WRITE'))
    ))
  ));
$$;

create or replace function public.can_view_marketplace() returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(select 1 from public.farms f where f.owner_user_id=auth.uid() and f.archived_at is null)
  or exists(select 1 from public.farm_members fm where fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_market=true));
$$;

create or replace function public.can_view_pond_financials(p_pond uuid) returns boolean language sql stable security definer set search_path=public as $$
  select public.has_app_data_access() and (select exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond and f.owner_user_id=auth.uid())
  or exists(select 1 from public.ponds p join public.farm_members fm on fm.farm_id=p.farm_id where p.id=p_pond and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_financials=true));
$$;

create or replace function public.claim_farm_invitation(p_invite_code text) returns public.farm_members language plpgsql security definer set search_path=public as $$
declare v_i public.farm_invitations; v_p public.profiles; v_m public.farm_members; v_pond uuid;
begin
  if not public.has_app_data_access() then raise exception 'Technicians cannot join farms' using errcode='42501'; end if;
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

-- These four RPCs use direct ownership checks instead of the farm helpers.

create or replace function public.create_farm_invitation(
  p_farm_id uuid,p_mobile text,p_role public.member_role,p_pond_ids uuid[] default '{}'::uuid[],
  p_permission_level text default 'WRITE',p_can_view_financials boolean default false,p_can_view_market boolean default false
) returns public.farm_invitations language plpgsql security definer set search_path=public as $$
declare v public.farm_invitations;
begin
  if not public.has_app_data_access() then raise exception 'Technician access is limited to questions and answers' using errcode='42501'; end if;
  if p_role='OWNER' then raise exception 'Owner invitations are not supported'; end if;
  if not exists(select 1 from public.farms f where f.id=p_farm_id and f.owner_user_id=auth.uid()) then raise exception 'Farm owner required' using errcode='42501'; end if;
  if p_mobile is null or length(regexp_replace(p_mobile,'[^0-9+]','','g'))<8 then raise exception 'Valid mobile number required'; end if;
  if exists(select 1 from unnest(p_pond_ids) x where not exists(select 1 from public.ponds p where p.id=x and p.farm_id=p_farm_id)) then raise exception 'Invitation contains a pond outside this farm'; end if;
  insert into public.farm_invitations(farm_id,mobile,role,pond_ids,permission_level,can_view_financials,can_view_market,invited_by)
  values(p_farm_id,regexp_replace(p_mobile,'[^0-9+]','','g'),p_role,p_pond_ids,p_permission_level,p_can_view_financials,p_can_view_market,auth.uid()) returning * into v;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CREATED','farm_invitation',v.id,to_jsonb(v));
  return v;
end $$;

create or replace function public.request_seed_purchase(p_farm_id uuid,p_hatchery_id uuid,p_species public.species,
  p_purchased bigint,p_bonus bigint,p_unit_price numeric,p_pricing_unit text,p_purchase_date date,p_batch text,p_request_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; a public.seed_agreements; v_id uuid;
begin
  if not public.has_app_data_access() then raise exception 'Technician access is limited to questions and answers' using errcode='42501'; end if;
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
  if not public.has_app_data_access() then raise exception 'Technician access is limited to questions and answers' using errcode='42501'; end if;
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

create or replace function public.submit_review(
 p_subject_type public.review_subject_type,p_subject_id uuid,p_source_transaction_type text,p_source_transaction_id uuid,p_rating integer,p_review_text text default null,p_dimensions jsonb default '{}'::jsonb
) returns public.reviews language plpgsql security definer set search_path=public as $$
declare eligible boolean:=false; v public.reviews;
begin
  if not public.has_app_data_access() then raise exception 'Technician access is limited to questions and answers' using errcode='42501'; end if;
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
