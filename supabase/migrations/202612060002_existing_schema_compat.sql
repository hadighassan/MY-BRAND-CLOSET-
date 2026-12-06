-- Compatibility additions for the existing Supabase tables
alter table public.profiles add column if not exists full_name text;
alter table public.profiles add column if not exists phone text;
alter table public.products add column if not exists stock integer not null default 0 check (stock >= 0);
