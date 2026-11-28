-- Keep the ordinary purchase-item RPC from bypassing audited cost review.
-- This forward migration is safe for existing schemas: CREATE OR REPLACE only
-- replaces this exact function signature and does not touch purchase data.
CREATE OR REPLACE FUNCTION public.add_purchase_item_with_cost_status(
  p_business_id uuid,
  p_purchase_id uuid,
  p_product_id uuid,
  p_quantity integer,
  p_original_unit_cost numeric,
  p_cost_status text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_purchase public.purchases%rowtype;
  v_item_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'La cantidad debe ser mayor que cero.';
  END IF;
  IF p_original_unit_cost IS NULL OR p_original_unit_cost < 0
    OR p_original_unit_cost::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'El costo unitario original debe ser igual o mayor que cero.';
  END IF;
  IF p_cost_status IS NULL OR p_cost_status NOT IN ('pending_review', 'documented') THEN
    RAISE EXCEPTION USING MESSAGE = 'El estado del respaldo de costo no es v' || pg_catalog.chr(225) || 'lido.';
  END IF;

  SELECT * INTO v_purchase
  FROM public.purchases p
  WHERE p.id = p_purchase_id AND p.business_id = p_business_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING MESSAGE = 'No se encontr' || pg_catalog.chr(243) || ' la compra.'; END IF;
  IF v_purchase.status <> 'draft' THEN
    RAISE EXCEPTION 'Solo puedes agregar productos a compras en borrador.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = p_product_id AND p.business_id = p_business_id AND p.is_active = true
  ) THEN
    RAISE EXCEPTION USING MESSAGE = 'El producto no existe, no pertenece al negocio o est' || pg_catalog.chr(225) || ' archivado.';
  END IF;

  INSERT INTO public.purchase_items (
    business_id, purchase_id, product_id, quantity, unit_cost,
    original_currency_code, original_unit_cost, exchange_rate,
    landed_unit_cost_pen, cost_status
  ) VALUES (
    p_business_id, p_purchase_id, p_product_id, p_quantity, p_original_unit_cost,
    v_purchase.original_currency_code, p_original_unit_cost, v_purchase.exchange_rate,
    NULL, p_cost_status
  ) RETURNING id INTO v_item_id;

  RETURN v_item_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.add_purchase_item_with_cost_status(uuid, uuid, uuid, integer, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_purchase_item_with_cost_status(uuid, uuid, uuid, integer, numeric, text) TO authenticated;
