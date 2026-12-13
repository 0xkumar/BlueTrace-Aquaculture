\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_expenses(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ed100000-0000-0000-0000-000000000001','+919811111121','{"full_name":"Expense owner"}'),
 ('ed100000-0000-0000-0000-000000000002','+919811111122','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ed200000-0000-0000-0000-000000000001','Expense farm','ed100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ed300000-0000-0000-0000-000000000001','ed200000-0000-0000-0000-000000000001','Expense pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ed300000-0000-0000-0000-000000000002','ed200000-0000-0000-0000-000000000001','Second pond','VANNAMEI',1,'acre',4,'feet',auth.uid());
set local role authenticated;
select public.start_pond_crop('ed300000-0000-0000-0000-000000000001','ed400000-0000-0000-0000-000000000001',100,
 current_date-10,date_trunc('month',current_date-10)::date,4,'Hatchery','VANNAMEI',0,false,'Winter Crop 2026');
select public.start_pond_crop('ed300000-0000-0000-0000-000000000002','ed400000-0000-0000-0000-000000000002',100,
 current_date-10,date_trunc('month',current_date-10)::date,4,'Hatchery','VANNAMEI',0,false,'Winter Crop 2026');
do $$
declare p uuid:='ed300000-0000-0000-0000-000000000001'; c uuid:='ed400000-0000-0000-0000-000000000001';
 payload jsonb; first_save jsonb; edited jsonb; history jsonb;
begin
 payload:=jsonb_build_array(
  jsonb_build_object('id','ed500000-0000-0000-0000-000000000001','type','Labour','amount',1500,'note','Three workers'),
  jsonb_build_object('id','ed500000-0000-0000-0000-000000000002','type','Generator costs','amount',850,'note',''));
 first_save:=public.save_other_expense_inputs(p,c,current_date,payload);
 perform pg_temp.check_expenses(jsonb_array_length(first_save)=2,'Multiple expenses saved');
 perform public.save_other_expense_inputs(p,c,current_date,payload);
 perform pg_temp.check_expenses(jsonb_array_length(public.get_other_expense_input(p)->'expenses')=2,'Exact retry is not duplicated');
 history:=public.get_pond_cycle_history(p,c);
 perform pg_temp.check_expenses((history->'financials'->>'other_manual_expenses_rupees')::numeric=2350,'Included exactly once in cycle costs');
 perform pg_temp.check_expenses((select count(*)=2 from jsonb_array_elements(history->'expenses') e where e->>'daily_input_type' is not null),'Cycle history carries saved expense types');
 edited:=public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(jsonb_build_object(
  'id',first_save->0->>'id','type','Labour','amount',2000.50,'note','Revised','revision',first_save->0->>'updated_at')));
 perform pg_temp.check_expenses((edited->0->>'amount')::numeric=2000.50,'Saved expense edited in place');
 begin
  perform public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(jsonb_build_object(
   'id',first_save->0->>'id','type','Labour','amount',1900,'revision',first_save->0->>'updated_at')));
  raise exception 'FAILED: stale edit accepted';
 exception when sqlstate '40001' then null; end;
 begin
  perform public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(
   jsonb_build_object('id','ed500000-0000-0000-0000-000000000003','type','Electricity','amount',500),
   jsonb_build_object('id','ed500000-0000-0000-0000-000000000004','type','','amount',100)));
  raise exception 'FAILED: invalid batch accepted';
 exception when sqlstate '22023' then null; end;
 perform pg_temp.check_expenses(jsonb_array_length(public.get_other_expense_input(p)->'expenses')=2,'Invalid batch rolled back entirely');
 begin
  perform public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Repairs','amount',10.999)));
  raise exception 'FAILED: imprecise money accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.save_other_expense_inputs(p,c,current_date+1,payload);
  raise exception 'FAILED: future date accepted';
 exception when sqlstate '22023' then null; end;
 -- The preparation feature intentionally allows original dates before stocking.
 edited:=public.save_other_expense_inputs(p,c,current_date-11,jsonb_build_array(jsonb_build_object(
   'id',gen_random_uuid(),'type','Preparation labour','amount',10)));
 perform pg_temp.check_expenses(edited->0->>'preparation_id' is not null,'Original preparation date retained');
 perform public.delete_other_expense_input(p,c,(edited->0->>'id')::uuid,(edited->0->>'updated_at')::timestamptz);
 -- Restore the edit response used by the stale-delete checks below.
 select jsonb_build_array(to_jsonb(e)) into edited from public.manual_expenses e where e.id=(first_save->0->>'id')::uuid;
 begin
  perform public.save_other_expense_inputs('ed300000-0000-0000-0000-000000000002','ed400000-0000-0000-0000-000000000002',current_date,
    jsonb_build_array(jsonb_build_object('id',first_save->0->>'id','type','Labour','amount',100,'revision',edited->0->>'updated_at')));
  raise exception 'FAILED: cross-pond edit accepted';
 exception when sqlstate '42501' then null; end;
 begin
  perform public.delete_other_expense_input(p,c,(first_save->0->>'id')::uuid,(first_save->0->>'updated_at')::timestamptz);
  raise exception 'FAILED: stale deletion accepted';
 exception when sqlstate '40001' then null; end;
 perform public.delete_other_expense_input(p,c,(edited->0->>'id')::uuid,(edited->0->>'updated_at')::timestamptz);
 perform public.delete_other_expense_input(p,c,(edited->0->>'id')::uuid,(edited->0->>'updated_at')::timestamptz);
 perform pg_temp.check_expenses((public.get_pond_cycle_history(p,c)->'financials'->>'other_manual_expenses_rupees')::numeric=850,'Delete and retry recalculate financial total once');
 begin
  perform public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(payload->0));
  raise exception 'FAILED: deleted expense resurrected';
 exception when sqlstate '40001' then null; end;
 perform public.save_other_expense_inputs(p,c,current_date,jsonb_build_array(jsonb_build_object(
  'id','ed500000-0000-0000-0000-000000000005','type','PL purchase','amount',25,'note','Custom label')));
 perform pg_temp.check_expenses((public.get_pond_cycle_history(p,c)->'financials'->>'other_manual_expenses_rupees')::numeric=875,'Custom type cannot change the financial category');
end $$;
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.get_other_expense_input('ed300000-0000-0000-0000-000000000001'); raise exception 'FAILED: foreign account read';
 exception when sqlstate '42501' then null; end;
 begin perform public.save_other_expense_inputs('ed300000-0000-0000-0000-000000000001','ed400000-0000-0000-0000-000000000001',current_date,'[]'); raise exception 'FAILED: foreign account save';
 exception when sqlstate '42501' then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
update public.pond_crop_cycles set closed_at=clock_timestamp() where id='ed400000-0000-0000-0000-000000000001';
update public.ponds set status='CLOSED' where id='ed300000-0000-0000-0000-000000000001';
set local role authenticated;
do $$ begin
 begin perform public.save_other_expense_inputs('ed300000-0000-0000-0000-000000000001','ed400000-0000-0000-0000-000000000001',current_date,
  jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Labour','amount',100))); raise exception 'FAILED: closed cycle write';
 exception when sqlstate '40001' then null; end;
 perform pg_temp.check_expenses(jsonb_array_length(public.get_pond_cycle_history('ed300000-0000-0000-0000-000000000001','ed400000-0000-0000-0000-000000000001')->'expenses')>=2,'Closed history preserves saved expenses');
end $$;
rollback;
