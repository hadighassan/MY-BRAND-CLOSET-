-- Replace the initial demo image URLs with the reviewed Pexels sample images.
update public.products
set image_url='https://images.pexels.com/photos/10919291/pexels-photo-10919291.jpeg?cs=srgb&dl=pexels-mimfathi-10919291.jpg&fm=jpg',
    description='DEMO SAMPLE ONLY — A structured brown handbag from a free Pexels stock photo. Replace with your own product image and copy before launch.'
where name='DEMO · Classic Brown Shoulder Bag';

update public.products
set image_url='https://images.pexels.com/photos/36356691/pexels-photo-36356691.jpeg?cs=srgb&dl=pexels-valentin-ivantsov-2154772556-36356691.jpg&fm=jpg',
    name='DEMO · Minimal Grey Tote',
    name_ar='تجريبي · حقيبة توت رمادية بسيطة',
    description='DEMO SAMPLE ONLY — A minimalist light grey tote handbag from a free Pexels stock photo. Replace with your own product image and copy before launch.',
    description_ar='عينة تجريبية فقط — حقيبة توت رمادية بسيطة من صور Pexels المجانية. استبدليها بصور ووصف منتجك الفعلي قبل الإطلاق.'
where name='DEMO · Textured Leather Tote';

update public.products
set image_url='https://images.pexels.com/photos/11114126/pexels-photo-11114126.jpeg?cs=srgb&dl=pexels-onbab-11114126.jpg&fm=jpg',
    name='DEMO · White Mini Handbag',
    name_ar='تجريبي · حقيبة يد بيضاء صغيرة',
    description='DEMO SAMPLE ONLY — A small white handbag from a free Pexels stock photo. Replace with your own product image and copy before launch.',
    description_ar='عينة تجريبية فقط — حقيبة بيضاء صغيرة من صور Pexels المجانية. استبدليها بصورة ووصف منتجك الفعلي قبل الإطلاق.'
where name='DEMO · Pink Mini Handbag';

update public.products
set image_url='https://images.pexels.com/photos/23223854/pexels-photo-23223854.jpeg?cs=srgb&dl=pexels-dhanno-23223854.jpg&fm=jpg',
    description='DEMO SAMPLE ONLY — A brown textured handbag with a long strap from a free Pexels stock photo. Replace with your own product image and copy before launch.'
where name='DEMO · Brown Strap Crossbody';
