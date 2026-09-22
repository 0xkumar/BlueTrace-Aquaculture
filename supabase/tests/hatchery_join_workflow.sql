begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select no_plan();

insert into auth.users(id,phone,raw_user_meta_data) values
 ('71000000-0000-0000-0000-000000000001','+917100000001','{"full_name":"Applicant One","user_type":"HATCHERY"}'),
 ('71000000-0000-0000-0000-000000000002','+917100000002','{"full_name":"Applicant Two","user_type":"HATCHERY"}'),
 ('71000000-0000-0000-0000-000000000003','+917100000003','{"full_name":"Marketplace Farmer"}'),
 ('71000000-0000-0000-0000-000000000004','+917100000004','{"full_name":"Platform Admin"}');
update profiles set user_type='ADMIN' where id='71000000-0000-0000-0000-000000000004';
insert into farms(id,owner_user_id,name) values
 ('72000000-0000-0000-0000-000000000001','71000000-0000-0000-0000-000000000003','Marketplace farm');

select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select lives_ok($$select submit_hatchery_join_request('Coastal Hatchery','Applicant One','+917100000001','Gudivada','Coastal Road','LIC-101',true,false,'Seasonal Vannamei supply')$$,'hatchery submits join request');
select is((select status::text from hatchery_join_requests),'PENDING','new application waits for admin');
select is((select count(*)::int from hatchery_profiles where user_id=auth.uid()),0,'submission does not self-publish a profile');
select throws_ok($$select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id=auth.uid()),true,null)$$,'42501',null,'hatchery cannot approve itself');
select throws_ok($$insert into hatchery_profiles(user_id,company_name,mobile,verification_status) values(auth.uid(),'Fake','1','VERIFIED')$$,'42501',null,'hatchery cannot insert an approved profile directly');
select throws_ok($$select set_initial_user_type('FARMER')$$,'P0001',null,'role locks after submitting a business application');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select is((select count(*)::int from hatchery_profiles),0,'farmers cannot see a pending hatchery');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select is((select count(*)::int from hatchery_join_requests where status='PENDING'),1,'admin sees pending request');
select lives_ok($$select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000001'),true,'Documents checked')$$,'admin approves request');
select is((select status::text from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000001'),'APPROVED','application records approval');
select is((select verification_status::text from hatchery_profiles where user_id='71000000-0000-0000-0000-000000000001'),'VERIFIED','approval creates verified profile');
select is((select count(*)::int from hatchery_species_availability where is_available),1,'initial seed availability is published');
select ok(exists(select 1 from audit_logs where action='HATCHERY_JOIN_APPROVED'),'approval is audited');
select ok(exists(select 1 from notifications where type='HATCHERY_APPROVED'),'applicant is notified');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select is((select count(*)::int from hatchery_profiles where verification_status='VERIFIED'),1,'farmer now sees approved hatchery');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select throws_ok($$update hatchery_profiles set verification_status='SUSPENDED' where user_id=auth.uid()$$,'42501',null,'hatchery cannot change its verification state');
select lives_ok($$update hatchery_profiles set mobile='+917100000099' where user_id=auth.uid()$$,'approved hatchery can update allowed contact field');
select throws_ok($$select submit_hatchery_join_request('Again','Applicant One','+917100000001','Gudivada',null,null,true,false,null)$$,'P0001',null,'approved hatchery cannot reapply');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select lives_ok($$select submit_hatchery_join_request('Second Hatchery','Applicant Two','+917100000002','Nellore',null,null,true,true,null)$$,'second hatchery applies');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select throws_ok($$select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000002'),false,null)$$,'P0001',null,'rejection requires a reason');
select lives_ok($$select review_hatchery_join_request((select id from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000002'),false,'Registration document is unclear')$$,'admin rejects with reason');
select is((select status::text from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000002'),'REJECTED','rejection state is stored');
select is((select review_note from hatchery_join_requests where applicant_user_id='71000000-0000-0000-0000-000000000002'),'Registration document is unclear','hatchery receives actionable reason');
select is((select count(*)::int from hatchery_profiles where user_id='71000000-0000-0000-0000-000000000002'),0,'rejected hatchery is not published');

reset role;
select set_config('request.jwt.claim.sub','71000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select lives_ok($$select submit_hatchery_join_request('Second Hatchery','Applicant Two','+917100000002','Nellore',null,'LIC-202',true,true,'Updated document')$$,'rejected hatchery can correct and resubmit');
select is((select status::text from hatchery_join_requests where applicant_user_id=auth.uid()),'PENDING','resubmission returns to pending');
select is((select review_note from hatchery_join_requests where applicant_user_id=auth.uid()),null::text,'old rejection note is cleared');

reset role;
select * from finish();
rollback;
