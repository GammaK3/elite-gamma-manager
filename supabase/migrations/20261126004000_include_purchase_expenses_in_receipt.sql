CREATE OR REPLACE FUNCTION public.receive_purchase(
    p_business_id uuid,
    p_purchase_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_purchase public.purchases%rowtype;
    v_item_count integer;
    v_invalid_cost_count integer;
    v_total_qty integer;
    v_original_subtotal numeric(18,6);
    v_extra_costs_pen numeric(18,6);
    v_landed_total_pen numeric(18,2);
    v_shipping_pen numeric(18,2);
    v_other_pen numeric(18,2);
    v_expense_transport_pen numeric(18,2);
    v_expense_other_pen numeric(18,2);
BEGIN
    IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT *
    INTO v_purchase
    FROM public.purchases p
    WHERE p.id = p_purchase_id
      AND p.business_id = p_business_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró la compra.';
    END IF;

    IF v_purchase.status <> 'draft' THEN
        RAISE EXCEPTION 'Solo puedes recibir compras en borrador.';
    END IF;

    IF v_purchase.original_currency_code IS NULL
       OR pg_catalog.length(pg_catalog.btrim(v_purchase.original_currency_code)) <> 3 THEN
        RAISE EXCEPTION 'La moneda original de la compra no es válida.';
    END IF;

    IF v_purchase.exchange_rate IS NULL OR v_purchase.exchange_rate <= 0 THEN
        RAISE EXCEPTION 'El tipo de cambio debe ser mayor que cero.';
    END IF;

    IF v_purchase.original_currency_code = 'PEN'
       AND v_purchase.exchange_rate <> 1 THEN
        RAISE EXCEPTION 'Para compras en PEN, el tipo de cambio debe ser 1.';
    END IF;

    IF v_purchase.original_currency_code <> 'PEN'
       AND v_purchase.exchange_rate_date IS NULL THEN
        RAISE EXCEPTION 'Falta la fecha del tipo de cambio.';
    END IF;

    SELECT
        count(*)::integer,
        coalesce(sum(pi.quantity), 0)::integer,
        coalesce(sum(pi.quantity * pi.original_unit_cost), 0)::numeric(18,6),
        count(*) FILTER (
            WHERE pi.original_unit_cost IS NULL
               OR pi.original_unit_cost < 0
        )::integer
    INTO
        v_item_count,
        v_total_qty,
        v_original_subtotal,
        v_invalid_cost_count
    FROM public.purchase_items pi
    WHERE pi.business_id = p_business_id
      AND pi.purchase_id = p_purchase_id;

    IF v_item_count = 0 THEN
        RAISE EXCEPTION 'No puedes recibir una compra sin productos.';
    END IF;

    IF v_invalid_cost_count > 0 THEN
        RAISE EXCEPTION 'La compra contiene costos unitarios inválidos.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.purchase_items pi
        LEFT JOIN public.products p
          ON p.business_id = pi.business_id
         AND p.id = pi.product_id
        WHERE pi.business_id = p_business_id
          AND pi.purchase_id = p_purchase_id
          AND (
              pi.quantity <= 0
              OR pi.original_unit_cost IS NULL
              OR pi.original_unit_cost < 0
              OR p.id IS NULL
          )
    ) THEN
        RAISE EXCEPTION 'La compra contiene líneas con producto, cantidad o costo inválido.';
    END IF;

    IF v_total_qty <= 0 THEN
        RAISE EXCEPTION 'La cantidad total de la compra debe ser mayor que cero.';
    END IF;

    -- Gastos antiguos: permanecen en sus columnas originales.
    -- Gastos nuevos: se agregan por categoría, siempre en PEN.
    SELECT
        coalesce(sum(pe.amount_pen) FILTER (
            WHERE pe.expense_type = 'transport'
        ), 0)::numeric(18,2),
        coalesce(sum(pe.amount_pen) FILTER (
            WHERE pe.expense_type IN (
                'insurance',
                'customs',
                'handling',
                'other'
            )
        ), 0)::numeric(18,2)
    INTO
        v_expense_transport_pen,
        v_expense_other_pen
    FROM public.purchase_expenses pe
    WHERE pe.business_id = p_business_id
      AND pe.purchase_id = p_purchase_id;

    v_shipping_pen :=
        pg_catalog.round(v_purchase.shipping_cost_pen, 2)
        + v_expense_transport_pen;

    v_other_pen :=
        pg_catalog.round(v_purchase.other_costs_pen, 2)
        + v_expense_other_pen;

    v_extra_costs_pen := v_shipping_pen + v_other_pen;

    -- Costo unitario final: costo convertido + gastos asignados.
    UPDATE public.purchase_items pi
    SET unit_cost = pi.original_unit_cost,
        original_currency_code = v_purchase.original_currency_code,
        exchange_rate = v_purchase.exchange_rate,
        landed_unit_cost_pen = pg_catalog.round(
            (pi.original_unit_cost * v_purchase.exchange_rate)
            + (
                v_extra_costs_pen
                * CASE
                    WHEN v_original_subtotal > 0
                        THEN (pi.quantity * pi.original_unit_cost)
                             / v_original_subtotal
                    ELSE pi.quantity::numeric / v_total_qty
                  END
                / pi.quantity
            ),
            2
        )
    WHERE pi.business_id = p_business_id
      AND pi.purchase_id = p_purchase_id;

    SELECT
        coalesce(sum(pi.quantity * pi.landed_unit_cost_pen), 0)::numeric(18,2)
    INTO v_landed_total_pen
    FROM public.purchase_items pi
    WHERE pi.business_id = p_business_id
      AND pi.purchase_id = p_purchase_id;

    UPDATE public.purchases
    SET original_subtotal = v_original_subtotal,
        allocated_shipping_pen = v_shipping_pen,
        allocated_other_costs_pen = v_other_pen,
        landed_total_pen = v_landed_total_pen
    WHERE id = p_purchase_id
      AND business_id = p_business_id;

    -- El trigger existente genera los movimientos FIFO.
    UPDATE public.purchases
    SET status = 'received'
    WHERE id = p_purchase_id
      AND business_id = p_business_id;
END;
$function$;
