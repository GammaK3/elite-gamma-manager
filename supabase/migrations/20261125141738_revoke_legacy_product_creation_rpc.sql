-- The current application creates products through create_product_catalog_item.
-- Retain the old SECURITY INVOKER RPC only for service_role maintenance access.
REVOKE EXECUTE ON FUNCTION public.create_product_with_stock(
  uuid, text, text, text, uuid, uuid,
  numeric, numeric, numeric, numeric, integer, integer
) FROM authenticated;;
