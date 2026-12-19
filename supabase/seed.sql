-- Safe platform catalog seed data. Domain-sensitive feed rules and shrimp prices are deliberately NOT seeded as production truth.
insert into public.application_catalog_items(scope,name,normalized_name,default_unit,sort_order)
values
 ('PLATFORM','Minerals','minerals','kg',10),('PLATFORM','Probiotics','probiotics','kg',20),('PLATFORM','BKC','bkc','L',30),
 ('PLATFORM','Salt','salt','kg',40),('PLATFORM','Lime','lime','kg',50),('PLATFORM','Zeolite','zeolite','kg',60),
 ('PLATFORM','Molasses','molasses','L',70),('PLATFORM','Magnesium','magnesium','kg',80),('PLATFORM','Potassium','potassium','kg',90),
 ('PLATFORM','Disinfectant','disinfectant','L',100),('PLATFORM','Water probiotic','water probiotic','kg',110),('PLATFORM','Soil probiotic','soil probiotic','kg',120)
on conflict do nothing;

insert into public.feed_products(brand,product_name,stage,platform_managed) values
 ('Demo AquaFeed','Starter','Starter',true),('Demo AquaFeed','Grower','Grower',true),('Demo AquaFeed','Finisher','Finisher',true)
on conflict do nothing;
