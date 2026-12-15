# My Brand Closet — setup and release checklist

## What this review branch includes
- Storefront reads active products and categories from Supabase and supports Arabic/English product names and descriptions.
- JOD/USD pricing, percentage discounts, stock availability, cart, and wishlist.
- Customer signup, email confirmation (confirmation link or six-digit code, depending on the Supabase email template), sign-in, password recovery, and order history.
- Checkout requires a confirmed signed-in account and sends product IDs, quantities, selected currency, and locale to a server-side RPC.
- The database calculates discounted prices, validates stock and customer details, writes order snapshots (including the chosen Arabic or English product name), and decrements stock within the order transaction.
- Admin dashboard supports products, Arabic/English product details, brand, model, unique SKU/reference, English/Arabic color, manually maintained rating average/count, categories, discounts, image upload, stock, customers, order details/status, and a basic sales summary.
- Cash on delivery only. Checkout presents this as the sole available payment method. Online card payments are intentionally deferred to a later phase and are not required for the initial cash-on-delivery launch.

## Supabase migration status
All seven migrations listed below have been applied to the connected Supabase project and are recorded in its migration history. Their matching SQL files are committed under `supabase/migrations/`.

Do not run the older migration filenames from earlier drafts. The migration preserves existing products, categories, and profiles, adds Arabic catalog fields, orders/order items, stock/discount fields, a private admin predicate, Auth profile triggers, RLS policies, product image storage policy, and the locale-aware order RPC.

## Supabase Auth and email
- Confirm that email confirmations are enabled in Authentication → Providers → Email.
- Set the Site URL to the final GitHub Pages URL and add the required URLs under Authentication → URL Configuration → Redirect URLs.
- Test a complete signup, confirmation, sign-in, password reset, and recovery flow using a real customer email address.
- SMTP still needs a real delivery test. The Resend `onboarding@resend.dev` sender is intended for testing; verify your own sending domain before production.
- Supabase's leaked-password protection is currently disabled. Enable it in Auth password security settings before launch.
- Never put a Supabase secret/service-role key in browser files. Only the project's publishable key belongs in `store-config.js`, and only with RLS correctly configured.

## Data setup before accepting orders
- Add active categories and products from the admin page. Set stock above zero for items you intend to sell.
- Provide English and Arabic product names/descriptions and category names. The storefront falls back to English when an Arabic field is blank.
- Category names containing Shoulder, Tote, Crossbody, or Mini (or their corresponding Arabic terms) map to the current storefront filters.
- The connected project now contains four active starter categories and four marked demo products. No real customer orders have been placed.

## Automated validation
A GitHub Actions workflow now runs on pushes to the review branch and pull requests targeting `main`. It parses the inline JavaScript in the storefront/admin/account/checkout pages, checks for duplicate HTML IDs, validates migration filename format, checks the checkout locale parameter, and rejects browser-exposed secret/service-role settings. The latest run passed.

## Verification completed
- The migration was applied successfully and appears in Supabase migration history.
- A transaction-wrapped SQL integration test placed an Arabic-language DEMO order at the discounted database price, set the order demo marker, and decremented stock; the test transaction was rolled back. Verification confirmed zero saved orders and restored demo stock.
- Anonymous access was checked: only active products were visible; anonymous users could not read orders, execute the order RPC, or use the private schema.
- A customer session could see only its own profile and could not promote its role to admin.
- The admin session passed the private admin predicate and could read both profiles.
- Frontend inline JavaScript parsed successfully for the storefront, admin, account, and checkout pages; no duplicate HTML IDs were found.

## Demo products for testing
Four sample products are currently seeded in the connected Supabase project: a brown shoulder bag, light grey tote, white mini handbag, and brown crossbody. Each is marked `is_demo=true`, uses a temporary Pexels stock photo verified against its Pexels source page, and has a sample JOD/USD price, discount, and stock quantity.

Demo products are visibly labeled in the storefront, cart, checkout, customer order history, and admin order list. An order containing any demo product is stored with `orders.is_demo=true`. The admin summary excludes demo orders from real-order and sales totals and reports them separately.

The demo catalog and photo-refresh migrations are applied to the connected Supabase project and committed under `supabase/migrations/`:
- `20261206210348_add_demo_product_and_order_markers.sql`
- `20261206210544_seed_demo_handbag_products.sql`
- `20261206211413_refresh_demo_stock_images.sql`
- `20261206212721_use_verified_pexels_tote_and_crossbody_photos.sql`
- `20261215200745_product_catalog_metadata.sql`

Pexels stock photos are allowed on websites and e-commerce shops under the [Pexels license](https://www.pexels.com/license/), but these sample photos are not photos of actual inventory. Replace them with the real product photos before launch.

## Remaining before production
- Complete an end-to-end browser test with real customer/admin accounts, including email delivery, confirmation links/OTP, password reset, image upload, cart/checkout, and order status updates.
- Verify SMTP and the sender domain with Resend.
- Enable leaked-password protection in Supabase Auth.
- Replace the four demo products and Pexels images with the real catalog and review product/category content and imagery. Demo orders are explicitly marked and excluded from the admin sales totals.
- Transactional order emails are not implemented yet. Online card payments and provider webhooks are deferred to a later phase by product decision, not an initial-launch blocker.
- Review backups, monitoring, and final GitHub Pages deployment settings.

## Release status

- The public homepage at `/` is currently a bilingual Arabic/English Coming Soon page. It is marked noindex while using the temporary Vercel preview domain.
- The full catalogue remains available at `/shop.html` for private review. That page is noindex and checks for a signed-in Supabase user whose `profiles.role` is `admin`; otherwise it redirects to the Coming Soon homepage.
- The management dashboard is at `/admin.html`, also marked noindex. It requires the existing administrator account; the database currently has one profile with the admin role. The dashboard supports bilingual products/categories, image uploads, price and discount edits, stock, customer records, orders, and order statuses.
- The isolated Vercel project `my-brand-closet-preview` is publicly reachable at https://my-brand-closet-preview.vercel.app/. Vercel SSO/password protection is disabled on this separate project so the Coming Soon page can be viewed publicly. No custom production domain is attached.
- This Vercel deployment is a production-target deployment only within the isolated preview project; it does not publish or change the primary GitHub Pages site.
- The GitHub pull request remains Draft and has not been merged into `main`. The main GitHub Pages site remains unchanged. Do not merge or connect the real store domain until the owner explicitly approves.
- Cash on delivery remains the only configured payment method. Online payments are deferred. A full interactive browser test with real customer/admin sign-ins and image upload is still outstanding.


## Product catalog metadata added (2026-12-15)
- Product records now store optional brand/designer, model/collection, a unique case-insensitive SKU/reference, English and Arabic color, rating average (0–5), and rating count.
- Stock quantity and JOD/USD prices were already stored and remain editable in the product form.
- The admin form validates ratings and SKU format before saving. The database also enforces the 0–5 rating range, nonnegative rating count, and SKU uniqueness.
- The storefront displays brand/model, reference, color, and ratings; search includes brand, model, SKU, color, and description; a “Top rated” sort is available.
- Product ratings are currently entered manually by the administrator. This is not yet a customer-submitted review/rating workflow.
- The live Supabase migration is recorded as `20261215200745_product_catalog_metadata`.
- Static validation now includes `shop.html`. The latest check passed, and the updated isolated Vercel review deployment is READY.
