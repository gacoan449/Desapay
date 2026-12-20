-- Restrict helper functions used by the page-layout publication flow.
-- Keep authenticated EXECUTE unchanged: publish_page_layout and rollback_page_layout
-- are SECURITY INVOKER and call these helpers under the caller's privileges.
REVOKE EXECUTE ON FUNCTION public.assert_firebase_totp_super_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_valid_page_layout(text, jsonb) FROM PUBLIC, anon;
