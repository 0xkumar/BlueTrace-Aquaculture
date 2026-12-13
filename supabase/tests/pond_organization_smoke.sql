\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.assert_organization(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('eb100000-0000-0000-0000-000000000001','+919811111101','{"full_name":"Organization owner"}'),
 ('eb100000-0000-0000-0000-000000000002','+919811111102','{"full_name":"Organization other owner"}'),
 ('eb100000-0000-0000-0000-000000000003','+919811111103','{"full_name":"Organization member"}');
insert into public.farms(id,name,owner_user_id) values
 ('eb200000-0000-0000-0000-000000000001','Owner farm','eb100000-0000-0000-0000-000000000001'),
 ('eb200000-0000-0000-0000-000000000002','Other farm','eb100000-0000-0000-0000-000000000002');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level,status) values
 ('eb250000-0000-0000-0000-000000000001','eb200000-0000-0000-0000-000000000001',
  'eb100000-0000-0000-0000-000000000003','WORKER','READ','ACTIVE');
select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('eb300000-0000-0000-0000-000000000001','eb200000-0000-0000-0000-000000000001','Pond one','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('eb300000-0000-0000-0000-000000000002','eb200000-0000-0000-0000-000000000001','Pond two','VANNAMEI',1,'acre',4,'feet',auth.uid());
select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000002',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('eb300000-0000-0000-0000-000000000003','eb200000-0000-0000-0000-000000000002','Shared pond','VANNAMEI',1,'acre',4,'feet',auth.uid());
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('eb250000-0000-0000-0000-000000000001','eb300000-0000-0000-0000-000000000001','READ');
set local role authenticated;
select public.start_pond_cycle('eb300000-0000-0000-0000-000000000003','eb400000-0000-0000-0000-000000000001',100000,
 current_date,date_trunc('month',current_date)::date,4,'Shared hatchery','VANNAMEI',null,false);
select set_config('test.organization.code',public.set_pond_cycle_sharing(
 'eb300000-0000-0000-0000-000000000003','EVERYONE')->>'share_code',true);

select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000001',true);
select pg_temp.assert_organization(public.get_pond_organization()=
 '{"blocks":[],"starred_pond_ids":[],"starred_shared_codes":[]}'::jsonb,'New account organization is empty');
select set_config('test.organization.block',public.create_pond_block(E'  Block\t A  ',array[
 'eb300000-0000-0000-0000-000000000001'::uuid,'eb300000-0000-0000-0000-000000000001'::uuid])::text,true);
select pg_temp.assert_organization(current_setting('test.organization.block')::jsonb->>'name'='Block A'
 and jsonb_array_length(current_setting('test.organization.block')::jsonb->'pond_ids')=1,
 'Block names normalize whitespace and repeated selections deduplicate');
select pg_temp.assert_organization(public.create_pond_block('Empty block')->'pond_ids'='[]'::jsonb,'Empty blocks are allowed');
do $$ begin
 begin perform public.create_pond_block('BLOCK A'); raise exception 'FAILED: Duplicate block name'; exception when sqlstate '22023' then null; end;
 begin perform public.create_pond_block(' '); raise exception 'FAILED: Empty block name'; exception when sqlstate '22023' then null; end;
 begin perform public.create_pond_block(repeat('x',61)); raise exception 'FAILED: Long block name'; exception when sqlstate '22023' then null; end;
 begin perform public.create_pond_block('Overlap',array['eb300000-0000-0000-0000-000000000001'::uuid]);
  raise exception 'FAILED: Pond assigned twice'; exception when sqlstate '22023' then null; end;
 begin perform public.create_pond_block('Other farmer',array['eb300000-0000-0000-0000-000000000003'::uuid]);
  raise exception 'FAILED: Other farmer pond assigned'; exception when sqlstate '42501' then null; end;
 begin perform public.create_pond_block('Invalid selection',array[null::uuid]);
  raise exception 'FAILED: Null pond assigned'; exception when sqlstate '42501' then null; end;
 begin perform public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000003');
  raise exception 'FAILED: Other farmer private pond starred'; exception when sqlstate '42501' then null; end;
 begin perform public.set_pond_starred(); raise exception 'FAILED: Empty star target'; exception when sqlstate '22023' then null; end;
 begin perform public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000001',p_shared_code=>'a1b2c3');
  raise exception 'FAILED: Ambiguous star target'; exception when sqlstate '22023' then null; end;
 begin perform public.set_pond_starred(p_shared_code=>current_setting('test.organization.code'));
  raise exception 'FAILED: Star bypassed exact-ID lookup'; exception when sqlstate '42501' then null; end;
end $$;
select pg_temp.assert_organization(jsonb_array_length(public.get_pond_organization()->'blocks')=2,
 'Invalid creates leave no partial blocks');
select set_config('test.organization.edit',public.update_pond_block(
 (current_setting('test.organization.block')::jsonb->>'id')::uuid,E'  Renamed\tBlock  ',array[
 'eb300000-0000-0000-0000-000000000001'::uuid,'eb300000-0000-0000-0000-000000000002'::uuid,
 'eb300000-0000-0000-0000-000000000002'::uuid])::text,true);
select pg_temp.assert_organization(current_setting('test.organization.edit')::jsonb->>'name'='Renamed Block'
 and current_setting('test.organization.edit')::jsonb->>'id'=current_setting('test.organization.block')::jsonb->>'id'
 and jsonb_array_length(current_setting('test.organization.edit')::jsonb->'pond_ids')=2,
 'Editing preserves block identity, normalizes names, adds ponds and deduplicates selections');
select public.update_pond_block((current_setting('test.organization.block')::jsonb->>'id')::uuid,
 'Renamed Block',array['eb300000-0000-0000-0000-000000000002'::uuid]);
select public.create_pond_block('Released pond',array['eb300000-0000-0000-0000-000000000001'::uuid]);
do $$ declare v_block uuid:=(current_setting('test.organization.block')::jsonb->>'id')::uuid; begin
 begin perform public.update_pond_block(v_block,'Empty block'); raise exception 'FAILED: Edit duplicate name'; exception when sqlstate '22023' then null; end;
 begin perform public.update_pond_block(v_block,' '); raise exception 'FAILED: Edit empty name'; exception when sqlstate '22023' then null; end;
 begin perform public.update_pond_block(v_block,repeat('x',61)); raise exception 'FAILED: Edit long name'; exception when sqlstate '22023' then null; end;
 begin perform public.update_pond_block(v_block,'Must not save',array['eb300000-0000-0000-0000-000000000001'::uuid]);
  raise exception 'FAILED: Edit steals assigned pond'; exception when sqlstate '22023' then null; end;
 begin perform public.update_pond_block(v_block,'Must not save',array['eb300000-0000-0000-0000-000000000003'::uuid]);
  raise exception 'FAILED: Edit adds inaccessible pond'; exception when sqlstate '42501' then null; end;
 begin perform public.update_pond_block(v_block,'Must not save',array[null::uuid]);
  raise exception 'FAILED: Edit accepts null pond'; exception when sqlstate '42501' then null; end;
 begin perform public.update_pond_block(gen_random_uuid(),'Missing block');
  raise exception 'FAILED: Edit missing block'; exception when sqlstate '42501' then null; end;
end $$;
select pg_temp.assert_organization(exists(select 1 from jsonb_array_elements(public.get_pond_organization()->'blocks') b
 where b->>'name'='Renamed Block' and b->'pond_ids'='["eb300000-0000-0000-0000-000000000002"]'::jsonb),
 'Rejected edits leave both name and memberships unchanged');
select pg_temp.assert_organization(public.update_pond_block(
 (current_setting('test.organization.block')::jsonb->>'id')::uuid,'Renamed Block','{}')->'pond_ids'='[]'::jsonb,
 'Removing all ponds retains an empty block');
select public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000001');
select public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000001');
select pg_temp.assert_organization(public.get_pond_organization()->'starred_pond_ids'=
 '["eb300000-0000-0000-0000-000000000001"]'::jsonb,'Repeated star writes are idempotent');
select pg_temp.assert_organization(public.get_starred_shared_pond(current_setting('test.organization.code')) is null,
 'Unsaved public codes cannot use the bookmark refresh endpoint');
select public.search_shared_pond_cycle(current_setting('test.organization.code'));
select public.set_pond_starred(p_shared_code=>'  '||upper(current_setting('test.organization.code'))||'  ');
select pg_temp.assert_organization(public.get_starred_shared_pond(current_setting('test.organization.code'))->'pond'->>'id'=
 'eb300000-0000-0000-0000-000000000003','Saved public cycle refresh resolves current allowlisted data');
select pg_temp.assert_organization(jsonb_array_length(public.get_pond_organization()->'starred_shared_codes')=1
 and public.get_pond_organization()::text not like '%Shared pond%','Organization stores only public codes');
do $$ begin
 begin perform count(*) from public.pond_blocks; raise exception 'FAILED: Direct personal-table read'; exception when sqlstate '42501' then null; end;
 begin insert into public.pond_stars values('eb100000-0000-0000-0000-000000000002','eb300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Direct foreign-account star write'; exception when sqlstate '42501' then null; end;
end $$;
reset role;
select pg_temp.assert_organization((select attempts=1 from public.pond_share_lookup_limits
 where user_id='eb100000-0000-0000-0000-000000000001' and scope='SEARCH'),
 'Saved bookmark refresh preserves the discovery search budget');

set local role authenticated;
select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_organization(public.get_pond_organization()->'blocks'='[]'::jsonb
 and public.get_pond_organization()->'starred_pond_ids'='[]'::jsonb,'Another account sees no owner organization');
do $$ begin
 begin perform public.update_pond_block((current_setting('test.organization.block')::jsonb->>'id')::uuid,'Foreign edit');
  raise exception 'FAILED: Edit another account block'; exception when sqlstate '42501' then null; end;
end $$;
select public.create_pond_block('Block A',array['eb300000-0000-0000-0000-000000000003'::uuid]);
select pg_temp.assert_organization(public.get_starred_shared_pond(current_setting('test.organization.code')) is null,
 'Saved bookmark membership is account-specific');
select public.set_pond_cycle_sharing('eb300000-0000-0000-0000-000000000003','PRIVATE');
select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000001',true);
select pg_temp.assert_organization(public.get_starred_shared_pond(current_setting('test.organization.code')) is null,
 'Revoked sharing immediately hides saved public farming records');
select public.set_pond_starred(p_shared_code=>current_setting('test.organization.code'),p_starred=>false);
select pg_temp.assert_organization(public.get_pond_organization()->'starred_shared_codes'='[]'::jsonb,
 'Revoked public bookmarks can still be removed');

select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000003',true);
select public.create_pond_block('Block A',array['eb300000-0000-0000-0000-000000000001'::uuid]);
select public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000001');
do $$ begin
 begin perform public.create_pond_block('Out of scope',array['eb300000-0000-0000-0000-000000000002'::uuid]);
  raise exception 'FAILED: Member used unassigned pond'; exception when sqlstate '42501' then null; end;
end $$;
reset role;
update public.farm_members set status='REMOVED' where id='eb250000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.assert_organization(public.get_pond_organization()->'blocks'->0->'pond_ids'='[]'::jsonb
 and public.get_pond_organization()->'starred_pond_ids'='[]'::jsonb,'Lost farm access removes private pond references from responses');
select public.set_pond_starred(p_pond=>'eb300000-0000-0000-0000-000000000001',p_starred=>false);
reset role;
update public.profiles set status='SUSPENDED' where id='eb100000-0000-0000-0000-000000000003';
set local role authenticated;
do $$ begin
 begin perform public.get_pond_organization(); raise exception 'FAILED: Suspended account read'; exception when sqlstate '42501' then null; end;
 begin perform public.create_pond_block('Blocked'); raise exception 'FAILED: Suspended account write'; exception when sqlstate '42501' then null; end;
 begin perform public.update_pond_block((current_setting('test.organization.block')::jsonb->>'id')::uuid,'Blocked'); raise exception 'FAILED: Suspended account edit'; exception when sqlstate '42501' then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
 begin perform public.get_pond_organization(); raise exception 'FAILED: Anonymous organization read'; exception when sqlstate '42501' then null; end;
 begin perform public.update_pond_block((current_setting('test.organization.block')::jsonb->>'id')::uuid,'Blocked'); raise exception 'FAILED: Anonymous block edit'; exception when sqlstate '42501' then null; end;
end $$;
reset role;
rollback;
