-- Run immediately before the access migration to exercise existing memberships.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('aa100000-0000-0000-0000-000000000001','919011000001','{"full_name":"Upgrade owner"}'),
 ('aa100000-0000-0000-0000-000000000002','919011000002','{"full_name":"Upgrade reader"}');
insert into public.farms(id,owner_user_id,name) values
 ('aa200000-0000-0000-0000-000000000001','aa100000-0000-0000-0000-000000000001','Upgrade farm');
insert into public.farm_members(farm_id,user_id,role,status) values
 ('aa200000-0000-0000-0000-000000000001','aa100000-0000-0000-0000-000000000002','MANAGER','ACTIVE');
insert into public.farm_invitations(farm_id,mobile,role,permission_level,invited_by,status,claimed_by,claimed_at) values
 ('aa200000-0000-0000-0000-000000000001','919011000002','MANAGER','READ',
  'aa100000-0000-0000-0000-000000000001','CLAIMED','aa100000-0000-0000-0000-000000000002',now());
