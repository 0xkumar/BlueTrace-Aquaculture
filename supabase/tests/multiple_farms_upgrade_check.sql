\set ON_ERROR_STOP on
begin;
do $$ begin
 if (select count(*) from public.pond_blocks where user_id='bf100000-0000-0000-0000-000000000001' and name='Mixed legacy block')<>2 then raise exception 'Legacy block was not split by farm'; end if;
 if exists(select 1 from public.pond_block_members m join public.ponds p on p.id=m.pond_id join public.pond_blocks b on b.id=m.block_id where m.user_id='bf100000-0000-0000-0000-000000000001' and b.farm_id<>p.farm_id) then raise exception 'Legacy block contains a pond from another farm'; end if;
 if (select count(*) from public.pond_block_members where user_id='bf100000-0000-0000-0000-000000000001')<>2 then raise exception 'Legacy block lost pond membership'; end if;
 if not exists(select 1 from public.pond_blocks where id='bf400000-0000-0000-0000-000000000002' and farm_id='bf200000-0000-0000-0000-000000000001') then raise exception 'Empty legacy block did not stay with the previous default farm'; end if;
end $$;
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',true);
select public.reset_farm_data_cleanly(gen_random_uuid(),'bf200000-0000-0000-0000-000000000001','Legacy farm A');
select public.reset_farm_data_cleanly(gen_random_uuid(),'bf200000-0000-0000-0000-000000000002','Legacy farm B');
commit;
