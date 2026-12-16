-- My Brand Closet: secure commerce foundation
-- Reconciles the schema, RLS, storage and checkout RPC used by the storefront.
-- Safe to re-run against the current project; preserves existing users/products/categories.

create extension if not exists pgcrypto;
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

-- Preserve existing profiles and ensure customer fields are available.
alter table public.profiles
  add column if not exists full_name text,
  add column if not exists phone text,
  add column if not exists email text,
  add column if not exists updated_at timestamptz not null default now();

update public.profiles p
set email = lower(u.email)
from auth.users u
where u.id = p.id and p.email is distinct from lower(u.email);

alter table public.products
  add column if not exists stock integer not null default 0,
  add column if not exists discount_percent numeric(5,2) not null default 0,
  add column if not exists name_ar text,
  add column if not exists description_ar text;
alter table public.categories
  add column if not exists name_ar text;

alter table public.products
  drop constraint if exists products_stock_nonnegative_check;
alter table public.products
  add constraint products_stock_nonnegative_check check (stock >= 0);
alter table public.products
  drop constraint if exists products_discount_percent_check;
alter table public.products
  add constraint products_discount_percent_check
  check (discount_percent >= 0 and discount_percent <= 100);

create index if not exists products_category_id_idx
  on public.products(category_id);

-- Orders and item snapshots. Existing rows are preserved.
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
    check (payment_method = 'cash_on_delivery'),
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
create index if not exists order_items_product_id_idx
  on public.order_items(product_id);

-- Admin predicate is private, has an empty search_path, and is not available to anon.
create or replace function private.is_store_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
     and exists (
       select 1 from public.profiles p
       where p.id = (select auth.uid()) and p.role = 'admin'
     );
$$;
revoke all on function private.is_store_admin() from public, anon;
grant execute on function private.is_store_admin() to authenticated;

-- Maintain profiles from Auth. A new signup can never choose its own role.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name, email)
  values (
    new.id,
    'customer',
    nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), ''),
    lower(new.email)
  )
  on conflict (id) do update
    set email = excluded.email;
  return new;
end;
$$;
revoke all on function private.handle_new_user() from public, anon, authenticated;

create or replace function private.sync_user_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.profiles
  set email = lower(new.email),
      updated_at = now()
  where id = new.id;
  return new;
end;
$$;
revoke all on function private.sync_user_profile() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function private.handle_new_user();

drop trigger if exists on_auth_user_updated_profile on auth.users;
create trigger on_auth_user_updated_profile
after update of email on auth.users
for each row when (old.email is distinct from new.email)
execute function private.sync_user_profile();

-- Remove old public helper access; policies below use private.is_store_admin().
do $$
begin
  if to_regprocedure('public.is_admin()') is not null then
    execute 'revoke all on function public.is_admin() from public, anon, authenticated';
  end if;
  if to_regprocedure('public.is_store_admin()') is not null then
    execute 'revoke all on function public.is_store_admin() from public, anon, authenticated';
  end if;
end $$;

drop function if exists public.handle_new_user();

-- Rebuild table policies with explicit role/command boundaries.
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.profiles enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

drop policy if exists "Admins manage categories" on public.categories;
drop policy if exists "Public can view active categories" on public.categories;
drop policy if exists "categories_public_active_read" on public.categories;
drop policy if exists "categories_admin_manage" on public.categories;
drop policy if exists categories_anon_active_select on public.categories;
drop policy if exists categories_authenticated_active_or_admin_select on public.categories;
drop policy if exists categories_admin_insert on public.categories;
drop policy if exists categories_admin_update on public.categories;
drop policy if exists categories_admin_delete on public.categories;

create policy categories_anon_active_select
on public.categories for select to anon
using (is_active = true);
create policy categories_authenticated_active_or_admin_select
on public.categories for select to authenticated
using (is_active = true or (select private.is_store_admin()));
create policy categories_admin_insert
on public.categories for insert to authenticated
with check ((select private.is_store_admin()));
create policy categories_admin_update
on public.categories for update to authenticated
using ((select private.is_store_admin()))
with check ((select private.is_store_admin()));
create policy categories_admin_delete
on public.categories for delete to authenticated
using ((select private.is_store_admin()));

drop policy if exists "Admins manage products" on public.products;
drop policy if exists "Public can view active products" on public.products;
drop policy if exists products_anon_active_select on public.products;
drop policy if exists products_authenticated_active_or_admin_select on public.products;
drop policy if exists products_admin_insert on public.products;
drop policy if exists products_admin_update on public.products;
drop policy if exists products_admin_delete on public.products;

