-- Use Pexels stock photos verified against their original free-download pages.
update public.products
set image_url='https://images.pexels.com/photos/36356746/pexels-photo-36356746.jpeg?cs=srgb&dl=pexels-valentin-ivantsov-2154772556-36356746.jpg&fm=jpg',
    description='DEMO SAMPLE ONLY — A light grey tote bag from a free Pexels stock photo. Replace with your own product image and copy before launch.'
where name='DEMO · Minimal Grey Tote';

update public.products
set image_url='https://images.pexels.com/photos/27204288/pexels-photo-27204288.jpeg?cs=srgb&dl=pexels-jose-martin-segura-benites-1422456152-27204288.jpg&fm=jpg',
    description='DEMO SAMPLE ONLY — A brown leather crossbody-style bag with a strap from a free Pexels stock photo. Replace with your own product image and copy before launch.'
where name='DEMO · Brown Strap Crossbody';
