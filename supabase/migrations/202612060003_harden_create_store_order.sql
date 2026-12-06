-- Harden the existing create_store_order RPC without changing its table contract.
-- Run after 202612060001_secure_store_foundation.sql.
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
  v_email text;
  v_email_confirmed_at timestamptz;
begin
  if v_user_id is null then raise exception 'Authentication required'; end if;
  select u.email, u.email_confirmed_at into v_email, v_email_confirmed_at
    from auth.users u where u.id = v_user_id;
  if v_email is null or v_email_confirmed_at is null then
    raise exception 'Please verify your email before placing an order';
  end if;
  if length(trim(coalesce(p_customer_name,''))) < 2
     or length(trim(coalesce(p_customer_phone,''))) < 6
     or length(trim(coalesce(p_shipping_address,''))) < 8 then
    raise exception 'Please provide valid customer and shipping details';
  end if;
  if p_currency not in ('JOD','USD') then raise exception 'Unsupported currency'; end if;
  if p_payment_method <> 'cash_on_delivery' then
    raise exception 'Online payment is not enabled yet';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'Invalid order items';
  end if;
  if (select count(*) from jsonb_array_elements(p_items)) <>
     (select count(distinct value->>'product_id') from jsonb_array_elements(p_items)) then
    raise exception 'Duplicate cart items are not allowed';
  end if;

  for v_item in
    select (x->>'product_id')::uuid as product_id,
           (x->>'quantity')::integer as quantity
    from jsonb_array_elements(p_items) x
  loop
    if v_item.product_id is null or v_item.quantity is null
       or v_item.quantity < 1 or v_item.quantity > 20 then
      raise exception 'Invalid product or quantity';
    end if;
    select * into v_product from public.products
      where id = v_item.product_id and is_active = true for update;
    if not found then raise exception 'A selected product is unavailable'; end if;
    if coalesce(v_product.stock,0) < v_item.quantity then
      raise exception 'Not enough stock for %', v_product.name;
    end if;
    v_price := case when p_currency = 'JOD' then v_product.price_jod else v_product.price_usd end;
    if v_price is null or v_price < 0 then raise exception 'Product price is unavailable'; end if;
    v_subtotal := v_subtotal + v_price * v_item.quantity;
  end loop;

  insert into public.orders (
    user_id, customer_name, customer_email, customer_phone,
    shipping_address, currency, subtotal, payment_method
  ) values (
    v_user_id, trim(p_customer_name), lower(v_email),
    trim(p_customer_phone), trim(p_shipping_address),
    p_currency, v_subtotal, 'cash_on_delivery'
  ) returning id into v_order_id;

  for v_item in
    select (x->>'product_id')::uuid as product_id,
           (x->>'quantity')::integer as quantity
    from jsonb_array_elements(p_items) x
  loop
    select * into v_product from public.products
      where id = v_item.product_id and is_active = true;
    v_price := case when p_currency = 'JOD' then v_product.price_jod else v_product.price_usd end;
    update public.products set stock = stock - v_item.quantity where id = v_product.id;
    insert into public.order_items (
      order_id, product_id, product_name, quantity, unit_price, currency
    ) values (
      v_order_id, v_product.id, v_product.name, v_item.quantity, v_price, p_currency
    );
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.create_store_order(text,text,text,text,text,text,jsonb) from public, anon;
grant execute on function public.create_store_order(text,text,text,text,text,text,jsonb) to authenticated;
