# My Brand Closet — setup and release checklist

## What this review branch includes
- Existing storefront loads active products and categories from Supabase.
- Customer account page supports signup, sign-in, password reset, and order history.
- Checkout requires a signed-in customer and submits orders through a database RPC.
- Admin page supports product management and stock quantities.
- Database migrations add profile/order tables and RLS policies, then harden the order RPC.
- Online payment is intentionally disabled; checkout currently supports cash on delivery only.

## Apply Supabase migrations in this exact order
1. Open the correct Supabase project → SQL Editor.
2. Run `supabase/migrations/202612060001_secure_store_foundation.sql`.
3. Run `supabase/migrations/202612060002_catalog_policy_grants.sql`.
4. Run `supabase/migrations/202612060003_harden_create_store_order.sql`.
5. Confirm each query completes successfully. Do this in a test project first if possible.

These migrations preserve the existing `products`, `categories`, and `profiles` tables and add `products.stock` if it is missing. New signups are assigned the `customer` role by a database trigger; admin role must only be assigned manually by a trusted project owner.

## Supabase Auth settings
- Enable email confirmations in Authentication → Providers → Email.
- Set the Site URL to the final GitHub Pages URL and add that URL plus localhost test URLs to Authentication → URL Configuration → Redirect URLs.
- The account page uses Supabase's confirmation-link flow, not a custom numeric OTP form.
- SMTP must be tested with a real signup. Resend's `onboarding@resend.dev` sender is for testing; verify your own sending domain before production.
- Never put the Supabase secret/service-role key in browser files. The public publishable key in `store-config.js` is intended for browser use only when RLS is correctly configured.

## Before accepting real orders
- Add real products and active categories in the admin panel. Set stock above zero for purchasable items.
- Category names should contain Shoulder, Tote, Crossbody, or Mini (or the corresponding Arabic terms) to map to the current storefront filters.
- Test signup, email confirmation, login, password reset, logout, order history, cash-on-delivery checkout, stock decrement, and admin-only product/order actions using separate customer and admin accounts.
- Verify customers cannot read other customers' orders, change their role, write order totals, or alter stock.
- Review any pre-existing RLS policies in Supabase. PostgreSQL permissive policies are OR-combined; a separate permissive policy can unintentionally broaden access.
- Configure backups, monitoring, and HTTPS. Do not enable online payment until a provider and server-side payment verification/webhooks are implemented.

## Release status
This branch is for review and testing, not a production-ready release. The code has not been run against the live Supabase project in this environment, and no zero-defect guarantee is possible. Do not merge or announce production readiness until migrations and end-to-end checks pass.
