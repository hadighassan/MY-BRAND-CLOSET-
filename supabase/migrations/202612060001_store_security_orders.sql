-- My Brand Closet: secure customer accounts and order foundation
-- Apply this migration in Supabase SQL Editor. Safe to re-run.
create extension if not exists pgcrypto;

-- Profiles are created by the auth trigger; customers cannot choose their own role.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'customer' check (role in ('customer','admin')),
  full_name text,
  phone text,
  created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.categories enable row level security;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  price_jod numeric(12,3) not null check (price_jod >= 0),
  price_usd numeric(12,2) not null check (price_usd >= 0),
  image_url text,
  category_id uuid references public.categories(id) on delete set null,
  is_active boolean not null default true,
  stock integer not null default 0 check (stock >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.products enable row level security;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id),
  status text not null default 'pending' check (status in ('pending','confirmed','processing','shipped','delivered','cancelled')),
  currency text not null check (currency in ('JOD','USD')),
  subtotal numeric(12,3) not null check (subtotal >= 0),
  shipping_fee numeric(12,3) not null default 0 check (shipping_fee >= 0),
  total numeric(12,3) not null check (total >= 0),
  payment_method text not null default 'cash_on_delivery' check (payment_method in ('cash_on_delivery','online')),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid','pending','paid','failed','refunded')),
  shipping_name text not null,
  shipping_phone text not null,
  shipping_address text not null,
  notes text,
  created_at timestamptz not null default now()
);
create index if not exists orders_customer_created_idx on public.orders(customer_id, created_at desc);
alter table public.orders enable row level security;

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  unit_price numeric(12,3) not null check (unit_price >= 0),
  quantity integer not null check (quantity > 0),
  line_total numeric(12,3) not null check (line_total >= 0)
);
create index if not exists order_items_order_idx on public.order_items(order_id);
alter table public.order_items enable row level security;

-- Avoid role escalation: role is never accepted from signup metadata.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name)
  values (new.id, 'customer', nullif(new.raw_user_meta_data->>'full_name',''))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Admin check uses the caller's profile; function owner bypasses RLS safely.
create or replace function public.is_store_admin()
returns boolean language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;
revoke all on function public.is_store_admin() from public;
grant execute on function public.is_store_admin() to authenticated;

drop policy if exists "profile read own or admin" on public.profiles;
create policy "profile read own or admin" on public.profiles
for select to authenticated using (id = (select auth.uid()) or public.is_store_admin());
drop policy if exists "profile update own safe fields" on public.profiles;
create policy "profile update own safe fields" on public.profiles
for update to authenticated using (id = (select auth.uid()))
with check (id = (select auth.uid()) and role = 'customer');
drop policy if exists "admins manage profiles" on public.profiles;
create policy "admins manage profiles" on public.profiles
for all to authenticated using (public.is_store_admin()) with check (public.is_store_admin());

drop policy if exists "public read active categories" on public.categories;
create policy "public read active categories" on public.categories
for select to anon, authenticated using (is_active or public.is_store_admin());
drop policy if exists "admins manage categories" on public.categories;
create policy "admins manage categories" on public.categories
for all to authenticated using (public.is_store_admin()) with check (public.is_store_admin());

drop policy if exists "public read active products" on public.products;
create policy "public read active products" on public.products
for select to anon, authenticated using (is_active or public.is_store_admin());
drop policy if exists "admins manage products" on public.products;
create policy "admins manage products" on public.products
for all to authenticated using (public.is_store_admin()) with check (public.is_store_admin());

drop policy if exists "customers read own orders" on public.orders;
create policy "customers read own orders" on public.orders
for select to authenticated using (customer_id = (select auth.uid()) or public.is_store_admin());
drop policy if exists "admins update orders" on public.orders;
create policy "admins update orders" on public.orders
for update to authenticated using (public.is_store_admin()) with check (public.is_store_admin());
drop policy if exists "customers read own order items" on public.order_items;
create policy "customers read own order items" on public.order_items
for select to authenticated using (
  exists (select 1 from public.orders o where o.id = order_id and (o.customer_id = (select auth.uid()) or public.is_store_admin()))
);
drop policy if exists "admins manage order items" on public.order_items;
create policy "admins manage order items" on public.order_items
for all to authenticated using (public.is_store_admin()) with check (public.is_store_admin());

-- Orders are created only through this RPC: price and stock are re-read server-side.
create or replace function public.place_store_order(
  p_items jsonb,
  p_currency text,
  p_shipping_name text,
  p_shipping_phone text,
  p_shipping_address text,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_order_id uuid := gen_random_uuid();
  v_subtotal numeric(12,3) := 0;
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty integer;
  v_price numeric(12,3);
  v_name text;
  v_phone text;
  v_address text;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Cart is empty';
  end if;
  if p_currency not in ('JOD','USD') then raise exception 'Invalid currency'; end if;
  v_name := nullif(trim(p_shipping_name),'');
  v_phone := nullif(trim(p_shipping_phone),'');
  v_address := nullif(trim(p_shipping_address),'');
  if v_name is null or v_phone is null or v_address is null then
    raise exception 'Shipping name, phone and address are required';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    if not (v_item ? 'product_id') or not (v_item ? 'quantity') then
      raise exception 'Invalid cart item';
    end if;
    v_qty := (v_item->>'quantity')::integer;
    if v_qty < 1 or v_qty > 20 then raise exception 'Invalid quantity'; end if;
    select * into v_product from public.products
    where id = (v_item->>'product_id')::uuid and is_active = true
    for update;
    if not found then raise exception 'A product is unavailable'; end if;
    if v_product.stock < v_qty then raise exception 'Insufficient stock for %', v_product.name; end if;
    v_price := case when p_currency = 'JOD' then v_product.price_jod else v_product.price_usd end;
    v_subtotal := v_subtotal + v_price * v_qty;
  end loop;

  insert into public.orders(customer_id,currency,subtotal,total,payment_method,shipping_name,shipping_phone,shipping_address,notes)
  values(v_uid,p_currency,v_subtotal,v_subtotal,'cash_on_delivery',v_name,v_phone,v_address,nullif(trim(p_notes),'')) returning id into v_order_id;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::integer;
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid and is_active = true;
    v_price := case when p_currency = 'JOD' then v_product.price_jod else v_product.price_usd end;
    insert into public.order_items(order_id,product_id,product_name,unit_price,quantity,line_total)
    values(v_order_id,v_product.id,v_product.name,v_price,v_qty,v_price*v_qty);
    update public.products set stock = stock - v_qty, updated_at = now() where id = v_product.id;
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.place_store_order(jsonb,text,text,text,text,text) from public, anon;
grant execute on function public.place_store_order(jsonb,text,text,text,text,text) to authenticated;

-- No direct client insert/update/delete on order tables; RPC is the only customer write path.
revoke insert, update, delete on public.orders from anon, authenticated;
revoke insert, update, delete on public.order_items from anon, authenticated;
