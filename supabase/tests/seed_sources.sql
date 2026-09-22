begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select no_plan();
insert into auth.users(id,phone,raw_user_meta_data) values
 ('11000000-0000-0000-0000-000000000001','+911000000001','{"full_name":"Seed Farmer"}'),
 ('11000000-0000-0000-0000-000000000002','+911000000002','{"full_name":"Hatchery","user_type":"HATCHERY"}'),
 ('11000000-0000-0000-0000-000000000003','+911000000003','{"full_name":"Other Farmer"}');
insert into farms(id,owner_user_id,name) values
 ('22000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','Seed farm'),
 ('22000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000003','Other farm');
insert into hatchery_profiles(id,user_id,company_name,mobile,verification_status) values
 ('33000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000002','Listed hatchery','+911000000002','VERIFIED');
insert into ponds(id,farm_id,name,species,purchased_pl,created_by,boundary_geojson) values
 ('44000000-0000-0000-0000-000000000001','22000000-0000-0000-0000-000000000001','Pond 1','VANNAMEI',0,'11000000-0000-0000-0000-000000000001','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'),
 ('44000000-0000-0000-0000-000000000002','22000000-0000-0000-0000-000000000001','Pond 2','VANNAMEI',0,'11000000-0000-0000-0000-000000000001','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}');
select is((select stocking_date from ponds where name='Pond 1'),null::date,'pond can exist before stocking');
select is((select count(*)::int from pond_crop_cycles),0,'empty ponds have no invented crop');

select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select lives_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',700000,100000,400,'PER_1000_PL',current_date,'BATCH-1','55000000-0000-0000-0000-000000000001')$$,'farmer requests purchase with selected farm and hatchery IDs');
select is((select status::text from seed_agreements where batch_lot='BATCH-1'),'PENDING','request needs hatchery confirmation');
select is((select farm_name_snapshot from seed_agreements where batch_lot='BATCH-1'),'Seed farm','farm name filled server-side');
select is((select farmer_name_snapshot from seed_agreements where batch_lot='BATCH-1'),'Seed Farmer','farmer identity filled server-side');
select lives_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',700000,100000,400,'PER_1000_PL',current_date,'BATCH-1','55000000-0000-0000-0000-000000000001')$$,'retry is idempotent');
select is((select count(*)::int from seed_agreements),1,'retry creates no duplicate purchase');
select lives_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',1000,100,null,'PER_1000_PL',current_date,'NO-PRICE','55000000-0000-0000-0000-000000000009')$$,'farmer may omit the optional price');
select is((select price_per_seed from seed_agreements where batch_lot='NO-PRICE'),null::numeric,'missing price stays null rather than becoming zero');
reset role;
delete from seed_agreements where batch_lot='NO-PRICE';
set local role authenticated;
select throws_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',900000,100000,400,'PER_1000_PL',current_date,'BATCH-1','55000000-0000-0000-0000-000000000001')$$,'P0001',null,'reusing key with new quantities rejected');
select throws_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000002','33000000-0000-0000-0000-000000000001','VANNAMEI',1,0,1,'PER_PL',current_date,null,gen_random_uuid())$$,'42501',null,'cannot use another farmer farm');
select throws_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',-1,0,1,'PER_PL',current_date,null,gen_random_uuid())$$,'P0001',null,'negative PL rejected');
select throws_ok($$select request_seed_purchase('22000000-0000-0000-0000-000000000001','33000000-0000-0000-0000-000000000001','VANNAMEI',1,0,'NaN','PER_PL',current_date,null,gen_random_uuid())$$,'P0001',null,'nonfinite price rejected');
select throws_ok($$select respond_seed_purchase((select id from seed_agreements limit 1),true)$$,'42501',null,'farmer cannot self-confirm hatchery purchase');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',(select id from seed_agreements limit 1),null,'VANNAMEI',175000,25000,current_date,gen_random_uuid())$$,'P0001',null,'unconfirmed purchase cannot be stocked');

reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select is((select count(*)::int from seed_agreements),1,'hatchery sees its request');
select lives_ok($$select respond_seed_purchase((select id from seed_agreements limit 1),true)$$,'hatchery accepts');
select lives_ok($$select respond_seed_purchase((select id from seed_agreements limit 1),true)$$,'accept retry harmless');
select is((select status::text from seed_agreements limit 1),'CONFIRMED','both parties agreed');
select throws_ok($$select respond_seed_purchase((select id from seed_agreements limit 1),false,'Changed mind')$$,'P0001',null,'cannot reverse an accepted purchase');

reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select lives_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',(select id from seed_agreements limit 1),null,'VANNAMEI',175000,25000,current_date,'66000000-0000-0000-0000-000000000001')$$,'stock purchased and bonus PL into Pond 1');
select is((select total_stocked_pl from ponds where name='Pond 1'),200000::bigint,'pond totals derive from stocking ledger');
select is((select count(*)::int from pond_crop_cycles),1,'first stocking starts one crop');
select lives_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',(select id from seed_agreements limit 1),null,'VANNAMEI',175000,25000,current_date,'66000000-0000-0000-0000-000000000001')$$,'stocking retry is idempotent');
select is((select total_stocked_pl from ponds where name='Pond 1'),200000::bigint,'retry does not double stock');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',(select id from seed_agreements limit 1),null,'VANNAMEI',175001,25000,current_date,'66000000-0000-0000-0000-000000000001')$$,'P0001',null,'cannot change details of an already-used stocking request');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000002',(select id from seed_agreements limit 1),null,'VANNAMEI',600000,0,current_date,gen_random_uuid())$$,'P0001',null,'cannot overallocate purchased PL across ponds');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000002',(select id from seed_agreements limit 1),null,'VANNAMEI',1,80000,current_date,gen_random_uuid())$$,'P0001',null,'bonus has its own enforced balance');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000002',(select id from seed_agreements limit 1),null,'TIGER',1,0,current_date,gen_random_uuid())$$,'P0001',null,'species cannot differ from purchase');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000002',(select id from seed_agreements limit 1),null,'VANNAMEI',1,0,current_date-1,gen_random_uuid())$$,'P0001',null,'stocking cannot predate collection');
select lives_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000002',(select id from seed_agreements limit 1),null,'VANNAMEI',525000,75000,current_date,gen_random_uuid())$$,'remaining purchase can go to Pond 2');
select is((select sum(total_pl)::bigint from pond_seed_stockings),800000::bigint,'stocking balances with received PL');
select lives_ok($$select correct_pond_stocking((select id from pond_seed_stockings where pond_id='44000000-0000-0000-0000-000000000001'),175000,25000,current_date)$$,'same-source correction is permitted for 48 hours');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',null,'Outside supplier','VANNAMEI',50000,0,current_date,gen_random_uuid())$$,'P0001',null,'second stocking source is blocked for the pond');
select is((select total_stocked_pl from ponds where name='Pond 1'),200000::bigint,'correction keeps one authoritative pond total');
select throws_ok($$update ponds set purchased_pl=900000 where name='Pond 1'$$,'42501',null,'clients cannot forge authoritative pond stock total');
select throws_ok($$update pond_seed_stockings set purchased_pl=900000$$,'42501',null,'source records cannot be edited directly');
select throws_ok($$select allocate_seed_to_pond((select id from seed_agreements limit 1),'44000000-0000-0000-0000-000000000001',900000)$$,'P0001',null,'old allocation endpoint cannot bypass ledger');
reset role;
select ok(exists(select 1 from audit_logs where action='POND_STOCKED'),'stocking has audit trail');
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select is((select count(*)::int from pond_seed_stockings),2,'hatchery sees only its purchase destinations, not external-source records');
select is((select count(*)::int from ponds),0,'hatchery does not gain unrelated pond access');
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select is((select count(*)::int from seed_agreements),0,'unrelated farmer cannot read purchases');
select is((select count(*)::int from pond_seed_stockings),0,'unrelated farmer cannot read provenance');
select throws_ok($$select record_pond_stocking('44000000-0000-0000-0000-000000000001',null,'Fake','VANNAMEI',1,0,current_date,gen_random_uuid())$$,'42501',null,'unrelated farmer cannot stock this pond');
reset role;
select * from finish();
rollback;