create policy products_anon_active_select
on public.products for select to anon
using (is_active = true);
create policy products_authenticated_active_or_admin_select
on public.products for select to authenticated
using (is_active = true or (select private.is_store_admin()));
create policy products_admin_insert
on public.products for insert to authenticated
with check ((select private.is_store_admin()));
create policy products_admin_update
on public.products for update to authenticated
using ((select private.is_store_admin()))
with check ((select private.is_store_admin()));
create policy products_admin_delete
on public.products for delete to authenticated
using ((select private.is_store_admin()));

drop policy if exists "Admins update profiles" on public.profiles;
drop policy if exists "Users view own profile" on public.profiles;
drop policy if exists profiles_select_own_or_admin on public.profiles;
drop policy if exists profiles_admin_update on public.profiles;
drop policy if exists profiles_update_own_customer on public.profiles;
drop policy if exists profiles_update_own_or_admin on public.profiles;

create policy profiles_select_own_or_admin
on public.profiles for select to authenticated
using (id = (select auth.uid()) or (select private.is_store_admin()));
create policy profiles_update_own_or_admin
on public.profiles for update to authenticated
using (id = (select auth.uid()) or (select private.is_store_admin()))
with check (
  (id = (select auth.uid()) and role = 'customer')
  or (select private.is_store_admin())
);

drop policy if exists "orders_customer_read_own_or_admin" on public.orders;
drop policy if exists orders_customer_read_own_or_admin on public.orders;
drop policy if exists orders_customer_or_admin_select on public.orders;
drop policy if exists orders_admin_update on public.orders;

create policy orders_customer_or_admin_select
on public.orders for select to authenticated
using (user_id = (select auth.uid()) or (select private.is_store_admin()));
create policy orders_admin_update
on public.orders for update to authenticated
using ((select private.is_store_admin()))
with check ((select private.is_store_admin()));

drop policy if exists order_items_read_through_order_owner on public.order_items;
create policy order_items_read_through_order_owner
on public.order_items for select to authenticated
using (
  exists (
    select 1 from public.orders o
    where o.id = order_items.order_id
      and (o.user_id = (select auth.uid()) or (select private.is_store_admin()))
  )
);

grant select on public.products, public.categories to anon, authenticated;
grant insert, update, delete on public.products, public.categories to authenticated;
grant select, update on public.profiles to authenticated;
grant select, update on public.orders to authenticated;
grant select on public.order_items to authenticated;

