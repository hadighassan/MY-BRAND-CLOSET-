-- Keep product ratings synchronized with approved customer reviews.
create or replace function private.recalculate_product_rating(p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.products p
  set
    rating_average = coalesce((
      select round(avg(r.rating)::numeric, 1)
      from public.reviews r
      where r.review_type = 'product'
        and r.product_id = p_product_id
        and r.status = 'approved'
    ), 0),
    rating_count = (
      select count(*)::integer
      from public.reviews r
      where r.review_type = 'product'
        and r.product_id = p_product_id
        and r.status = 'approved'
    )
  where p.id = p_product_id;
end;
$$;

create or replace function private.sync_product_rating_from_review()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_product_id uuid;
  v_new_product_id uuid;
begin
  if tg_op <> 'INSERT' and old.review_type = 'product' then
    v_old_product_id := old.product_id;
  end if;
  if tg_op <> 'DELETE' and new.review_type = 'product' then
    v_new_product_id := new.product_id;
  end if;
  if v_old_product_id is not null then
    perform private.recalculate_product_rating(v_old_product_id);
  end if;
  if v_new_product_id is not null
     and v_new_product_id is distinct from v_old_product_id then
    perform private.recalculate_product_rating(v_new_product_id);
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

revoke all on function private.recalculate_product_rating(uuid) from public, anon, authenticated;
revoke all on function private.sync_product_rating_from_review() from public, anon, authenticated;

drop trigger if exists reviews_sync_product_rating on public.reviews;
create trigger reviews_sync_product_rating
after insert or update or delete on public.reviews
for each row execute function private.sync_product_rating();

update public.products p
set
  rating_average = coalesce((
    select round(avg(r.rating)::numeric, 1)
    from public.reviews r
    where r.review_type = 'product'
      and r.product_id = p.id
      and r.status = 'approved'
  ), 0),
  rating_count = (
    select count(*)::integer
    from public.reviews r
    where r.review_type = 'product'
      and r.product_id = p.id
      and r.status = 'approved'
  );

-- Retain demo records for audit/recovery, but remove them from the live catalog.
update public.products
set is_active = false, updated_at = now()
where is_demo = true and is_active = true;
