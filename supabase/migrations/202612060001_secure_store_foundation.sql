-- My Brand Closet: secure commerce foundation
-- Apply this migration in Supabase SQL Editor after reviewing it.
-- It is idempotent for the tables and policies created here. Existing products,
-- categories and profiles tables are preserved.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'customer' check (role in ('customer','admin')),
  full_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles add column if not exists full_name text;
alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists updated_at timestamptz not null default now();
alter table public.products add column if not exists stock integer not null default 0 check (stock >= 0);
alter table public.profiles enable row level security;

create or replace function public.is_store_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;

revoke all on function public.is_store_admin() from public;
grant execute on function public.is_store_admin() to anon, authenticated;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name)
  values (
    new.id,
    'customer',
    nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
after insert on auth.users
for each row execute function public.handle_new_user();

drop policy if exists "profiles_select_own_or_admin" on public.profiles;
create policy "profiles_select_own_or_admin"
on public.profiles for select to authenticated
using (id = (select auth.uid()) or (select public.is_store_admin()));

drop policy if exists "profiles_update_own_safe_fields" on public.profiles;
create policy "profiles_update_own_safe_fields"
on public.profiles for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()) and role = 'customer');

-- Admin role changes must be performed by a trusted administrator, never by
-- a customer-facing client. Existing admins can manage profiles via this policy.
drop policy if exists "profiles_admin_manage" on public.profiles;
create policy "profiles_admin_manage"
on public.profiles for all to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  customer_name text not null,
  customer_email text not null,
  customer_phone text not null,
  shipping_address text not null,
  currency text not null check (currency in ('JOD','USD')),
  subtotal numeric(12,2) not null check (subtotal >= 0),
  status text not null default 'pending'
    check (status in ('pending','confirmed','processing','shipped','delivered','cancelled')),
  payment_method text not null default 'cash_on_delivery'
    check (payment_method in ('cash_on_delivery','online')),
  payment_status text not null default 'pending'
    check (payment_status in ('pending','paid','failed','refunded')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  quantity integer not null check (quantity between 1 and 50),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  currency text not null check (currency in ('JOD','USD'))
);

create index if not exists orders_user_created_idx
  on public.orders(user_id, created_at desc);
create index if not exists order_items_order_idx
  on public.order_items(order_id);

alter table public.orders enable row level security;
alter table public.order_items enable row level security;

drop policy if exists "orders_customer_read_own_or_admin" on public.orders;
create policy "orders_customer_read_own_or_admin"
on public.orders for select to authenticated
using (user_id = (select auth.uid()) or (select public.is_store_admin()));

drop policy if exists "orders_admin_update" on public.orders;
create policy "orders_admin_update"
on public.orders for update to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

drop policy if exists "order_items_read_through_order_owner" on public.order_items;
create policy "order_items_read_through_order_owner"
on public.order_items for select to authenticated
using (
  exists (
    select 1 from public.orders o
    where o.id = order_items.order_id
      and (o.user_id = (select auth.uid()) or (select public.is_store_admin()))
  )
);

-- No direct customer INSERT policy exists on orders/order_items. Orders are
-- created only through this validated RPC, which calculates prices server-side.
create or replace function public.create_store_order(
  p_customer_name text,
  p_customer_email text,
  p_customer_phone text,
  p_shipping_address text,
  p_currency text,
  p_payment_method text,
  p_items jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_order_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_item record;
  v_product public.products%rowtype;
  v_price numeric(12,2);
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if length(trim(coalesce(p_customer_name,''))) < 2
     or length(trim(coalesce(p_customer_phone,''))) < 6
     or length(trim(coalesce(p_shipping_address,''))) < 8 then
    raise exception 'Please provide valid customer and shipping details';
  end if;
  if p_currency not in ('JOD','USD') then
    raise exception 'Unsupported currency';
  end if;
  if p_payment_method not in ('cash_on_delivery','online') then
    raise exception 'Unsupported payment method';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) < 1
     or jsonb_array_length(p_items) > 30 then
    raise exception 'Invalid order items';
  end if;

  -- Validate every item and calculate totals using database prices only.
  for v_item in
    select (x->>'product_id')::uuid as product_id,
           (x->>'quantity')::integer as quantity
    from jsonb_array_elements(p_items) x
  loop
    if v_item.quantity is null or v_item.quantity < 1 or v_item.quantity > 50 then
      raise exception 'Invalid product quantity';
    end if;
    select * into v_product
      from public.products
      where id = v_item.product_id and is_active = true
      for update;
    if not found then
      raise exception 'A selected product is unavailable';
    end if;
    if coalesce(v_product.stock,0) < v_item.quantity then
      raise exception 'Not enough stock for a selected product';
    end if;
    if p_currency = 'JOD' then
      v_price := v_product.price_jod;
    else
      v_price := v_product.price_usd;
    end if;
    if v_price is null or v_price < 0 then
      raise exception 'Product price is unavailable';
    end if;
    v_subtotal := v_subtotal + (v_price * v_item.quantity);
  end loop;

  insert into public.orders (
    user_id, customer_name, customer_email, customer_phone,
    shipping_address, currency, subtotal, payment_method
  ) values (
    v_user_id, trim(p_customer_name), lower(trim(p_customer_email)),
    trim(p_customer_phone), trim(p_shipping_address),
    p_currency, v_subtotal, p_payment_method
  ) returning id into v_order_id;

  for v_item in
    select (x->>'product_id')::uuid as product_id,
           (x->>'quantity')::integer as quantity
    from jsonb_array_elements(p_items) x
  loop
    select * into v_product
      from public.products
      where id = v_item.product_id and is_active = true;
    v_price := case when p_currency = 'JOD'
      then v_product.price_jod else v_product.price_usd end;
    update public.products set stock = stock - v_item.quantity where id = v_product.id;
    insert into public.order_items (
      order_id, product_id, product_name, quantity, unit_price, currency
    ) values (
      v_order_id, v_product.id, v_product.name,
      v_item.quantity, v_price, p_currency
    );
  end loop;

  return v_order_id;
end;
$$;

revoke all on function public.create_store_order(text,text,text,text,text,text,jsonb) from public;
grant execute on function public.create_store_order(text,text,text,text,text,text,jsonb) to authenticated;

-- Public catalog reads are limited to active rows. Admin writes stay protected.
alter table public.products enable row level security;
drop policy if exists "Public can view active products" on public.products;
create policy "Public can view active products"
on public.products for select to anon, authenticated
using (is_active = true or (select public.is_store_admin()));

drop policy if exists "Admins manage products" on public.products;
create policy "Admins manage products"
on public.products for all to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

alter table public.categories enable row level security;
drop policy if exists "categories_public_active_read" on public.categories;
create policy "categories_public_active_read"
on public.categories for select to anon, authenticated
using (is_active = true or (select public.is_store_admin()));

drop policy if exists "categories_admin_manage" on public.categories;
create policy "categories_admin_manage"
on public.categories for all to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

grant select on public.products, public.categories to anon, authenticated;
grant insert, update, delete on public.products, public.categories to authenticated;
grant select on public.profiles, public.orders, public.order_items to authenticated;
grant update on public.profiles to authenticated;
grant update on public.orders to authenticated;
