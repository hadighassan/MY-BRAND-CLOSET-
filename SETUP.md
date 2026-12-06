# My Brand Closet — setup and release checklist

## What this branch adds
- Customer signup/sign-in, email confirmation-code entry, session persistence and account order history.
- Storefront reads active products from Supabase when available; the existing sample catalog remains a preview fallback.
- Cash-on-delivery checkout calls the database RPC `place_store_order`. Product prices and stock are re-read on the server; the browser never supplies the trusted order total.
- Admin stock field and corrected admin status-message targets.
- SQL RLS policies and a server-side order-creation function.

## Required Supabase setup (not performed automatically)
1. Open the Supabase project SQL Editor.
2. Run `supabase/migrations/202612060001_store_security_orders.sql`.
3. Run `supabase/migrations/202612060002_existing_schema_compat.sql`.
4. Confirm both scripts complete without errors.
5. In Authentication → URL Configuration, set the Site URL to the final storefront URL and add the GitHub Pages URL (and localhost URL used for testing) to Redirect URLs.
6. In Authentication → Providers → Email, enable email confirmations. Configure the email template to expose the one-time token/code if you want code entry; Supabase's default confirmation link flow may instead show a link. SMTP must be configured and tested.
7. Keep the publishable key in the browser only. Never put the Supabase secret/service-role key in HTML, JavaScript, GitHub, or client-side environment variables.
8. Keep the existing admin profile's `role='admin'`. New signups are always assigned `customer` by the database trigger; never trust signup metadata for roles.

## Important schema checks
- Existing categories/products/profiles tables are preserved; the compatibility migration adds `profiles.full_name`, `profiles.phone`, and `products.stock` if missing.
- Products need real active rows and a stock quantity greater than zero to be purchasable.
- Category names should match the storefront category filters (Shoulder, Tote, Crossbody, Mini) for the current filter UI.
- Review and remove any older permissive RLS policies that duplicate the previous product policies. PostgreSQL permissive policies are OR-combined; adding a restrictive policy does not neutralize a separate permissive policy.
- The migration deliberately does not create online-payment processing. Online payment must be added through a payment provider with server-side verification/webhooks before enabling it.

## Before launch
- Run the migrations in a non-production Supabase project first.
- Test signup, email verification, login, logout, account access, product visibility, stock validation, order creation, order history, and admin-only product/order actions with separate customer/admin accounts.
- Verify a customer cannot read another customer's orders, alter their role, write order totals, or change product stock.
- Configure a verified sending domain in Resend before sending production email; `onboarding@resend.dev` is for testing only.
- Configure HTTPS, final redirect URLs, backups, monitoring, and payment-provider webhooks before public launch.

## Current status
This is a review branch, not a production release. The code has not been tested against the live Supabase database in this environment. Do not merge or announce production readiness until the SQL is applied and the end-to-end checks above pass.
