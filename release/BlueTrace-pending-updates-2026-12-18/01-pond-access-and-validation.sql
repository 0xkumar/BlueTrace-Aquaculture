-- BlueTrace pending update 01/06: Pond access and validation.
-- Existing project only: run files 01 through 06 in order. Safe to reapply.
-- Changes database definitions/permissions only. No business rows are reset,
-- deleted, merged or rewritten; Auth accounts and other farms are preserved.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='120s';
SET LOCAL search_path=public,extensions;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;
-- Retain the already-installed pond identity and reset protections.
DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"prevent_duplicate_pond_identity()":["197d62ff0f3045e5b14031c53d3ffb7d"],"capture_pond_activity()":["08a20cf967894813af0728195fced9e8"],"guard_reset_workspace_write()":["3bf5cd20109e7770b6c08d4e0d2ba581"],"reset_farm_data(uuid,uuid,text)":["883a777b81c176aa808ad504653469a0"]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"keep_record_pond()":["681922f9ea34e2d64325c84aa4d64224",null],"has_app_data_access()":["89852804c1b39dadc4eb961abc733065","0d6ceb829fa10b7ea89f11853b788e86"],"validate_farm_timezone()":["9044093c3848508ebe4dd165e617f6f9",null],"can_write_pond(uuid)":["69f1967df47ff63f46c6c1c0749cda8c","723a3052458fe99300428e38d766b746"],"is_farm_member(uuid)":["80f514d669a567acdf0c6599d35a42dc","a362367b7c724832f2296f416190c3d1"],"can_access_pond(uuid)":["c115a60189a58c2eb1c7dafef2c34dbc","6d26b2a5b3f8d1804ca9466289c61dc3"],"validate_farm_pond_assignment()":["866ecec98897748eb0a21a89462bf837",null],"close_pond_cycle(uuid)":["1417470a3064cf980b473b9f97a591e3","21959949296d3d1c0682bb193edbb7b1"],"start_quick_cycle(uuid)":["82407841776b43eda2e9d05d70c4d765","28aff4dfd053a6016e61dce53f86a2a8"],"can_view_pond_financials(uuid)":["fc2b92856fb0e516acb6c5943307518c","ab2bccfe609381338462ba3cb52a7b6c"],"recalculate_pond_metrics(uuid)":["56495f09c8e886eb3f24c5c3925f18ee",null],"claim_farm_invitation(text)":["6e7ad5f8f374cf4f438f9aadf82a8e42","f8687c382b235fa015f14bd63977b5f7"],"record_pond_stocking(uuid,uuid,text,species,bigint,bigint,date,uuid)":["11f09b1aa0248cd696b669194a5e2dad","d135620c45a0d85f445ceaad30ce9ec1"]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

CREATE OR REPLACE FUNCTION public.can_access_pond(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE'
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or a.pond_id=p.id)
    ))
  ));
$function$
;
REVOKE ALL ON FUNCTION public.can_access_pond(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_pond(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.can_view_pond_financials(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.can_access_pond(p_pond) and (select exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond and f.owner_user_id=auth.uid())
  or exists(select 1 from public.ponds p join public.farm_members fm on fm.farm_id=p.farm_id where p.id=p_pond and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_financials=true));
$function$
;
REVOKE ALL ON FUNCTION public.can_view_pond_financials(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_pond_financials(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.can_write_pond(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.role in ('MANAGER','WORKER')
        and ((fm.default_permission_level='WRITE' and not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id)) or (a.pond_id=p.id and a.permission_level='WRITE'))
    ))
  ));