-- Checkout is validated and calculated server-side; the browser sends product IDs and quantities only.
create or replace function private.create_store_order_impl(
  p_customer_name text,
  p_customer_email text,
  p_customer_phone text,
  p_shipping_address text,
  p_currency text,
  p_payment_method text,
  p_locale text,
  p_items jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text;
  v_email_confirmed_at timestamptz;
  v_order_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_unit_price numeric(12,2);
  v_product public.products%rowtype;
  v_item record;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select u.email, u.email_confirmed_at
    into v_email, v_email_confirmed_at
  from auth.users u
  where u.id = v_user_id;

  if v_email is null or v_email_confirmed_at is null then
    raise exception 'A confirmed email account is required' using errcode = '42501';
  end if;

  if lower(trim(coalesce(p_customer_email,''))) <> lower(v_email) then
    raise exception 'Customer email does not match the signed-in account';
  end if;
  if length(trim(coalesce(p_customer_name,''))) < 2
     or length(trim(coalesce(p_customer_phone,''))) < 6
     or length(trim(coalesce(p_shipping_address,''))) < 8 then
    raise exception 'Please provide valid customer and delivery details';
  end if;
  if p_currency is null or p_currency not in ('JOD','USD') then
    raise exception 'Unsupported currency';
  end if;
  if p_payment_method is distinct from 'cash_on_delivery' then
    raise exception 'This payment method is not enabled';
  end if;
  if p_locale is null or p_locale not in ('en','ar') then
    raise exception 'Unsupported language';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Invalid order items';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'An order must contain between 1 and 30 distinct products';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_items) as entry(value)
    where jsonb_typeof(entry.value) <> 'object'
       or coalesce(entry.value ->> 'product_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or coalesce(entry.value ->> 'quantity','') !~ '^[0-9]{1,2}$'
  ) then
    raise exception 'Invalid product identifier or quantity';
  end if;

  for v_item in
    select (entry.value ->> 'product_id')::uuid as product_id,
           sum((entry.value ->> 'quantity')::integer)::integer as quantity
    from jsonb_array_elements(p_items) as entry(value)
    group by (entry.value ->> 'product_id')::uuid
    order by (entry.value ->> 'product_id')::uuid
  loop
    if v_item.quantity < 1 or v_item.quantity > 50 then
      raise exception 'Product quantity must be between 1 and 50';
    end if;

    select p.* into v_product
    from public.products p
    where p.id = v_item.product_id and p.is_active = true
    for update;

    if not found then
      raise exception 'A selected product is unavailable';
    end if;
    if coalesce(v_product.stock,0) < v_item.quantity then
      raise exception 'Not enough stock for a selected product';
    end if;

    v_unit_price := round((case
      when p_currency = 'JOD' then v_product.price_jod
      else v_product.price_usd
    end) * (1 - coalesce(v_product.discount_percent,0) / 100.0), 2);

    if v_unit_price is null or v_unit_price < 0 then
      raise exception 'Product price is unavailable';
    end if;

    v_subtotal := v_subtotal + (v_unit_price * v_item.quantity);
  end loop;

  insert into public.orders (
    user_id, customer_name, customer_email, customer_phone,
    shipping_address, currency, subtotal, status, payment_method, payment_status
  ) values (
    v_user_id, trim(p_customer_name), lower(v_email), trim(p_customer_phone),
    trim(p_shipping_address), p_currency, v_subtotal, 'pending',
    'cash_on_delivery', 'pending'
  ) returning id into v_order_id;

  for v_item in
    select (entry.value ->> 'product_id')::uuid as product_id,
           sum((entry.value ->> 'quantity')::integer)::integer as quantity
    from jsonb_array_elements(p_items) as entry(value)
    group by (entry.value ->> 'product_id')::uuid
    order by (entry.value ->> 'product_id')::uuid
  loop
    select p.* into v_product
    from public.products p
    where p.id = v_item.product_id and p.is_active = true;

    update public.products
      set stock = stock - v_item.quantity,
          updated_at = now()
    where id = v_item.product_id and stock >= v_item.quantity;

    if not found then
      raise exception 'Stock changed while placing the order; please retry';
    end if;

    v_unit_price := round((case
      when p_currency = 'JOD' then v_product.price_jod
      else v_product.price_usd
    end) * (1 - coalesce(v_product.discount_percent,0) / 100.0), 2);

    insert into public.order_items (
      order_id, product_id, product_name, quantity, unit_price, currency
    ) values (
      v_order_id, v_product.id,
      case when p_locale = 'ar' and coalesce(v_product.name_ar,'') <> ''
        then v_product.name_ar else v_product.name end,
      v_item.quantity, v_unit_price, p_currency
    );
  end loop;

  return v_order_id;
end;
$$;

revoke all on function private.create_store_order_impl(text,text,text,text,text,text,text,jsonb)
  from public, anon, authenticated;
grant execute on function private.create_store_order_impl(text,text,text,text,text,text,text,jsonb)
  to authenticated;
drop function if exists public.create_store_order(text,text,text,text,text,text,jsonb);
drop function if exists private.create_store_order_impl(text,text,text,text,text,text,jsonb);

create or replace function public.create_store_order(
  p_customer_name text,
  p_customer_email text,
  p_customer_phone text,
  p_shipping_address text,
  p_currency text,
  p_payment_method text,
  p_locale text,
  p_items jsonb
)
returns uuid
language sql
security invoker
set search_path = ''
as $$
  select private.create_store_order_impl(
    p_customer_name, p_customer_email, p_customer_phone,
    p_shipping_address, p_currency, p_payment_method, p_locale, p_items
  );
$$;

revoke all on function public.create_store_order(text,text,text,text,text,text,text,jsonb)
  from public, anon;
grant execute on function public.create_store_order(text,text,text,text,text,text,text,jsonb)
  to authenticated;

-- Product images are public to read, but only administrators can upload/change/delete them.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists product_images_public_read on storage.objects;
create policy product_images_public_read
on storage.objects for select to anon, authenticated
using (bucket_id = 'product-images');

drop policy if exists product_images_admin_insert on storage.objects;
create policy product_images_admin_insert
on storage.objects for insert to authenticated
with check (bucket_id = 'product-images' and (select private.is_store_admin()));

drop policy if exists product_images_admin_update on storage.objects;
create policy product_images_admin_update
on storage.objects for update to authenticated
using (bucket_id = 'product-images' and (select private.is_store_admin()))
with check (bucket_id = 'product-images' and (select private.is_store_admin()));

drop policy if exists product_images_admin_delete on storage.objects;
create policy product_images_admin_delete
on storage.objects for delete to authenticated
using (bucket_id = 'product-images' and (select private.is_store_admin()));
