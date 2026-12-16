alter table public.products
  add column if not exists origin_country text,
  add column if not exists production_date date,
  add column if not exists condition_status text;

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  review_type text not null check (review_type in ('product','app')),
  product_id uuid references public.products(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  comment text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  constraint reviews_type_product_check check (
    (review_type = 'product' and product_id is not null)
    or (review_type = 'app' and product_id is null)
  )
);

create index if not exists reviews_product_status_created_idx
  on public.reviews(product_id, status, created_at desc);
create index if not exists reviews_type_status_created_idx
  on public.reviews(review_type, status, created_at desc);
create index if not exists reviews_user_created_idx
  on public.reviews(user_id, created_at desc);

alter table public.reviews enable row level security;

grant select on public.reviews to anon, authenticated;
grant insert on public.reviews to authenticated;
grant update on public.reviews to authenticated;

drop policy if exists reviews_public_approved_select on public.reviews;
create policy reviews_public_approved_select
  on public.reviews for select
  to anon
  using (status = 'approved');

drop policy if exists reviews_customer_or_admin_select on public.reviews;
create policy reviews_customer_or_admin_select
  on public.reviews for select
  to authenticated
  using (
    status = 'approved'
    or user_id = (select auth.uid())
    or (select private.is_store_admin())
  );

drop policy if exists reviews_customer_insert_pending on public.reviews;
create policy reviews_customer_insert_pending
  on public.reviews for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and status = 'pending'
    and reviewed_at is null
    and reviewed_by is null
  );

drop policy if exists reviews_admin_update on public.reviews;
create policy reviews_admin_update
  on public.reviews for update
  to authenticated
  using ((select private.is_store_admin()))
  with check (
    (select private.is_store_admin())
    and status in ('pending','approved','rejected')
  );
