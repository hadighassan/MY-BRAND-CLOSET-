-- Add demo markers and propagate them to orders whenever any cart item is a demo product.
alter table public.products
  add column if not exists is_demo boolean not null default false;
alter table public.orders
  add column if not exists is_demo boolean not null default false;

CREATE OR REPLACE FUNCTION private.create_store_order_impl(p_customer_name text, p_customer_email text, p_customer_phone text, p_shipping_address text, p_currency text, p_payment_method text, p_locale text, p_items jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_email text;
  v_email_confirmed_at timestamptz;
  v_order_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_unit_price numeric(12,2);
  v_product public.products%rowtype;
  v_item record;
  v_is_demo boolean := false;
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
    if coalesce(v_product.is_demo,false) then
      v_is_demo := true;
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
    shipping_address, currency, subtotal, status, payment_method, payment_status, is_demo
  ) values (
    v_user_id, trim(p_customer_name), lower(v_email), trim(p_customer_phone),
    trim(p_shipping_address), p_currency, v_subtotal, 'pending',
    'cash_on_delivery', 'pending', v_is_demo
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
$function$
;

revoke all on function private.create_store_order_impl(text,text,text,text,text,text,text,jsonb)
  from public, anon, authenticated;
grant execute on function private.create_store_order_impl(text,text,text,text,text,text,text,jsonb)
  to authenticated;
