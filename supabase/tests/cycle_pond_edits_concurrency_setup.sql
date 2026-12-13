\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ed100000-0000-0000-0000-000000000001','+919700009011','{"full_name":"Concurrent cycle owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ed200000-0000-0000-0000-000000000001','Concurrent edits farm','ed100000-0000-0000-0000-000000000001'),
 ('ed200000-0000-0000-0000-000000000002','Concurrent edit removal farm','ed100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare n integer; farm uuid; begin
 for n in 1..4 loop
  farm:=('ed200000-0000-0000-0000-'||lpad(case when n<=2 then '1' else '2' end,12,'0'))::uuid;
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','ed300000-0000-0000-0000-'||lpad(n::text,12,'0'),'farm_id',farm,
   'name','Concurrent editable pond '||n,'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 end loop;
 for n in 1..2 loop
  farm:=('ed200000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid;
  perform public.save_store_pl_record(('ed500000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
    farm,current_date,false,220000,0,0.01,2200,0);
 end loop;
 for n in 1..4 loop
  perform public.start_pond_cycle(('ed300000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
    ('ed400000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,100000,current_date,
    date_trunc('month',current_date)::date,2,'Concurrent hatchery','VANNAMEI',null,true);
 end loop;
end $$;
commit;