$function$
;
REVOKE ALL ON FUNCTION public.can_write_pond(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_write_pond(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.claim_farm_invitation(p_invite_code text)
 RETURNS farm_members
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_i public.farm_invitations; v_p public.profiles; v_m public.farm_members; v_pond uuid; v_verified_phone text;
begin
  if not public.has_app_data_access() then raise exception 'Technicians cannot join farms' using errcode='42501'; end if;
  select * into v_p from public.profiles where id=auth.uid();
  select * into v_i from public.farm_invitations where invite_code=lower(trim(p_invite_code)) for update;
  if not found or v_i.status<>'PENDING' then raise exception 'Invitation is invalid or no longer active'; end if;
  if v_i.expires_at<now() then update public.farm_invitations set status='EXPIRED' where id=v_i.id; raise exception 'Invitation has expired'; end if;
  select phone into v_verified_phone from auth.users
    where id=auth.uid() and phone_confirmed_at is not null;
  if v_verified_phone is null or
      regexp_replace(v_verified_phone,'[^0-9]','','g') is distinct from
      regexp_replace(v_i.mobile,'[^0-9]','','g') then raise exception 'Sign in with the mobile number that received this invitation' using errcode='42501'; end if;
  if not exists(select 1 from public.farms where id=v_i.farm_id and archived_at is null)
      or exists(select 1 from unnest(v_i.pond_ids) id where not exists(
        select 1 from public.ponds p where p.id=id and p.farm_id=v_i.farm_id)) then
    raise exception 'Invitation no longer matches an active farm' using errcode='42501';
  end if;
  insert into public.farm_members(farm_id,user_id,role,can_view_financials,can_view_market,default_permission_level,status,invited_by,joined_at)
  values(v_i.farm_id,auth.uid(),v_i.role,v_i.can_view_financials,v_i.can_view_market,v_i.permission_level,'ACTIVE',v_i.invited_by,now())
  on conflict(farm_id,user_id) do update set role=excluded.role,can_view_financials=excluded.can_view_financials,can_view_market=excluded.can_view_market,default_permission_level=excluded.default_permission_level,status='ACTIVE',joined_at=now()
  returning * into v_m;
  delete from public.farm_member_pond_access where farm_member_id=v_m.id;
  if cardinality(v_i.pond_ids)>0 then
    foreach v_pond in array v_i.pond_ids loop
      insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values(v_m.id,v_pond,v_i.permission_level)
      on conflict(farm_member_id,pond_id) do update set permission_level=excluded.permission_level;
    end loop;
  end if;
  update public.farm_invitations set status='CLAIMED',claimed_by=auth.uid(),claimed_at=now() where id=v_i.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CLAIMED','farm_member',v_m.id,to_jsonb(v_m));
  return v_m;
end $function$
;
REVOKE ALL ON FUNCTION public.claim_farm_invitation(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_farm_invitation(text) TO authenticated;
CREATE OR REPLACE FUNCTION public.close_pond_cycle(p_pond_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; c public.pond_crop_cycles;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can close this cycle' using errcode='42501'; end if;
  if p.status='CLOSED' then return; end if;
  if exists(select 1 from public.buyer_deals where pond_id=p.id and status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED')) then
    raise exception 'Complete or withdraw the active buyer deal before closing this cycle'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null for update;
  if not found then raise exception 'This pond has no active cycle'; end if;
  update public.pond_crop_cycles set closed_at=now() where id=c.id;
  update public.ponds set status='CLOSED',closed_at=now() where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'CYCLE_CLOSED','pond_crop_cycle',c.id,jsonb_build_object('pond_id',p.id));
end $function$
;
REVOKE ALL ON FUNCTION public.close_pond_cycle(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.close_pond_cycle(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.has_app_data_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.profiles where id=auth.uid()
    and status='ACTIVE' and user_type<>'TECHNICIAN')
$function$
;
REVOKE ALL ON FUNCTION public.has_app_data_access() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.has_app_data_access() TO authenticated;
CREATE OR REPLACE FUNCTION public.is_farm_member(p_farm uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(select 1 from public.farms f where f.id=p_farm and f.owner_user_id=auth.uid() and f.archived_at is null)
  or exists(select 1 from public.farm_members fm where fm.farm_id=p_farm and fm.user_id=auth.uid() and fm.status='ACTIVE' and exists(select 1 from public.farms f where f.id=fm.farm_id and f.archived_at is null)));
$function$
;
REVOKE ALL ON FUNCTION public.is_farm_member(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.is_farm_member(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.keep_record_pond()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.pond_id is distinct from old.pond_id then
    raise exception 'A record cannot be moved to another pond' using errcode='42501';
  end if;
  return new;
end $function$
;
REVOKE ALL ON FUNCTION public.keep_record_pond() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO anon;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO authenticated;
CREATE OR REPLACE FUNCTION public.recalculate_pond_metrics(p_pond uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.can_write_pond(p_pond) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond and status='ACTIVE' for update;
  if not found then raise exception 'Choose an active pond' using errcode='22023'; end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  return (select to_jsonb(m) from public.get_pond_operational_metrics(p_pond) m);
end $function$
;
REVOKE ALL ON FUNCTION public.recalculate_pond_metrics(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.recalculate_pond_metrics(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.record_pond_stocking(p_pond_id uuid, p_agreement_id uuid, p_supplier text, p_species species, p_purchased bigint, p_bonus bigint, p_stocking_date date, p_request_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; a public.seed_agreements; c public.pond_crop_cycles; s public.pond_seed_stockings;
  used_p bigint; used_b bigint; v_id uuid; v_supplier text; v_today date;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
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
end $function$
;
REVOKE ALL ON FUNCTION public.record_pond_stocking(uuid,uuid,text,species,bigint,bigint,date,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_pond_stocking(uuid,uuid,text,species,bigint,bigint,date,uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.start_quick_cycle(p_pond_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms f where f.id=p.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
    raise exception 'Only the farm owner can start this cycle' using errcode='42501';
  end if;
  if p.status <> 'ACTIVE' then raise exception 'This pond is closed'; end if;
  -- Retrying after a successful start is harmless.
  if exists(select 1 from public.pond_seed_stockings where request_key=p.id and pond_id=p.id) then return; end if;
  if p.planned_total_seed is null or p.planned_stocking_date is null or
      nullif(trim(p.hatchery_name),'') is null or p.check_tray_count < 1 then
    raise exception 'Complete the pond setup before starting a cycle';
  end if;
  -- The user supplies a combined seed total. No purchase or bonus split is
  -- inferred, and entering a hatchery name does not imply verified provenance.
  perform public.record_pond_stocking(p.id,null,p.hatchery_name,p.species,
    p.planned_total_seed,0,p.planned_stocking_date,p.id);
end $function$
;
REVOKE ALL ON FUNCTION public.start_quick_cycle(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.start_quick_cycle(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.validate_farm_pond_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists(select 1 from public.farm_members m join public.ponds p
      on p.farm_id=m.farm_id where m.id=new.farm_member_id and p.id=new.pond_id) then
    raise exception 'Assigned ponds must belong to the member farm' using errcode='23514';
  end if;
  return new;
end $function$
;
REVOKE ALL ON FUNCTION public.validate_farm_pond_assignment() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.validate_farm_timezone()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if not exists(select 1 from pg_catalog.pg_timezone_names where name=new.timezone) then
    raise exception 'Choose a valid farm timezone' using errcode='22023';
  end if;
  return new;
end $function$
;
REVOKE ALL ON FUNCTION public.validate_farm_timezone() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO anon;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO authenticated;

DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.count_samples'::regclass AND t.tgname='keep_record_pond' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.count_samples FOR EACH ROW EXECUTE FUNCTION keep_record_pond()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.count_samples.keep_record_pond. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "keep_record_pond" ON "public"."count_samples";
CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.count_samples FOR EACH ROW EXECUTE FUNCTION keep_record_pond();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.farm_member_pond_access'::regclass AND t.tgname='validate_farm_pond_assignment' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER validate_farm_pond_assignment BEFORE INSERT OR UPDATE ON public.farm_member_pond_access FOR EACH ROW EXECUTE FUNCTION validate_farm_pond_assignment()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.farm_member_pond_access.validate_farm_pond_assignment. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "validate_farm_pond_assignment" ON "public"."farm_member_pond_access";
CREATE TRIGGER validate_farm_pond_assignment BEFORE INSERT OR UPDATE ON public.farm_member_pond_access FOR EACH ROW EXECUTE FUNCTION validate_farm_pond_assignment();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.farms'::regclass AND t.tgname='validate_farm_timezone' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER validate_farm_timezone BEFORE INSERT OR UPDATE OF timezone ON public.farms FOR EACH ROW EXECUTE FUNCTION validate_farm_timezone()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.farms.validate_farm_timezone. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "validate_farm_timezone" ON "public"."farms";
CREATE TRIGGER validate_farm_timezone BEFORE INSERT OR UPDATE OF timezone ON public.farms FOR EACH ROW EXECUTE FUNCTION validate_farm_timezone();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.pond_feed_day_details'::regclass AND t.tgname='keep_record_pond' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.pond_feed_day_details FOR EACH ROW EXECUTE FUNCTION keep_record_pond()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.pond_feed_day_details.keep_record_pond. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "keep_record_pond" ON "public"."pond_feed_day_details";
CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.pond_feed_day_details FOR EACH ROW EXECUTE FUNCTION keep_record_pond();

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.count_samples'::regclass AND conname='count_samples_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."count_samples" ADD CONSTRAINT "count_samples_finite_values" CHECK ((count_value IS NULL OR count_value > '-Infinity'::numeric AND count_value < 'Infinity'::numeric) AND (sample_weight IS NULL OR sample_weight > '-Infinity'::numeric AND sample_weight < 'Infinity'::numeric) AND (sample_quantity IS NULL OR sample_quantity > '-Infinity'::numeric AND sample_quantity < 'Infinity'::numeric)) NOT VALID;
 ELSIF present<>'CHECK ((count_value IS NULL OR count_value > ''-Infinity''::numeric AND count_value < ''Infinity''::numeric) AND (sample_weight IS NULL OR sample_weight > ''-Infinity''::numeric AND sample_weight < ''Infinity''::numeric) AND (sample_quantity IS NULL OR sample_quantity > ''-Infinity''::numeric AND sample_quantity < ''Infinity''::numeric)) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: count_samples.count_samples_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.manual_expenses'::regclass AND conname='manual_expenses_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."manual_expenses" ADD CONSTRAINT "manual_expenses_finite_values" CHECK (amount IS NULL OR amount > '-Infinity'::numeric AND amount < 'Infinity'::numeric) NOT VALID;
 ELSIF present<>'CHECK (amount IS NULL OR amount > ''-Infinity''::numeric AND amount < ''Infinity''::numeric) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: manual_expenses.manual_expenses_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.pond_application_entries'::regclass AND conname='pond_application_entries_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."pond_application_entries" ADD CONSTRAINT "pond_application_entries_finite_values" CHECK ((quantity IS NULL OR quantity > '-Infinity'::numeric AND quantity < 'Infinity'::numeric) AND (amount IS NULL OR amount > '-Infinity'::numeric AND amount < 'Infinity'::numeric)) NOT VALID;
 ELSIF present<>'CHECK ((quantity IS NULL OR quantity > ''-Infinity''::numeric AND quantity < ''Infinity''::numeric) AND (amount IS NULL OR amount > ''-Infinity''::numeric AND amount < ''Infinity''::numeric)) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: pond_application_entries.pond_application_entries_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.pond_harvest_records'::regclass AND conname='pond_harvest_records_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."pond_harvest_records" ADD CONSTRAINT "pond_harvest_records_finite_values" CHECK ((weight_kg IS NULL OR weight_kg > '-Infinity'::numeric AND weight_kg < 'Infinity'::numeric) AND (count_per_kg IS NULL OR count_per_kg > '-Infinity'::numeric AND count_per_kg < 'Infinity'::numeric) AND (price_per_kg IS NULL OR price_per_kg > '-Infinity'::numeric AND price_per_kg < 'Infinity'::numeric) AND (total_price IS NULL OR total_price > '-Infinity'::numeric AND total_price < 'Infinity'::numeric)) NOT VALID;
 ELSIF present<>'CHECK ((weight_kg IS NULL OR weight_kg > ''-Infinity''::numeric AND weight_kg < ''Infinity''::numeric) AND (count_per_kg IS NULL OR count_per_kg > ''-Infinity''::numeric AND count_per_kg < ''Infinity''::numeric) AND (price_per_kg IS NULL OR price_per_kg > ''-Infinity''::numeric AND price_per_kg < ''Infinity''::numeric) AND (total_price IS NULL OR total_price > ''-Infinity''::numeric AND total_price < ''Infinity''::numeric)) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: pond_harvest_records.pond_harvest_records_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.pond_vibrio_reports'::regclass AND conname='pond_vibrio_reports_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."pond_vibrio_reports" ADD CONSTRAINT "pond_vibrio_reports_finite_values" CHECK ((yellow_colonies IS NULL OR yellow_colonies > '-Infinity'::numeric AND yellow_colonies < 'Infinity'::numeric) AND (green_colonies IS NULL OR green_colonies > '-Infinity'::numeric AND green_colonies < 'Infinity'::numeric) AND (total_bacteria_count IS NULL OR total_bacteria_count > '-Infinity'::numeric AND total_bacteria_count < 'Infinity'::numeric)) NOT VALID;
 ELSIF present<>'CHECK ((yellow_colonies IS NULL OR yellow_colonies > ''-Infinity''::numeric AND yellow_colonies < ''Infinity''::numeric) AND (green_colonies IS NULL OR green_colonies > ''-Infinity''::numeric AND green_colonies < ''Infinity''::numeric) AND (total_bacteria_count IS NULL OR total_bacteria_count > ''-Infinity''::numeric AND total_bacteria_count < ''Infinity''::numeric)) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: pond_vibrio_reports.pond_vibrio_reports_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.pond_water_reports'::regclass AND conname='pond_water_reports_finite_values';
 IF present IS NULL THEN
  ALTER TABLE public."pond_water_reports" ADD CONSTRAINT "pond_water_reports_finite_values" CHECK ((ph IS NULL OR ph > '-Infinity'::numeric AND ph < 'Infinity'::numeric) AND (dissolved_oxygen IS NULL OR dissolved_oxygen > '-Infinity'::numeric AND dissolved_oxygen < 'Infinity'::numeric) AND (salinity IS NULL OR salinity > '-Infinity'::numeric AND salinity < 'Infinity'::numeric) AND (temperature IS NULL OR temperature > '-Infinity'::numeric AND temperature < 'Infinity'::numeric) AND (total_alkalinity IS NULL OR total_alkalinity > '-Infinity'::numeric AND total_alkalinity < 'Infinity'::numeric) AND (bicarbonates IS NULL OR bicarbonates > '-Infinity'::numeric AND bicarbonates < 'Infinity'::numeric) AND (calcium IS NULL OR calcium > '-Infinity'::numeric AND calcium < 'Infinity'::numeric) AND (magnesium IS NULL OR magnesium > '-Infinity'::numeric AND magnesium < 'Infinity'::numeric) AND (total_hardness IS NULL OR total_hardness > '-Infinity'::numeric AND total_hardness < 'Infinity'::numeric) AND (potassium IS NULL OR potassium > '-Infinity'::numeric AND potassium < 'Infinity'::numeric) AND (total_ammonia IS NULL OR total_ammonia > '-Infinity'::numeric AND total_ammonia < 'Infinity'::numeric) AND (nitrates IS NULL OR nitrates > '-Infinity'::numeric AND nitrates < 'Infinity'::numeric) AND (total_green_colonies IS NULL OR total_green_colonies > '-Infinity'::numeric AND total_green_colonies < 'Infinity'::numeric) AND (total_yellow_colonies IS NULL OR total_yellow_colonies > '-Infinity'::numeric AND total_yellow_colonies < 'Infinity'::numeric) AND (sodium IS NULL OR sodium > '-Infinity'::numeric AND sodium < 'Infinity'::numeric)) NOT VALID;
 ELSIF present<>'CHECK ((ph IS NULL OR ph > ''-Infinity''::numeric AND ph < ''Infinity''::numeric) AND (dissolved_oxygen IS NULL OR dissolved_oxygen > ''-Infinity''::numeric AND dissolved_oxygen < ''Infinity''::numeric) AND (salinity IS NULL OR salinity > ''-Infinity''::numeric AND salinity < ''Infinity''::numeric) AND (temperature IS NULL OR temperature > ''-Infinity''::numeric AND temperature < ''Infinity''::numeric) AND (total_alkalinity IS NULL OR total_alkalinity > ''-Infinity''::numeric AND total_alkalinity < ''Infinity''::numeric) AND (bicarbonates IS NULL OR bicarbonates > ''-Infinity''::numeric AND bicarbonates < ''Infinity''::numeric) AND (calcium IS NULL OR calcium > ''-Infinity''::numeric AND calcium < ''Infinity''::numeric) AND (magnesium IS NULL OR magnesium > ''-Infinity''::numeric AND magnesium < ''Infinity''::numeric) AND (total_hardness IS NULL OR total_hardness > ''-Infinity''::numeric AND total_hardness < ''Infinity''::numeric) AND (potassium IS NULL OR potassium > ''-Infinity''::numeric AND potassium < ''Infinity''::numeric) AND (total_ammonia IS NULL OR total_ammonia > ''-Infinity''::numeric AND total_ammonia < ''Infinity''::numeric) AND (nitrates IS NULL OR nitrates > ''-Infinity''::numeric AND nitrates < ''Infinity''::numeric) AND (total_green_colonies IS NULL OR total_green_colonies > ''-Infinity''::numeric AND total_green_colonies < ''Infinity''::numeric) AND (total_yellow_colonies IS NULL OR total_yellow_colonies > ''-Infinity''::numeric AND total_yellow_colonies < ''Infinity''::numeric) AND (sodium IS NULL OR sodium > ''-Infinity''::numeric AND sodium < ''Infinity''::numeric)) NOT VALID' THEN
  RAISE EXCEPTION 'Unexpected constraint version: pond_water_reports.pond_water_reports_finite_values. No changes in this file were committed.';
 END IF;
END $constraint$;

DROP POLICY IF EXISTS "ponds_owner_insert" ON "public"."ponds";
CREATE POLICY "ponds_owner_insert" ON "public"."ponds" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((has_app_data_access() AND (created_by = auth.uid()) AND (EXISTS ( SELECT 1
   FROM farms f
  WHERE ((f.id = ponds.farm_id) AND (f.owner_user_id = auth.uid()) AND (f.archived_at IS NULL))))));

DROP POLICY IF EXISTS "counts_member_update" ON "public"."count_samples";
CREATE POLICY "counts_member_update" ON "public"."count_samples" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));

DROP POLICY IF EXISTS "feed_day_update" ON "public"."pond_feed_day_details";
CREATE POLICY "feed_day_update" ON "public"."pond_feed_day_details" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));

DROP POLICY IF EXISTS "apps_member_update" ON "public"."pond_application_entries";
CREATE POLICY "apps_member_update" ON "public"."pond_application_entries" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS 01/06: Pond access and validation updated. Existing records preserved.' AS result;
