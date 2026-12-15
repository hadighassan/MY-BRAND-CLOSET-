-- Seed the four storefront categories in both supported languages.
-- Idempotent: existing categories with the same English name are retained.

insert into public.categories (name, name_ar, is_active)
select v.name, v.name_ar, true
from (values
  ('Shoulder Bags','حقائب كتف'),
  ('Tote Bags','حقائب كبيرة'),
  ('Crossbody Bags','حقائب كروس'),
  ('Mini Bags','حقائب صغيرة')
) as v(name,name_ar)
where not exists (
  select 1 from public.categories c
  where lower(c.name)=lower(v.name)
);
