\set ON_ERROR_STOP on
begin;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('81000000-0000-0000-0000-000000000001','+918100000001','{"full_name":"Hatchery Owner","user_type":"HATCHERY"}'),
 ('81000000-0000-0000-0000-000000000002','+918100000002','{"full_name":"Farmer"}'),
 ('81000000-0000-0000-0000-000000000003','+918100000003','{"full_name":"Admin"}'),
 ('81000000-0000-0000-0000-000000000004','+918100000004','{"full_name":"Rejected Owner","user_type":"HATCHERY"}');
update profiles set user_type='ADMIN' where id='81000000-0000-0000-0000-000000000003';
insert into farms(id,owner_user_id,name) values
 ('82000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000002','Test Farm');

select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select submit_hatchery_join_request('Coastal Hatchery','Hatchery Owner','+918100000001','Gudivada','Coastal Road','LIC-101',true,false,'Vannamei supplier');
do $$ begin
  if (select count(*) from hatchery_profiles)<>0 then raise exception 'pending hatchery was published'; end if;
  begin
    perform review_hatchery_join_request((select id from hatchery_join_requests),true,null);
    raise exception 'self approval unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
end $$;

reset role;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id='81000000-0000-0000-0000-000000000001'),true,'Documents checked');
do $$ begin
  if (select status from hatchery_join_requests where applicant_user_id='81000000-0000-0000-0000-000000000001')<>'APPROVED' then raise exception 'application not approved'; end if;
  if (select verification_status from hatchery_profiles where user_id='81000000-0000-0000-0000-000000000001')<>'VERIFIED' then raise exception 'profile not verified'; end if;
  if (select count(*) from hatchery_species_availability where is_available)<>1 then raise exception 'availability not created'; end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
  begin
    update hatchery_profiles set verification_status='SUSPENDED' where user_id=auth.uid();
    raise exception 'verification update unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
end $$;

reset role;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
  if (select count(*) from hatchery_profiles where verification_status='VERIFIED')<>1 then raise exception 'approved hatchery not visible to farmer'; end if;
end $$;
select request_seed_purchase(
  '82000000-0000-0000-0000-000000000001',
  (select id from hatchery_profiles where user_id='81000000-0000-0000-0000-000000000001'),
  'VANNAMEI',700000,100000,null::numeric,'PER_1000_PL',current_date,'BATCH-OPTIONAL-PRICE',
  '83000000-0000-0000-0000-000000000001');
do $$ begin
  if (select price_per_seed from seed_agreements where batch_lot='BATCH-OPTIONAL-PRICE') is not null then raise exception 'missing price became non-null'; end if;
  if (select status from seed_agreements where batch_lot='BATCH-OPTIONAL-PRICE')<>'PENDING' then raise exception 'purchase not pending'; end if;
end $$;

reset role;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select respond_seed_purchase((select id from seed_agreements where batch_lot='BATCH-OPTIONAL-PRICE'),true,null);

reset role;
do $$ begin
  if (select status from seed_agreements where batch_lot='BATCH-OPTIONAL-PRICE')<>'CONFIRMED' then raise exception 'mutual purchase not confirmed'; end if;
  if not exists(select 1 from notifications where type='SEED_PURCHASE_REQUEST') then raise exception 'hatchery request notification missing'; end if;
  if not exists(select 1 from notifications where type='SEED_PURCHASE_ACCEPTED') then raise exception 'farmer acceptance notification missing'; end if;
  if not exists(select 1 from audit_logs where action='HATCHERY_JOIN_APPROVED') then raise exception 'approval audit missing'; end if;
end $$;

select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select submit_hatchery_join_request('Second Hatchery','Rejected Owner','+918100000004','Nellore',null,null,true,true,null);
reset role;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id='81000000-0000-0000-0000-000000000004'),false,'Licence is unclear');
reset role;
do $$ begin
  if (select status from hatchery_join_requests where applicant_user_id='81000000-0000-0000-0000-000000000004')<>'REJECTED' then raise exception 'rejection not stored'; end if;
  if exists(select 1 from hatchery_profiles where user_id='81000000-0000-0000-0000-000000000004') then raise exception 'rejected hatchery was published'; end if;
end $$;

select 'HATCHERY_WORKFLOW_SMOKE_OK' as result;
rollback;
