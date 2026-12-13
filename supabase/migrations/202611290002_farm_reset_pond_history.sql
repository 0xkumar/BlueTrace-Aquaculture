-- Closed pond rows are historical versions, and may reuse a current pond name.
-- Copy one physical setup per normalized name. Current setup always wins;
-- otherwise use the latest closed version. Only that version's scope is carried
-- forward, so historical WRITE access never expands a current READ assignment.
-- Old records and their original access stay in the archived workspace.
begin;
create or replace function public.farm_reset_pond_setup(p_farm uuid)
returns setof public.ponds language sql stable security definer set search_path='' as $$
 select distinct on (lower(btrim(p.name))) p.* from public.ponds p
 where p.farm_id=p_farm
 order by lower(btrim(p.name)), (p.status='CLOSED'), p.created_at desc, p.id desc;
$$;
revoke all on function public.farm_reset_pond_setup(uuid) from public,anon,authenticated;

create or replace function public.preview_farm_reset(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can reset farm data.' using errcode='42501'; end if;
 return jsonb_build_object('farm_id',p_farm,'name',(select name from public.farms where id=p_farm),
  'ponds',(select count(*) from public.farm_reset_pond_setup(p_farm)),
  'historical_ponds',(select count(*) from public.ponds where farm_id=p_farm)-(select count(*) from public.farm_reset_pond_setup(p_farm)),
  'cycles',(select count(*) from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id where p.farm_id=p_farm),
  'products',(select count(*) from public.inventory_products where farm_id=p_farm),
  'purchases',(select count(*) from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where p.farm_id=p_farm),
  'pl_purchases',(select count(*) from public.store_pl_records where farm_id=p_farm and not removing),
  'team',(select count(*) from public.farm_members where farm_id=p_farm and status='ACTIVE'),
  'shared_transactions',(select count(*) from public.seed_agreements where farm_id=p_farm)+
   (select count(*) from public.buyer_deals d join public.ponds p on p.id=d.pond_id where p.farm_id=p_farm));
end $$;
revoke all on function public.preview_farm_reset(uuid) from public,anon,authenticated;
grant execute on function public.preview_farm_reset(uuid) to authenticated;

create or replace function public.reset_farm_data(p_request uuid,p_farm uuid,p_confirmation text)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; p public.ponds; member public.farm_members; old_request public.farm_reset_requests;
 new_farm uuid:=gen_random_uuid(); new_pond uuid; new_member uuid; mapping jsonb:='{}'; members jsonb:='{}'; invitation record;
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required.' using errcode='42501'; end if;
 if p_request is null then raise exception 'Choose a reset request.' using errcode='22023'; end if;
 -- Serialize all owner resets, including retries that arrive on another device.
 perform 1 from public.profiles where id=auth.uid() for update;
 select * into old_request from public.farm_reset_requests where id=p_request;
 if found then
  if old_request.previous_farm_id is distinct from p_farm or old_request.entered_by is distinct from auth.uid() or old_request.confirmation is distinct from p_confirmation then
   raise exception 'This reset request was already used with different details.' using errcode='22023';
  end if;
  return old_request.new_farm_id;
 end if;
 select * into f from public.farms where id=p_farm for update;
 if f.id is null or f.owner_user_id<>auth.uid() or f.archived_at is not null then
  raise exception 'Only the farm owner can reset an active farm. Refresh your farm list.' using errcode='42501';
 end if;
 if p_confirmation is distinct from f.name then raise exception 'Type the farm name exactly to confirm the reset.' using errcode='22023'; end if;
 perform id from public.ponds where farm_id=p_farm order by id for update;
 perform id from public.inventory_products where farm_id=p_farm order by id for update;
 update public.farms set archived_at=clock_timestamp() where id=f.id;
 update public.pond_cycle_shares s set enabled=false,updated_at=clock_timestamp()
  from public.pond_crop_cycles c,public.ponds source_pond where s.crop_id=c.id and c.pond_id=source_pond.id and source_pond.farm_id=f.id;
 insert into public.farms(id,owner_user_id,name,location_text,latitude,longitude,timezone,currency)
  values(new_farm,f.owner_user_id,f.name,f.location_text,f.latitude,f.longitude,f.timezone,f.currency);
 for p in select * from public.farm_reset_pond_setup(f.id) order by id loop
  new_pond:=gen_random_uuid(); mapping:=mapping||jsonb_build_object(p.id::text,new_pond);
  insert into public.ponds(id,farm_id,name,species,area,area_unit,stocking_date,purchased_pl,bonus_pl,
   initial_survival_percent,status,notes,created_by,boundary_geojson,centroid_latitude,centroid_longitude,
   area_square_meters,location_created_at,location_updated_at,check_tray_count,
   location_text,depth,depth_unit)
  values(new_pond,new_farm,p.name,p.species,p.area,p.area_unit,null,0,0,p.initial_survival_percent,
   'ACTIVE',p.notes,auth.uid(),p.boundary_geojson,p.centroid_latitude,p.centroid_longitude,
   p.area_square_meters,p.location_created_at,p.location_updated_at,
   p.check_tray_count,p.location_text,p.depth,p.depth_unit);
 end loop;
 for member in select * from public.farm_members where farm_id=f.id and status='ACTIVE' order by id loop
  -- An empty scope means whole-farm access. Never turn an assignment to only
  -- superseded historical rows into an unrestricted replacement membership.
  if exists(select 1 from public.farm_member_pond_access a where a.farm_member_id=member.id)
   and not exists(select 1 from public.farm_member_pond_access a
    where a.farm_member_id=member.id and mapping ? a.pond_id::text) then
   continue;
  end if;
  new_member:=gen_random_uuid(); members:=members||jsonb_build_object(member.id::text,new_member);
  insert into public.farm_members(id,farm_id,user_id,role,can_view_financials,can_view_market,status,
   invited_by,joined_at,default_permission_level)
  values(new_member,new_farm,member.user_id,member.role,member.can_view_financials,member.can_view_market,
   member.status,member.invited_by,member.joined_at,member.default_permission_level);
 end loop;
 insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
  select (members->>a.farm_member_id::text)::uuid,(mapping->>a.pond_id::text)::uuid,a.permission_level
  from public.farm_member_pond_access a where members ? a.farm_member_id::text and mapping ? a.pond_id::text;
 insert into public.pond_block_members(user_id,block_id,pond_id)
  select user_id,block_id,(mapping->>pond_id::text)::uuid from public.pond_block_members where mapping ? pond_id::text;
 insert into public.pond_stars(user_id,pond_id)
  select user_id,(mapping->>pond_id::text)::uuid from public.pond_stars where mapping ? pond_id::text;
 -- Pending invitations retain their scope but receive new codes. Old codes can
 -- never grant access to either the archived workspace or a different pond.
 for invitation in select * from public.farm_invitations where farm_id=f.id and status='PENDING' loop
  if cardinality(invitation.pond_ids)>0 and not exists(
   select 1 from unnest(invitation.pond_ids) id where mapping ? id::text) then
   continue;
  end if;
  insert into public.farm_invitations(farm_id,mobile,role,pond_ids,permission_level,
   can_view_financials,can_view_market,invited_by,expires_at)
  values(new_farm,invitation.mobile,invitation.role,
   array(select (mapping->>id::text)::uuid from unnest(invitation.pond_ids) id where mapping ? id::text),
   invitation.permission_level,invitation.can_view_financials,invitation.can_view_market,
   invitation.invited_by,invitation.expires_at);
 end loop;
 update public.farm_invitations set status='REVOKED' where farm_id=f.id and status='PENDING';
 insert into public.farm_reset_requests(id,previous_farm_id,new_farm_id,entered_by,confirmation)
  values(p_request,f.id,new_farm,auth.uid(),p_confirmation);
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
  values(auth.uid(),'FARM_DATA_RESET','farm',f.id);
 return new_farm;
end $$;
revoke all on function public.reset_farm_data(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.reset_farm_data(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
