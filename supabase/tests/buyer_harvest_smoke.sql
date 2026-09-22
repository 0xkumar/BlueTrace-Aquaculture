\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('91000000-0000-0000-0000-000000000001','+919100000001','{"user_type":"FARMER","full_name":"Farmer"}'),
 ('91000000-0000-0000-0000-000000000002','+919100000002','{"full_name":"Admin"}'),
 ('91000000-0000-0000-0000-000000000003','+919100000003','{"user_type":"BUYER","full_name":"Buyer One"}'),
 ('91000000-0000-0000-0000-000000000004','+919100000004','{"user_type":"BUYER","full_name":"Buyer Two"}'),
 ('91000000-0000-0000-0000-000000000005','+919100000005','{"user_type":"BUYER","full_name":"Pending Buyer"}');
update public.profiles set user_type='ADMIN' where id='91000000-0000-0000-0000-000000000002';
insert into public.farms(id,owner_user_id,name) values('92000000-0000-0000-0000-000000000001','91000000-0000-0000-0000-000000000001','Privacy Farm');
insert into public.ponds(id,farm_id,name,species,purchased_pl,bonus_pl,created_by,boundary_geojson) values
 ('93000000-0000-0000-0000-000000000001','92000000-0000-0000-0000-000000000001','North','VANNAMEI',0,0,'91000000-0000-0000-0000-000000000001','{"type":"Polygon","coordinates":[[[80,16],[80.001,16],[80.001,16.001],[80,16.001],[80,16]]]}');

select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 begin
  perform public.submit_buyer_join_request('One','Owner','plain text instead of phone','Nellore');
  raise exception 'invalid phone accepted';
 exception when raise_exception then if sqlerrm='invalid phone accepted' then raise; end if; end;
end $$;
select public.submit_buyer_join_request('Buyer One','Owner','+919100000003','Nellore') as request_one \gset
do $$ begin
 if exists(select 1 from public.buyer_profiles) then raise exception 'pending applicant got a profile'; end if;
 begin
  perform public.review_buyer_join_request((select id from public.buyer_join_requests),true);
  raise exception 'self approval succeeded';
 exception when insufficient_privilege then null; end;
 begin
  insert into public.buyer_profiles(user_id,company_name,mobile,verification_status) values(auth.uid(),'Bypass','+919100000003','VERIFIED');
  raise exception 'direct creation succeeded';
 exception when insufficient_privilege then null; end;
 begin
  perform public.set_initial_user_type('FARMER');
  raise exception 'role changed after application';
 exception when raise_exception then if sqlerrm='role changed after application' then raise; end if; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.submit_buyer_join_request('Buyer Two','Owner','+919100000004','Nellore') as request_two \gset
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000005',true);
set local role authenticated;
select public.submit_buyer_join_request('Pending Buyer','Owner','+919100000005','Nellore') as request_pending \gset
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select public.review_buyer_join_request(:'request_one',true);
select public.review_buyer_join_request(:'request_two',false,'Correct your business address');
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000004',true);
set local role authenticated;
do $$ begin
 if (select status from public.buyer_join_requests)<>'REJECTED' then raise exception 'not rejected'; end if;
end $$;
select public.submit_buyer_join_request('Buyer Two','Owner','+919100000004','Nellore','Corrected address') as request_two \gset
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select public.review_buyer_join_request(:'request_two',true);
select public.publish_harvest_opportunity('93000000-0000-0000-0000-000000000001',50,2500,current_date+2,'Transport to be agreed',array(select id from public.buyer_profiles)) as opportunity \gset
select id as invite_one from public.harvest_invites where buyer_id=(select id from public.buyer_profiles where user_id='91000000-0000-0000-0000-000000000003') \gset
select id as invite_two from public.harvest_invites where buyer_id=(select id from public.buyer_profiles where user_id='91000000-0000-0000-0000-000000000004') \gset
select public.send_harvest_message(:'invite_one','Private message for buyer one');
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 if (select count(*) from public.harvest_invites)<>1 then raise exception 'other buyer identity leaked'; end if;
 if (select count(id) from public.harvest_opportunities)<>1 then raise exception 'invitation not visible'; end if;
 if (select count(*) from public.buyer_profiles)<>1 then raise exception 'buyer directory leaked'; end if;
 begin
  update public.buyer_profiles set verification_status='VERIFIED';
  raise exception 'verification write allowed';
 exception when insufficient_privilege then null; end;
end $$;
select public.send_harvest_message(:'invite_one','Spot payment including transport',300) as quote_one \gset
select set_config('test.other_invite',:'invite_two',true);
do $$ begin
 begin
  perform public.send_harvest_message(current_setting('test.other_invite')::uuid,'Stolen thread',500);
  raise exception 'cross buyer message allowed';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000004',true);
set local role authenticated;
do $$ begin
 if exists(select 1 from public.harvest_messages) then raise exception 'private chat leaked'; end if;
end $$;
select public.send_harvest_message(:'invite_two','Spot payment, transport included',320) as quote_two \gset
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000005',true);
set local role authenticated;
do $$ begin
 if exists(select id from public.harvest_opportunities) or exists(select 1 from public.harvest_invites) or exists(select 1 from public.harvest_messages) then raise exception 'pending buyer saw harvest'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 if exists(select 1 from public.buyer_profiles) or exists(select 1 from public.buyer_prices) then raise exception 'farmer saw buyer contacts/prices'; end if;
 if exists(select id from public.harvest_opportunities) or exists(select 1 from public.harvest_messages) then raise exception 'farmer saw buyer quotes'; end if;
 begin
  perform public.create_buyer_deal(null,null,50,300,'SPOT');
  raise exception 'old direct trading RPC still enabled';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select public.confirm_harvest_offer(:'quote_two');
select public.confirm_harvest_offer(:'quote_two'); -- idempotent retry
select set_config('test.other_quote',:'quote_one',true);
do $$ begin
 begin
  perform public.confirm_harvest_offer(current_setting('test.other_quote')::uuid);
  raise exception 'second winner accepted';
 exception when raise_exception then if sqlerrm='second winner accepted' then raise; end if; end;
 if (select count(*) from public.harvest_awards)<>1 then raise exception 'award missing'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','91000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 if (select status from public.harvest_opportunities)<>'COMPLETED' then raise exception 'loser not notified of completion'; end if;
 if (select winning_price_per_kg from public.harvest_opportunities)<>320 then raise exception 'winning price not shared'; end if;
 if (select outcome from public.harvest_invites)<>'NOT_SELECTED' then raise exception 'wrong outcome'; end if;
 if exists(select 1 from public.harvest_awards) then raise exception 'winner identity leaked'; end if;
 if exists(select 1 from public.harvest_messages where price_per_kg=320) then raise exception 'winning buyer message leaked'; end if;
 begin
  perform public.send_harvest_message((select id from public.harvest_invites),'Late bid',350);
  raise exception 'closed offer accepts bids';
 exception when raise_exception then if sqlerrm='closed offer accepts bids' then raise; end if; end;
end $$;
reset role;
select 'BUYER_APPROVAL_AND_HARVEST_PRIVACY_OK' as result;
rollback;
