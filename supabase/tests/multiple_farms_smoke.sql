\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_farms(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,phone_confirmed_at,raw_user_meta_data) values
 ('be100000-0000-0000-0000-000000000001','+919600000001',now(),'{"full_name":"Multiple farms owner"}'),
 ('be100000-0000-0000-0000-000000000002','+919600000002',now(),'{"full_name":"Farm A worker"}'),
 ('be100000-0000-0000-0000-000000000003','+919600000003',now(),'{"full_name":"Farm B manager"}');
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_farm_workspace('Farm A','Coast A','be200000-0000-0000-0000-000000000001');
select public.create_farm_workspace('Farm B','Coast B','be200000-0000-0000-0000-000000000002');
select pg_temp.assert_farms(public.create_farm_workspace('Farm A','Coast A','be200000-0000-0000-0000-000000000001')='be200000-0000-0000-0000-000000000001','creation retries return the same farm');
select pg_temp.assert_farms((select count(*)=2 from public.farms where owner_user_id=auth.uid()),'one owner has two farms');
do $$ begin
 begin perform public.create_farm_workspace('Farm A changed','Coast A','be200000-0000-0000-0000-000000000001'); raise exception 'FAILED replay payload'; exception when sqlstate '22023' then null; end;
 begin perform public.create_farm_workspace(' farm a ','Coast A',gen_random_uuid()); raise exception 'FAILED duplicate name'; exception when sqlstate '22023' then null; end;
end $$;
select public.create_pond_with_initial_costs(jsonb_build_object('id','be300000-0000-0000-0000-000000000001','farm_id','be200000-0000-0000-0000-000000000001','name','Same pond name','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object('id','be300000-0000-0000-0000-000000000002','farm_id','be200000-0000-0000-0000-000000000002','name','Same pond name','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_farm_pond_block('be200000-0000-0000-0000-000000000001','Same block',array['be300000-0000-0000-0000-000000000001'::uuid])->>'id' block_a \gset
select public.create_farm_pond_block('be200000-0000-0000-0000-000000000002','Same block',array['be300000-0000-0000-0000-000000000002'::uuid]);
select pg_temp.assert_farms(jsonb_array_length(public.get_farm_pond_organization('be200000-0000-0000-0000-000000000001')->'blocks')=1,'blocks are separate');
select pg_temp.assert_farms((public.get_farm_report_cycles('be200000-0000-0000-0000-000000000002')->'farm'->>'id')='be200000-0000-0000-0000-000000000002','reports can select second farm');
select pg_temp.assert_farms(jsonb_array_length(public.get_farm_report_cycles('be200000-0000-0000-0000-000000000001')->'ponds')=1,'report ponds do not overlap');
do $$ begin
 begin perform public.create_farm_pond_block('be200000-0000-0000-0000-000000000001','Mixed',array['be300000-0000-0000-0000-000000000002'::uuid]); raise exception 'FAILED cross-farm block'; exception when sqlstate '42501' then null; end;
end $$;
select public.add_store_purchase('be500000-0000-0000-0000-000000000001','be200000-0000-0000-0000-000000000001','Feed','Farm A feed','Farm A feed',null,1,'bags',25,'bags',2500,'2',current_date);
select public.add_store_purchase('be500000-0000-0000-0000-000000000002','be200000-0000-0000-0000-000000000002','Feed','Farm B feed','Farm B feed',null,1,'bags',25,'bags',3500,'2',current_date);
select to_jsonb(public.create_farm_invitation('be200000-0000-0000-0000-000000000001','+919600000002','WORKER',array['be300000-0000-0000-0000-000000000001'::uuid],'READ'))->>'invite_code' invitation_a \gset
select to_jsonb(public.create_farm_invitation('be200000-0000-0000-0000-000000000002','+919600000003','MANAGER'))->>'invite_code' invitation_b \gset
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000002',true);
select public.claim_farm_invitation(:'invitation_a');
select pg_temp.assert_farms((select count(*)=1 from public.farms),'worker sees only farm A');
select pg_temp.assert_farms(not exists(select 1 from public.feed_products where brand='Farm B feed'),'private feed names from farm B are hidden');
select pg_temp.assert_farms(public.can_access_pond('be300000-0000-0000-0000-000000000001') and not public.can_write_pond('be300000-0000-0000-0000-000000000001'),'read-only membership respected');
select pg_temp.assert_farms(not public.can_access_pond('be300000-0000-0000-0000-000000000002'),'farm A invitation grants no farm B pond access');
do $$ begin
 begin perform public.get_farm_team('be200000-0000-0000-0000-000000000002'); raise exception 'FAILED foreign team'; exception when sqlstate '42501' then null; end;
 begin perform public.get_farm_report_cycles('be200000-0000-0000-0000-000000000002'); raise exception 'FAILED foreign report'; exception when sqlstate '42501' then null; end;
 begin perform public.get_farm_overview_inputs('be200000-0000-0000-0000-000000000002'); raise exception 'FAILED foreign overview'; exception when sqlstate '42501' then null; end;
 begin perform public.create_farm_invitation('be200000-0000-0000-0000-000000000001','+919600000004','WORKER'); raise exception 'FAILED worker invited'; exception when sqlstate '42501' then null; end;
end $$;
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000003',true);
select public.claim_farm_invitation(:'invitation_b');
select pg_temp.assert_farms((select count(*)=1 from public.farms),'manager sees only farm B');
select pg_temp.assert_farms(public.can_write_pond('be300000-0000-0000-0000-000000000002'),'manager can write farm B');
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
select to_jsonb(public.create_farm_invitation('be200000-0000-0000-0000-000000000002','+919600000002','MANAGER'))->>'invite_code' separate_invitation_b \gset
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000002',true);
select public.claim_farm_invitation(:'separate_invitation_b');
select pg_temp.assert_farms(not public.can_write_pond('be300000-0000-0000-0000-000000000001') and public.can_write_pond('be300000-0000-0000-0000-000000000002'),'same user has independent roles in two farms');

select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
select pg_temp.assert_farms(jsonb_array_length(public.get_farm_team('be200000-0000-0000-0000-000000000001')->'members')=2,'farm A team separate');
select public.remove_farm_team_member('be200000-0000-0000-0000-000000000001',(select id from public.farm_members where farm_id='be200000-0000-0000-0000-000000000001' and user_id='be100000-0000-0000-0000-000000000002'));
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_farms(not public.is_farm_member('be200000-0000-0000-0000-000000000001'),'removal ends access');
select pg_temp.assert_farms(public.is_farm_member('be200000-0000-0000-0000-000000000002'),'removing membership in A preserves membership in B');
select set_config('request.jwt.claim.sub','be100000-0000-0000-0000-000000000001',true);
select public.reset_farm_data_cleanly(gen_random_uuid(),'be200000-0000-0000-0000-000000000001','Farm A');
select pg_temp.assert_farms(public.is_farm_member('be200000-0000-0000-0000-000000000002'),'farm B survives farm A reset');
select pg_temp.assert_farms((select count(*)=1 from public.ponds where farm_id='be200000-0000-0000-0000-000000000002'),'farm B ponds survive reset');
select pg_temp.assert_farms(jsonb_array_length(public.get_farm_team('be200000-0000-0000-0000-000000000002')->'members')=3,'farm B team survives reset');
rollback;
