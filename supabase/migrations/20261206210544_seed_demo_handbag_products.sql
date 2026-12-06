-- Seed clearly labeled demo products for storefront and checkout testing.
-- These are sample records, not real sellable catalog items. All are marked is_demo=true.
insert into public.products (
  name, name_ar, description, description_ar,
  price_jod, price_usd, discount_percent, stock,
  image_url, category_id, is_active, is_demo
)
select
  demo.name, demo.name_ar, demo.description, demo.description_ar,
  demo.price_jod, demo.price_usd, demo.discount_percent, demo.stock,
  demo.image_url, cat.id, true, true
from (values
  (
    'DEMO · Classic Brown Shoulder Bag',
    'تجريبي · حقيبة كتف بنية كلاسيكية',
    'DEMO SAMPLE ONLY — A classic structured brown handbag. Replace this stock image, product copy, and sample price before launch.',
    'عينة تجريبية فقط — حقيبة بنية كلاسيكية. يرجى استبدال الصورة والوصف والسعر قبل الإطلاق.',
    79.00::numeric, 111.00::numeric, 0::numeric, 7,
    'https://images.pexels.com/photos/10919291/pexels-photo-10919291.jpeg?cs=srgb&dl=pexels-mimfathi-10919291.jpg&fm=jpg',
    'Shoulder Bags'
  ),
  (
    'DEMO · Textured Leather Tote',
    'تجريبي · حقيبة توت بملمس جلد',
    'DEMO SAMPLE ONLY — A textured brown leather tote-style sample. Photo and details are temporary placeholders.',
    'عينة تجريبية فقط — حقيبة بنية بملمس جلد. الصورة والتفاصيل مؤقتة للاختبار.',
    89.00::numeric, 125.00::numeric, 10::numeric, 5,
    'https://images.pexels.com/photos/23223854/pexels-photo-23223854.jpeg?cs=srgb&dl=pexels-dhanno-23223854.jpg&fm=jpg',
    'Tote Bags'
  ),
  (
    'DEMO · Pink Mini Handbag',
    'تجريبي · حقيبة يد وردية صغيرة',
    'DEMO SAMPLE ONLY — A pink mini handbag sample with gold-tone details. Not an actual store item.',
    'عينة تجريبية فقط — حقيبة وردية صغيرة بتفاصيل ذهبية. ليست منتجًا حقيقيًا للبيع.',
    39.00::numeric, 55.00::numeric, 15::numeric, 6,
    'https://images.pexels.com/photos/22432983/pexels-photo-22432983.jpeg?cs=srgb&dl=pexels-dhanno-22432983.jpg&fm=jpg',
    'Mini Bags'
  ),
  (
    'DEMO · Brown Strap Crossbody',
    'تجريبي · حقيبة كروس بنية بحزام',
    'DEMO SAMPLE ONLY — A brown handbag with a shoulder strap. Replace with the real product photo before launch.',
    'عينة تجريبية فقط — حقيبة بنية بحزام كتف. استبدلي الصورة بصورة المنتج الفعلي قبل الإطلاق.',
    59.00::numeric, 83.00::numeric, 5::numeric, 8,
    'https://images.pexels.com/photos/22434773/pexels-photo-22434773.jpeg?cs=srgb&dl=pexels-dhanno-22434773.jpg&fm=jpg',
    'Crossbody Bags'
  )
) as demo(name,name_ar,description,description_ar,price_jod,price_usd,discount_percent,stock,image_url,category_name)
join public.categories cat on cat.name=demo.category_name
where not exists (
  select 1 from public.products p where p.name=demo.name
);
