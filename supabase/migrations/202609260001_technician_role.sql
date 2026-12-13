-- PostgreSQL must commit an enum value before a following migration uses it.
alter type public.user_type add value if not exists 'TECHNICIAN';
