-- Ensure anonymous catalog policy evaluation can call the admin predicate.
-- It returns false when auth.uid() is null.
grant execute on function public.is_store_admin() to anon, authenticated;
