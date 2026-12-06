-- Remove legacy permissive product policies before relying on the new policies.
drop policy if exists "Public can view active products" on public.products;
drop policy if exists "Admins manage products" on public.products;

-- Reject duplicate product IDs in one RPC payload so a client cannot bypass stock checks.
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
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Cart is empty';
  end if;
  if p_currency not in ('JOD','USD') then raise exception 'Invalid currency'; end if;
  if (select count(*) from jsonb_array_elements(p_items)) <>
     (select count(distinct value->>'product_id') from jsonb_array_elements(p_items)) then
    raise exception 'Duplicate cart items are not allowed';
  end if;
  v_name := nullif(trim(p_shipping_name),'');
  v_phone := nullif(trim(p_shipping_phone),'');
  v_address := nullif(trim(p_shipping_address),'');
  if v_name is null or v_phone is null or v_address is null then
    raise exception 'Shipping name, phone and address are required';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    if not (v_item ? 'product_id') or not (v_item ? 'quantity') then raise exception 'Invalid cart item'; end if;
    if (v_item->>'product_id') !~* '^[0-9a-f-]{36}$' then raise exception 'Invalid product ID'; end if;
    if (v_item->>'quantity') !~ '^[0-9]+$' then raise exception 'Invalid quantity'; end if;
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
