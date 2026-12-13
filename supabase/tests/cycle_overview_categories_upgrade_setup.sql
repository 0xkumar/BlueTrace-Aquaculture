\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
insert into public.inventory_products(id,farm_id,category,name,unit) values
 ('ef500000-0000-0000-0000-000000000001','af200000-0000-0000-0000-000000000001','Probiotics','Overview legacy probiotic','kg'),
 ('ef500000-0000-0000-0000-000000000002','af200000-0000-0000-0000-000000000001','Minerals','Overview mineral','kg');
-- Reproduce ledger rows saved before category snapshots existed. This local
-- fixture bypasses inventory triggers without changing production ledgers.
alter table public.pond_application_entries disable trigger user;
insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,inventory_product_id,entered_by) values
 ('ef600000-0000-0000-0000-000000000001','af300000-0000-0000-0000-000000000002',now()-interval '5 days',current_date-5,'Overview old probiotic',1,'kg',10,'ef500000-0000-0000-0000-000000000001','af100000-0000-0000-0000-000000000001'),
 ('ef600000-0000-0000-0000-000000000002','af300000-0000-0000-0000-000000000002',now()-interval '5 days',current_date-5,'Overview manual treatment',1,'kg',12,null,'af100000-0000-0000-0000-000000000001');
alter table public.pond_application_entries enable trigger user;
insert into public.pond_cycle_record_links(source_table,record_id,crop_id) values
 ('pond_application_entries','ef600000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000099'),
 ('pond_application_entries','ef600000-0000-0000-0000-000000000002','af400000-0000-0000-0000-000000000099');
commit;
