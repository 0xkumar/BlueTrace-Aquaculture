\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','ac100000-0000-0000-0000-000000000001',false);
create function pg_temp.check_cycle_race(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select pg_temp.check_cycle_race((select count(*)=1 from public.pond_crop_cycles
 where pond_id in ('ac300000-0000-0000-0000-000000000001','ac300000-0000-0000-0000-000000000002')),
 'Only one concurrent pond starts from the shared balance');
select pg_temp.check_cycle_race((public.get_store_pl_balance('ac200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=40,
 'Concurrent starts leave one nonnegative balance');
select pg_temp.check_cycle_race((select count(*)=1 from public.pond_seed_stockings
 where pond_id in ('ac300000-0000-0000-0000-000000000001','ac300000-0000-0000-0000-000000000002')),
 'Failed concurrent start leaves no stocking');
select pg_temp.check_cycle_race((public.get_store_pl_balance('ac200000-0000-0000-0000-000000000002')->>'total_pl')::bigint=40,
 'Cycle versus manual removal cannot overspend PL');
select pg_temp.check_cycle_race((select count(*)=1 from public.store_pl_records
 where farm_id='ac200000-0000-0000-0000-000000000002' and removing),'Exactly one cycle/removal transfer commits');
select pg_temp.check_cycle_race((select count(*)=(select count(*) from public.store_pl_records
 where id='ac400000-0000-0000-0000-000000000003') from public.pond_crop_cycles
 where id='ac400000-0000-0000-0000-000000000003'),'Cycle existence and Store debit commit together');
