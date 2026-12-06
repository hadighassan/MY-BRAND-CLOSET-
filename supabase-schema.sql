-- My Brand Closet: secure commerce foundation
-- Review and run this migration in Supabase SQL Editor.
-- Assumes public.profiles(id uuid primary key, role text) already exists.

create extension if not exists pgcrypto;

create or replace function public.is_store_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin'
  );
$$;

revoke all on function public.is_store_admin() from public;
grant execute on function public.is_store_admin() to authenticated;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete restrict,
  customer_name text not null,
  email text not null,
  phone text not null,
  address text not null,
  city text not null,
  currency text not null check (currency in ('JOD','USD')),
  subtotal numeric(12,2) not null check (subtotal >= 0),
  status text not null default 'pending'
    check (status in ('pending','confirmed','processing','shipped','delivered','cancelled')),
  payment_method text not null default 'cash_on_delivery'
    check (payment_method in ('cash_on_delivery','online')),
  payment_status text not null default 'unpaid'
    check (payment_status in ('unpaid','pending','paid','failed','refunded')),
  customer_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  unit_price numeric(12,2) not null check (unit_price >= 0),
  quantity integer not null check (quantity > 0 and quantity <= 50),
  line_total numeric(12,2) generated always as (unit_price * quantity) stored
);

create index if not exists orders_customer_created_idx
  on public.orders(customer_id, created_at desc);
create index if not exists order_items_order_idx
  on public.order_items(order_id);

alter table public.orders enable row level security;
alter table public.order_items enable row level security;

drop policy if exists "Customers create their own orders" on public.orders;
create policy "Customers create their own orders"
  on public.orders for insert to authenticated
  with check (customer_id = auth.uid());

drop policy if exists "Customers view their own orders" on public.orders;
create policy "Customers view their own orders"
  on public.orders for select to authenticated
  using (customer_id = auth.uid() or public.is_store_admin());

drop policy if exists "Admins update orders" on public.orders;
create policy "Admins update orders"
  on public.orders for update to authenticated
  using (public.is_store_admin())
  with check (public.is_store_admin());

drop policy if exists "Customers add items to their own orders" on public.order_items;
create policy "Customers add items to their own orders"
  on public.order_items for insert to authenticated
  with check (
    exists (
      select 1 from public.orders o
      where o.id = order_id and o.customer_id = auth.uid()
    )
  );

drop policy if exists "Customers and admins view order items" on public.order_items;
create policy "Customers and admins view order items"
  on public.order_items for select to authenticated
  using (
    exists (
      select 1 from public.orders o
      where o.id = order_id
        and (o.customer_id = auth.uid() or public.is_store_admin())
    )
  );

drop policy if exists "Admins manage order items" on public.order_items;
create policy "Admins manage order items"
  on public.order_items for all to authenticated
  using (public.is_store_admin())
  with check (public.is_store_admin());

grant select, insert, update on public.orders to authenticated;
grant select, insert on public.order_items to authenticated;

-- Keep updated_at accurate without trusting the browser.
create or replace function public.set_updated_at()
returns trigger language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists orders_set_updated_at on public.orders;
create trigger orders_set_updated_at
before update on public.orders
for each row execute function public.set_updated_at();

-- IMPORTANT:
-- Do not expose service_role keys in browser code.
-- Keep the existing profiles/products/categories RLS policies enabled.
-- Online payment must be completed by a trusted server/edge function and verified
-- with the payment provider webhook before setting payment_status='paid'.
