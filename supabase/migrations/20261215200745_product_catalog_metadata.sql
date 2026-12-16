-- Add structured handbag identity, color and product rating metadata.
-- SKU is optional, but when supplied it must be unique (case-insensitively).
-- Ratings are entered and maintained by the store administrator.

alter table public.products
  add column if not exists brand text,
  add column if not exists model text,
  add column if not exists sku text,
  add column if not exists color text,
  add column if not exists color_ar text,
  add column if not exists rating_average numeric(2,1) not null default 0,
  add column if not exists rating_count integer not null default 0;

alter table public.products
  drop constraint if exists products_rating_average_check;
alter table public.products
  add constraint products_rating_average_check
  check (rating_average >= 0 and rating_average <= 5);

alter table public.products
  drop constraint if exists products_rating_count_check;
alter table public.products
  add constraint products_rating_count_check
  check (rating_count >= 0);

create unique index if not exists products_sku_unique_idx
  on public.products (lower(trim(sku)))
  where sku is not null and length(trim(sku)) > 0;

comment on column public.products.brand is 'Brand or designer name shown in the product catalog.';
comment on column public.products.model is 'Product model or collection name.';
comment on column public.products.sku is 'Unique store product reference / SKU.';
comment on column public.products.color is 'Product color in English.';
comment on column public.products.color_ar is 'Product color in Arabic.';
comment on column public.products.rating_average is 'Admin-maintained average product rating from 0 to 5.';
comment on column public.products.rating_count is 'Number of ratings represented by rating_average.';
