# My Brand Closet — storefront release

## Public storefront
- The public homepage is the storefront. The old `/shop.html` path redirects to `/`.
- `/admin.html` is a separate administrator-only dashboard.
- Arabic and English catalog, JOD/USD prices, discounts, quantity, search, sorting, cart and wishlist are supported.
- Product metadata includes brand, model, unique SKU/reference, bilingual color, country of origin, production date and condition.
- Checkout accepts cash on delivery only. Online card payments are deferred.

## Customer reviews
- Signed-in customers can submit product reviews and app reviews.
- New reviews remain private and pending until administrator approval.
- Only approved reviews are shown publicly.
- Product average and count are recalculated from approved product reviews.

## Release data safety
- Existing demo records remain stored in Supabase for audit/recovery but are inactive and excluded from the public catalog and normal product administration.
- No demo records are inserted by the release interface.
- Add only verified product information and images owned by or licensed to the store.
- Browser config contains the Supabase URL and publishable key only. Never expose service-role or secret keys.

## Production readiness
- Static validation runs on release-branch pushes and pull requests to main.
- Complete real-browser testing with customer/admin accounts.
- Verify email confirmation and password recovery with a production sender.
- Enable leaked-password protection and verify backups, monitoring and domain settings.
