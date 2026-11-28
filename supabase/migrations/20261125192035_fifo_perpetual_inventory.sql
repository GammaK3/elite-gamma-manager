-- FIFO perpetuo: las entradas crean capas y las salidas consumen las capas
-- más antiguas. Esta migración es local; no aplicar al proyecto remoto aún.

BEGIN;

LOCK TABLE public.stock_movements IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE public.purchase_items
  ADD COLUMN cost_status text NOT NULL DEFAULT 'pending_review';

ALTER TABLE public.purchase_items
  ADD CONSTRAINT purchase_items_cost_status_check
  CHECK (cost_status IN ('pending_review', 'documented', 'verified'));

ALTER TABLE public.purchase_items
  ADD CONSTRAINT purchase_items_unit_cost_finite_nonnegative_check
    CHECK (unit_cost >= 0 AND unit_cost::text NOT IN ('NaN', 'Infinity', '-Infinity')),
  ADD CONSTRAINT purchase_items_original_unit_cost_finite_nonnegative_check
    CHECK (original_unit_cost IS NULL OR (
      original_unit_cost >= 0 AND original_unit_cost::text NOT IN ('NaN', 'Infinity', '-Infinity')
    )),
  ADD CONSTRAINT purchase_items_landed_unit_cost_pen_finite_nonnegative_check
    CHECK (landed_unit_cost_pen IS NULL OR (
      landed_unit_cost_pen >= 0 AND landed_unit_cost_pen::text NOT IN ('NaN', 'Infinity', '-Infinity')
    ));

ALTER TABLE public.sale_items
  ALTER COLUMN unit_cost_snapshot DROP NOT NULL;

CREATE TABLE public.inventory_cost_layers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  fifo_sequence bigint GENERATED ALWAYS AS IDENTITY NOT NULL UNIQUE,
  business_id uuid NOT NULL,
  product_id uuid NOT NULL,
  source_movement_id uuid NOT NULL REFERENCES public.stock_movements(id) ON DELETE RESTRICT,
  origin_sale_item_id uuid REFERENCES public.sale_items(id) ON DELETE RESTRICT,
  origin_sale_layer_id uuid REFERENCES public.inventory_cost_layers(id) ON DELETE RESTRICT,
  quantity_original integer NOT NULL CHECK (quantity_original > 0),
  quantity_remaining integer NOT NULL CHECK (quantity_remaining >= 0),
  unit_cost_pen numeric(14, 4),
  cost_status text NOT NULL CHECK (cost_status IN ('pending_review', 'documented', 'verified')),
  received_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT inventory_cost_layers_business_product_fkey
    FOREIGN KEY (business_id, product_id)
    REFERENCES public.products(business_id, id) ON DELETE RESTRICT,
  CONSTRAINT inventory_cost_layers_business_id_unique
    UNIQUE (business_id, id),
  CONSTRAINT inventory_cost_layers_quantity_check
    CHECK (quantity_remaining <= quantity_original),
  CONSTRAINT inventory_cost_layers_cost_check
    CHECK (cost_status = 'pending_review' OR unit_cost_pen IS NOT NULL),
  CONSTRAINT inventory_cost_layers_unit_cost_finite_nonnegative_check
    CHECK (unit_cost_pen IS NULL OR (
      unit_cost_pen >= 0 AND unit_cost_pen::text NOT IN ('NaN', 'Infinity', '-Infinity')
    )),
  CONSTRAINT inventory_cost_layers_origin_sale_consistent_check
    CHECK ((origin_sale_item_id IS NULL) = (origin_sale_layer_id IS NULL))
);

CREATE INDEX inventory_cost_layers_source_movement_idx
  ON public.inventory_cost_layers (source_movement_id);

CREATE UNIQUE INDEX inventory_cost_layers_single_source_movement_idx
  ON public.inventory_cost_layers (source_movement_id)
  WHERE origin_sale_layer_id IS NULL;

CREATE UNIQUE INDEX inventory_cost_layers_return_source_layer_idx
  ON public.inventory_cost_layers (source_movement_id, origin_sale_layer_id)
  WHERE origin_sale_layer_id IS NOT NULL;

CREATE INDEX inventory_cost_layers_fifo_idx
  ON public.inventory_cost_layers (business_id, product_id, fifo_sequence)
  WHERE quantity_remaining > 0;

CREATE INDEX inventory_cost_layers_origin_sale_item_idx
  ON public.inventory_cost_layers (business_id, origin_sale_item_id)
  WHERE origin_sale_item_id IS NOT NULL;

CREATE TABLE public.inventory_cost_allocations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  product_id uuid NOT NULL,
  stock_movement_id uuid NOT NULL REFERENCES public.stock_movements(id) ON DELETE RESTRICT,
  inventory_cost_layer_id uuid NOT NULL REFERENCES public.inventory_cost_layers(id) ON DELETE RESTRICT,
  sale_item_id uuid REFERENCES public.sale_items(id) ON DELETE RESTRICT,
  quantity integer NOT NULL CHECK (quantity > 0),
  unit_cost_pen numeric(14, 4),
  cost_status text NOT NULL CHECK (cost_status IN ('pending_review', 'documented', 'verified')),
  allocated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT inventory_cost_allocations_business_product_fkey
    FOREIGN KEY (business_id, product_id)
    REFERENCES public.products(business_id, id) ON DELETE RESTRICT,
  CONSTRAINT inventory_cost_allocations_layer_unique
    UNIQUE (stock_movement_id, inventory_cost_layer_id),
  CONSTRAINT inventory_cost_allocations_layer_status_check
    CHECK (cost_status = 'pending_review' OR unit_cost_pen IS NOT NULL),
  CONSTRAINT inventory_cost_allocations_unit_cost_finite_nonnegative_check
    CHECK (unit_cost_pen IS NULL OR (
      unit_cost_pen >= 0 AND unit_cost_pen::text NOT IN ('NaN', 'Infinity', '-Infinity')
    ))
);

CREATE INDEX inventory_cost_allocations_business_sale_item_idx
  ON public.inventory_cost_allocations (business_id, sale_item_id)
  WHERE sale_item_id IS NOT NULL;

CREATE INDEX inventory_cost_allocations_layer_idx
  ON public.inventory_cost_allocations (inventory_cost_layer_id);

CREATE TABLE public.inventory_cost_layer_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  inventory_cost_layer_id uuid NOT NULL REFERENCES public.inventory_cost_layers(id) ON DELETE RESTRICT,
  reviewed_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  reviewed_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  previous_unit_cost_pen numeric(14, 4),
  new_unit_cost_pen numeric(14, 4) NOT NULL,
  previous_cost_status text NOT NULL,
  new_cost_status text NOT NULL CHECK (new_cost_status IN ('documented', 'verified')),
  justification text NOT NULL CHECK (pg_catalog.length(pg_catalog.btrim(justification)) > 0),
  CONSTRAINT inventory_cost_layer_reviews_business_layer_fkey
    FOREIGN KEY (business_id, inventory_cost_layer_id)
    REFERENCES public.inventory_cost_layers(business_id, id) ON DELETE RESTRICT
);

CREATE INDEX inventory_cost_layer_reviews_layer_date_idx
  ON public.inventory_cost_layer_reviews (business_id, inventory_cost_layer_id, reviewed_at DESC);

ALTER TABLE public.inventory_cost_layers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_cost_allocations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_cost_layer_reviews ENABLE ROW LEVEL SECURITY;

CREATE POLICY inventory_cost_layers_select_owner
  ON public.inventory_cost_layers
  FOR SELECT TO authenticated
  USING ((SELECT public.owns_business(business_id)));

CREATE POLICY inventory_cost_allocations_select_owner
  ON public.inventory_cost_allocations
  FOR SELECT TO authenticated
  USING ((SELECT public.owns_business(business_id)));

CREATE POLICY inventory_cost_layer_reviews_select_owner
  ON public.inventory_cost_layer_reviews
  FOR SELECT TO authenticated
  USING ((SELECT public.owns_business(business_id)));

REVOKE ALL ON TABLE public.inventory_cost_layers FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.inventory_cost_allocations FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.inventory_cost_layer_reviews FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.inventory_cost_layers TO authenticated;
GRANT SELECT ON TABLE public.inventory_cost_allocations TO authenticated;
GRANT SELECT ON TABLE public.inventory_cost_layer_reviews TO authenticated;

CREATE OR REPLACE FUNCTION public.process_inventory_fifo_movement(
  p_stock_movement_id uuid,
  p_backfill boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_movement public.stock_movements%rowtype;
  v_product public.products%rowtype;
  v_layer public.inventory_cost_layers%rowtype;
  v_return_allocation record;
  v_sale_item_id uuid;
  v_return_sale_item_id uuid;
  v_remaining integer;
  v_take integer;
  v_allocated_quantity integer;
  v_confirmed_quantity integer;
  v_known_quantity integer;
  v_sale_quantity integer;
  v_sale_allocated_quantity integer;
  v_returned_quantity integer;
  v_return_remaining integer;
  v_return_take integer;
  v_existing_returned integer;
  v_return_received_at timestamptz;
  v_cost_total numeric(18, 4);
  v_unit_cost numeric(14, 4);
  v_cost_status text;
  v_all_confirmed boolean;
  v_all_verified boolean;
BEGIN
  SELECT * INTO v_movement
  FROM public.stock_movements sm
  WHERE sm.id = p_stock_movement_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró el movimiento de inventario.';
  END IF;

  IF NOT p_backfill AND (
    auth.uid() IS NULL OR NOT public.owns_business(v_movement.business_id)
  ) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;

  SELECT * INTO v_product
  FROM public.products p
  WHERE p.business_id = v_movement.business_id
    AND p.id = v_movement.product_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El producto del movimiento no existe en este negocio.';
  END IF;

  IF v_movement.quantity_delta = 0 THEN
    RAISE EXCEPTION 'El movimiento debe cambiar la cantidad del inventario.';
  END IF;

  IF v_movement.quantity_delta > 0 THEN
    IF EXISTS (
      SELECT 1 FROM public.inventory_cost_layers l
      WHERE l.business_id = v_movement.business_id
        AND l.source_movement_id = v_movement.id
    ) THEN
      RETURN;
    END IF;

    v_unit_cost := NULL;
    v_cost_status := 'pending_review';

    IF v_movement.movement_type = 'opening' THEN
      v_unit_cost := v_movement.unit_cost;
      v_cost_status := COALESCE(v_product.cost_status, 'pending_review');
    ELSIF v_movement.movement_type = 'purchase' THEN
      SELECT pi.landed_unit_cost_pen, pi.cost_status
      INTO v_unit_cost, v_cost_status
      FROM public.purchase_items pi
      WHERE pi.business_id = v_movement.business_id
        AND pi.id = v_movement.purchase_item_id;

      IF NOT FOUND OR v_unit_cost IS NULL THEN
        v_unit_cost := NULL;
        v_cost_status := 'pending_review';
      END IF;
    ELSIF v_movement.movement_type = 'return'
      AND v_movement.source_reference ~ '^sale-return:[0-9a-fA-F-]{36}:[^:]+$' THEN
      v_return_sale_item_id := pg_catalog.split_part(v_movement.source_reference, ':', 2)::uuid;
      SELECT si.quantity INTO v_sale_quantity
      FROM public.sale_items si
      WHERE si.business_id = v_movement.business_id
        AND si.id = v_return_sale_item_id
        AND si.product_id = v_movement.product_id
      FOR UPDATE;
      IF NOT FOUND THEN
        IF p_backfill THEN
          v_return_sale_item_id := NULL;
          v_unit_cost := NULL;
          v_cost_status := 'pending_review';
        ELSE
          RAISE EXCEPTION 'Return line does not match its sale product.';
        END IF;
      END IF;
      IF v_return_sale_item_id IS NOT NULL THEN
        IF NOT p_backfill AND NOT EXISTS (
          SELECT 1 FROM public.sale_items si
          JOIN public.sales s ON s.business_id = si.business_id AND s.id = si.sale_id
          WHERE si.business_id = v_movement.business_id
            AND si.id = v_return_sale_item_id
            AND s.payment_status = 'confirmed'
            AND s.status IN ('paid', 'preparing', 'shipped', 'delivered')
        ) THEN
          RAISE EXCEPTION 'Return requires a fully paid sale.';
        END IF;
        SELECT COALESCE(pg_catalog.sum(a.quantity), 0)::integer
        INTO v_sale_allocated_quantity
        FROM public.inventory_cost_allocations a
        JOIN public.stock_movements sale_movement ON sale_movement.id = a.stock_movement_id
        WHERE a.business_id = v_movement.business_id
          AND a.sale_item_id = v_return_sale_item_id
          AND sale_movement.movement_type = 'sale';
        IF v_sale_allocated_quantity <> v_sale_quantity THEN
          IF p_backfill THEN
            v_return_sale_item_id := NULL;
            v_unit_cost := NULL;
            v_cost_status := 'pending_review';
          ELSE
            RAISE EXCEPTION 'Sale line has no complete FIFO allocation.';
          END IF;
        END IF;
      END IF;
      IF v_return_sale_item_id IS NOT NULL THEN
        SELECT COALESCE(pg_catalog.sum(sm.quantity_delta), 0)::integer
        INTO v_returned_quantity
        FROM public.stock_movements sm
        WHERE sm.business_id = v_movement.business_id
          AND sm.movement_type = 'return'
          AND sm.id <> v_movement.id
          AND sm.source_reference LIKE 'sale-return:' || v_return_sale_item_id::text || ':%';
        IF v_returned_quantity + v_movement.quantity_delta > v_sale_quantity THEN
          RAISE EXCEPTION 'Return exceeds the originally sold quantity.';
        END IF;
        v_return_remaining := v_movement.quantity_delta;
        v_return_received_at := CASE WHEN p_backfill THEN v_movement.created_at ELSE pg_catalog.clock_timestamp() END;
        FOR v_return_allocation IN
          SELECT a.inventory_cost_layer_id, a.quantity, a.unit_cost_pen, a.cost_status
          FROM public.inventory_cost_allocations a
          JOIN public.stock_movements sale_movement ON sale_movement.id = a.stock_movement_id
          JOIN public.inventory_cost_layers origin_layer ON origin_layer.id = a.inventory_cost_layer_id
          WHERE a.business_id = v_movement.business_id
            AND a.sale_item_id = v_return_sale_item_id
            AND sale_movement.movement_type = 'sale'
          ORDER BY origin_layer.fifo_sequence DESC
          FOR UPDATE OF origin_layer
        LOOP
          EXIT WHEN v_return_remaining = 0;
          SELECT COALESCE(pg_catalog.sum(return_layer.quantity_original), 0)::integer
          INTO v_existing_returned
          FROM public.inventory_cost_layers return_layer
          WHERE return_layer.origin_sale_layer_id = v_return_allocation.inventory_cost_layer_id;
          v_return_take := LEAST(v_return_remaining, v_return_allocation.quantity - v_existing_returned);
          IF v_return_take <= 0 THEN CONTINUE; END IF;
          INSERT INTO public.inventory_cost_layers (
            business_id, product_id, source_movement_id, origin_sale_item_id,
            origin_sale_layer_id, quantity_original, quantity_remaining,
            unit_cost_pen, cost_status, received_at
          ) VALUES (
            v_movement.business_id, v_movement.product_id, v_movement.id,
            v_return_sale_item_id, v_return_allocation.inventory_cost_layer_id,
            v_return_take, v_return_take, v_return_allocation.unit_cost_pen,
            v_return_allocation.cost_status, v_return_received_at
          );
          v_return_remaining := v_return_remaining - v_return_take;
        END LOOP;
        IF v_return_remaining <> 0 THEN
          RAISE EXCEPTION 'Insufficient original FIFO allocations to value the return.';
        END IF;
        RETURN;
      END IF;
    ELSIF v_movement.movement_type = 'return' AND NOT p_backfill THEN
      RAISE EXCEPTION 'Return must be registered through the authorized function.';
    END IF;
    IF v_cost_status NOT IN ('pending_review', 'documented', 'verified') THEN
      v_cost_status := 'pending_review';
    END IF;

    -- Un cero en una capa pendiente suele venir del valor predeterminado del
    -- catálogo; conserva el movimiento fuente, pero deja la valorización sin costo.
    IF v_cost_status = 'pending_review' AND v_unit_cost = 0 THEN
      v_unit_cost := NULL;
    END IF;

    IF v_unit_cost IS NULL AND v_cost_status <> 'pending_review' THEN
      v_cost_status := 'pending_review';
    END IF;

    INSERT INTO public.inventory_cost_layers (
      business_id, product_id, source_movement_id, origin_sale_item_id,
      quantity_original, quantity_remaining, unit_cost_pen,
      cost_status, received_at
    ) VALUES (
      v_movement.business_id, v_movement.product_id, v_movement.id, v_return_sale_item_id,
      v_movement.quantity_delta, v_movement.quantity_delta, v_unit_cost,
      v_cost_status,
      CASE WHEN p_backfill THEN v_movement.created_at ELSE pg_catalog.clock_timestamp() END
    )
    ON CONFLICT DO NOTHING;

    RETURN;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.inventory_cost_allocations a
    WHERE a.stock_movement_id = v_movement.id
  ) THEN
    RETURN;
  END IF;

  v_remaining := -v_movement.quantity_delta;

  IF v_movement.movement_type = 'sale' THEN
    IF v_movement.source_reference !~ '^sale:[0-9a-fA-F-]{36}:item:[0-9a-fA-F-]{36}$' THEN
      RAISE EXCEPTION 'La salida de venta no identifica su línea de venta.';
    END IF;

    v_sale_item_id := pg_catalog.split_part(v_movement.source_reference, ':item:', 2)::uuid;
    PERFORM 1
    FROM public.sale_items si
    WHERE si.business_id = v_movement.business_id
      AND si.id = v_sale_item_id
      AND si.product_id = v_movement.product_id
      AND si.quantity = v_remaining
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'La línea de venta no coincide con el movimiento de salida.';
    END IF;
  END IF;

  FOR v_layer IN
    SELECT l.*
    FROM public.inventory_cost_layers l
    WHERE l.business_id = v_movement.business_id
      AND l.product_id = v_movement.product_id
      AND l.quantity_remaining > 0
    ORDER BY l.fifo_sequence
    FOR UPDATE
  LOOP
    EXIT WHEN v_remaining = 0;
    v_take := LEAST(v_remaining, v_layer.quantity_remaining);

    UPDATE public.inventory_cost_layers
    SET quantity_remaining = quantity_remaining - v_take
    WHERE id = v_layer.id;

    INSERT INTO public.inventory_cost_allocations (
      business_id, product_id, stock_movement_id, inventory_cost_layer_id,
      sale_item_id, quantity, unit_cost_pen, cost_status
    ) VALUES (
      v_movement.business_id, v_movement.product_id, v_movement.id, v_layer.id,
      v_sale_item_id, v_take, v_layer.unit_cost_pen, v_layer.cost_status
    );

    v_remaining := v_remaining - v_take;
  END LOOP;

  IF v_remaining > 0 THEN
    RAISE EXCEPTION 'Capas FIFO insuficientes: faltan % unidades para el movimiento.', v_remaining;
  END IF;

  IF v_movement.movement_type = 'sale' THEN
    SELECT
      COALESCE(pg_catalog.sum(a.quantity), 0)::integer,
      COALESCE(pg_catalog.sum(a.quantity) FILTER (
        WHERE a.cost_status IN ('documented', 'verified')
          AND a.unit_cost_pen IS NOT NULL
      ), 0)::integer,
      COALESCE(pg_catalog.sum(a.quantity * a.unit_cost_pen) FILTER (
        WHERE a.cost_status IN ('documented', 'verified')
          AND a.unit_cost_pen IS NOT NULL
      ), 0)::numeric(18, 4),
      COALESCE(pg_catalog.bool_and(a.cost_status = 'verified' AND a.unit_cost_pen IS NOT NULL), false)
    INTO v_allocated_quantity, v_confirmed_quantity, v_cost_total, v_all_verified
    FROM public.inventory_cost_allocations a
    WHERE a.stock_movement_id = v_movement.id
      AND a.sale_item_id = v_sale_item_id;

    IF v_allocated_quantity = -v_movement.quantity_delta
       AND v_confirmed_quantity = v_allocated_quantity THEN
      UPDATE public.sale_items
      SET unit_cost_snapshot = v_cost_total / v_allocated_quantity,
          cost_status_snapshot = CASE WHEN v_all_verified THEN 'verified' ELSE 'documented' END
      WHERE business_id = v_movement.business_id
        AND id = v_sale_item_id;
    ELSE
      UPDATE public.sale_items
      SET unit_cost_snapshot = NULL,
          cost_status_snapshot = 'pending_review'
      WHERE business_id = v_movement.business_id
        AND id = v_sale_item_id;
    END IF;
  END IF;
END;
$function$;


REVOKE ALL ON FUNCTION public.process_inventory_fifo_movement(uuid, boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.process_inventory_fifo_trigger()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  PERFORM public.process_inventory_fifo_movement(NEW.id, false);
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.process_inventory_fifo_trigger() FROM PUBLIC, anon, authenticated;

DO $backfill$
DECLARE
  v_movement_id uuid;
BEGIN
  FOR v_movement_id IN
    SELECT sm.id
    FROM public.stock_movements sm
    ORDER BY sm.created_at, sm.id
  LOOP
    PERFORM public.process_inventory_fifo_movement(v_movement_id, true);
  END LOOP;
END;
$backfill$;

CREATE TRIGGER stock_movements_apply_fifo_costs
AFTER INSERT ON public.stock_movements
FOR EACH ROW
EXECUTE FUNCTION public.process_inventory_fifo_trigger();

CREATE OR REPLACE VIEW public.inventory_fifo_product_balances
WITH (security_invoker = true)
AS
SELECT
  p.business_id,
  p.id AS product_id,
  p.name AS product_name,
  COALESCE(ledger.quantity, 0)::integer AS stock_quantity,
  COALESCE(layer_totals.layer_quantity, 0)::integer AS layer_quantity,
  COALESCE(ledger.quantity, 0)::integer - COALESCE(layer_totals.layer_quantity, 0)::integer AS quantity_difference,
  COALESCE(layer_totals.valued_quantity, 0)::integer AS valued_quantity,
  COALESCE(layer_totals.inventory_value_pen, 0)::numeric(18, 2) AS inventory_value_pen,
  COALESCE(layer_totals.pending_quantity, 0)::integer AS pending_quantity,
  layer_totals.pending_candidate_value_pen,
  COALESCE(layer_totals.unknown_pending_quantity, 0)::integer AS unknown_pending_quantity
FROM public.products p
LEFT JOIN LATERAL (
  SELECT COALESCE(pg_catalog.sum(sm.quantity_delta), 0)::integer AS quantity
  FROM public.stock_movements sm
  WHERE sm.business_id = p.business_id AND sm.product_id = p.id
) ledger ON true
LEFT JOIN LATERAL (
  SELECT
    COALESCE(pg_catalog.sum(l.quantity_remaining), 0)::integer AS layer_quantity,
    COALESCE(pg_catalog.sum(l.quantity_remaining) FILTER (
      WHERE l.cost_status IN ('documented', 'verified') AND l.unit_cost_pen IS NOT NULL
    ), 0)::integer AS valued_quantity,
    COALESCE(pg_catalog.sum(l.quantity_remaining * l.unit_cost_pen) FILTER (
      WHERE l.cost_status IN ('documented', 'verified') AND l.unit_cost_pen IS NOT NULL
    ), 0)::numeric(18, 2) AS inventory_value_pen,
    COALESCE(pg_catalog.sum(l.quantity_remaining) FILTER (
      WHERE l.cost_status = 'pending_review' OR l.unit_cost_pen IS NULL
    ), 0)::integer AS pending_quantity,
    pg_catalog.sum(l.quantity_remaining * l.unit_cost_pen) FILTER (
      WHERE l.cost_status = 'pending_review' AND l.unit_cost_pen IS NOT NULL
    )::numeric(18, 2) AS pending_candidate_value_pen,
    COALESCE(pg_catalog.sum(l.quantity_remaining) FILTER (
      WHERE l.cost_status = 'pending_review' AND l.unit_cost_pen IS NULL
    ), 0)::integer AS unknown_pending_quantity
  FROM public.inventory_cost_layers l
  WHERE l.business_id = p.business_id AND l.product_id = p.id
) layer_totals ON true;

CREATE OR REPLACE VIEW public.inventory_fifo_sale_costs
WITH (security_invoker = true)
AS
WITH line_costs AS (
  SELECT
    si.business_id,
    si.sale_id,
    si.id AS sale_item_id,
    si.quantity,
    COALESCE(pg_catalog.sum(a.quantity) FILTER (WHERE sm.movement_type = 'sale'), 0)::integer AS allocated_quantity,
    COALESCE(pg_catalog.sum(a.quantity) FILTER (
      WHERE sm.movement_type = 'sale'
        AND a.cost_status IN ('documented', 'verified')
        AND a.unit_cost_pen IS NOT NULL
    ), 0)::integer AS confirmed_quantity,
    COALESCE(pg_catalog.sum(a.quantity * a.unit_cost_pen) FILTER (
      WHERE sm.movement_type = 'sale'
        AND a.cost_status IN ('documented', 'verified')
        AND a.unit_cost_pen IS NOT NULL
    ), 0)::numeric(18, 2) AS confirmed_cogs_pen
  FROM public.sale_items si
  LEFT JOIN public.inventory_cost_allocations a
    ON a.business_id = si.business_id AND a.sale_item_id = si.id
  LEFT JOIN public.stock_movements sm ON sm.id = a.stock_movement_id
  GROUP BY si.business_id, si.sale_id, si.id, si.quantity
), sale_totals AS (
  SELECT
    s.business_id,
    s.id AS sale_id,
    s.status AS sale_status,
    s.payment_status,
    s.sale_date,
    s.payment_confirmed_at,
    s.total_amount::numeric(18, 2) AS sale_total_pen,
    COUNT(l.sale_item_id)::integer AS sale_item_count,
    COALESCE(pg_catalog.sum(l.quantity), 0)::integer AS sold_quantity,
    COALESCE(pg_catalog.sum(l.allocated_quantity), 0)::integer AS allocated_quantity,
    COALESCE(pg_catalog.sum(l.quantity - l.confirmed_quantity), 0)::integer AS pending_cost_quantity,
    pg_catalog.bool_and(l.allocated_quantity = l.quantity AND l.confirmed_quantity = l.quantity) AS all_costs_confirmed,
    COALESCE(pg_catalog.sum(l.confirmed_cogs_pen), 0)::numeric(18, 2) AS known_cogs_pen
  FROM public.sales s
  LEFT JOIN line_costs l ON l.business_id = s.business_id AND l.sale_id = s.id
  GROUP BY s.business_id, s.id, s.status, s.payment_status, s.sale_date, s.payment_confirmed_at, s.total_amount
)
SELECT
  st.business_id,
  st.sale_id,
  st.sale_status,
  st.payment_status,
  st.sale_date,
  st.payment_confirmed_at,
  st.sale_total_pen,
  st.sale_item_count,
  st.sold_quantity,
  st.allocated_quantity,
  st.pending_cost_quantity,
  COALESCE(st.all_costs_confirmed, false) AS all_costs_confirmed,
  CASE WHEN st.sale_item_count > 0 AND st.all_costs_confirmed THEN st.known_cogs_pen END AS cogs_pen,
  CASE WHEN st.sale_item_count > 0 AND st.all_costs_confirmed THEN st.sale_total_pen - st.known_cogs_pen END AS gross_profit_pen,
  CASE
    WHEN st.sale_item_count > 0 AND st.all_costs_confirmed AND st.sale_total_pen > 0
      THEN ((st.sale_total_pen - st.known_cogs_pen) / st.sale_total_pen) * 100
  END AS gross_margin_percent
FROM sale_totals st;

REVOKE ALL ON public.inventory_fifo_product_balances FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.inventory_fifo_sale_costs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.inventory_fifo_product_balances TO authenticated;
GRANT SELECT ON public.inventory_fifo_sale_costs TO authenticated;

CREATE OR REPLACE VIEW public.inventory_fifo_return_cogs
WITH (security_invoker = true)
AS
SELECT
  sm.business_id,
  sm.id AS return_movement_id,
  sm.product_id,
  COALESCE(l.return_date, sm.created_at) AS return_date,
  sm.source_reference AS return_reference,
  l.origin_sale_item_id AS sale_item_id,
  si.sale_id,
  sm.quantity_delta AS returned_quantity,
  l.cost_status,
  (l.origin_sale_item_id IS NOT NULL
    AND l.traced_quantity = sm.quantity_delta
    AND l.all_costs_confirmed) AS cost_confirmed,
  CASE
    WHEN l.origin_sale_item_id IS NOT NULL
      AND l.traced_quantity = sm.quantity_delta
      AND l.all_costs_confirmed
    THEN l.cogs_reduction_pen
  END::numeric(18, 4) AS cogs_reduction_pen
FROM public.stock_movements sm
LEFT JOIN LATERAL (
  SELECT
    pg_catalog.min(layer.business_id::text)::uuid AS business_id,
    pg_catalog.min(layer.origin_sale_item_id::text)::uuid AS origin_sale_item_id,
    pg_catalog.sum(layer.quantity_original)::integer AS traced_quantity,
    pg_catalog.max(layer.received_at) AS return_date,
    CASE
      WHEN pg_catalog.bool_and(layer.cost_status = 'verified' AND layer.unit_cost_pen IS NOT NULL) THEN 'verified'
      WHEN pg_catalog.bool_and(layer.cost_status IN ('documented', 'verified') AND layer.unit_cost_pen IS NOT NULL) THEN 'documented'
      ELSE 'pending_review'
    END AS cost_status,
    COALESCE(pg_catalog.bool_and(
      layer.origin_sale_item_id IS NOT NULL
      AND layer.cost_status IN ('documented', 'verified')
      AND layer.unit_cost_pen IS NOT NULL
    ), false) AS all_costs_confirmed,
    pg_catalog.sum(layer.quantity_original * layer.unit_cost_pen)::numeric(18, 4) AS cogs_reduction_pen
  FROM public.inventory_cost_layers layer
  WHERE layer.source_movement_id = sm.id
) l ON true
LEFT JOIN public.sale_items si
  ON si.business_id = l.business_id AND si.id = l.origin_sale_item_id
WHERE sm.movement_type = 'return';

REVOKE ALL ON public.inventory_fifo_return_cogs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.inventory_fifo_return_cogs TO authenticated;

CREATE OR REPLACE FUNCTION public.review_inventory_cost_layer(
  p_business_id uuid,
  p_layer_id uuid,
  p_unit_cost_pen numeric,
  p_cost_status text,
  p_justification text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_product_id uuid;
  v_layer public.inventory_cost_layers%rowtype;
  v_child public.inventory_cost_layers%rowtype;
  v_sale_item public.sale_items%rowtype;
  v_sale_item_id uuid;
  v_layer_ids uuid[];
  v_next_layer_ids uuid[];
  v_seen_layer_ids uuid[] := ARRAY[]::uuid[];
  v_affected_sale_item_ids uuid[] := ARRAY[]::uuid[];
  v_allocated_quantity integer;
  v_confirmed_quantity integer;
  v_confirmed_cost numeric(18, 4);
  v_all_verified boolean;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;
  IF p_unit_cost_pen IS NULL OR p_unit_cost_pen < 0
    OR p_unit_cost_pen::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'El costo confirmado debe ser un importe finito igual o mayor que cero.';
  END IF;
  IF p_cost_status IS NULL OR p_cost_status NOT IN ('documented', 'verified') THEN
    RAISE EXCEPTION 'El estado debe ser documentado o verificado.';
  END IF;
  IF p_justification IS NULL OR pg_catalog.length(pg_catalog.btrim(p_justification)) = 0 THEN
    RAISE EXCEPTION 'La justificación de la revisión es obligatoria.';
  END IF;

  SELECT l.product_id INTO v_product_id
  FROM public.inventory_cost_layers l
  WHERE l.business_id = p_business_id AND l.id = p_layer_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la capa de inventario.'; END IF;

  PERFORM 1
  FROM public.products p
  WHERE p.business_id = p_business_id AND p.id = v_product_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El producto de la capa no existe en este negocio.'; END IF;

  SELECT * INTO v_layer
  FROM public.inventory_cost_layers l
  WHERE l.business_id = p_business_id AND l.id = p_layer_id
  FOR UPDATE;
  IF v_layer.cost_status <> 'pending_review' THEN
    RAISE EXCEPTION 'Solo se pueden revisar capas pendientes.';
  END IF;
  IF v_layer.origin_sale_item_id IS NOT NULL THEN
    RAISE EXCEPTION 'El costo de esta devolución deriva de la venta original; revisa primero sus capas de costo.';
  END IF;

  INSERT INTO public.inventory_cost_layer_reviews (
    business_id, inventory_cost_layer_id, reviewed_by,
    previous_unit_cost_pen, new_unit_cost_pen,
    previous_cost_status, new_cost_status, justification
  ) VALUES (
    p_business_id, p_layer_id, auth.uid(), v_layer.unit_cost_pen,
    p_unit_cost_pen, v_layer.cost_status, p_cost_status, pg_catalog.btrim(p_justification)
  );

  UPDATE public.inventory_cost_layers
  SET unit_cost_pen = p_unit_cost_pen, cost_status = p_cost_status
  WHERE business_id = p_business_id AND id = p_layer_id;

  -- Phase 1: propagate the reviewed cost through each derived return layer.
  v_layer_ids := ARRAY[p_layer_id];
  WHILE COALESCE(pg_catalog.array_length(v_layer_ids, 1), 0) > 0 LOOP
    v_next_layer_ids := ARRAY[]::uuid[];
    FOR v_layer IN
      SELECT l.*
      FROM public.inventory_cost_layers l
      WHERE l.business_id = p_business_id
        AND l.id = ANY(v_layer_ids)
        AND NOT (l.id = ANY(v_seen_layer_ids))
      ORDER BY l.fifo_sequence
      FOR UPDATE
    LOOP
      v_seen_layer_ids := pg_catalog.array_append(v_seen_layer_ids, v_layer.id);

      UPDATE public.inventory_cost_allocations a
      SET unit_cost_pen = v_layer.unit_cost_pen,
          cost_status = v_layer.cost_status
      WHERE a.business_id = p_business_id
        AND a.inventory_cost_layer_id = v_layer.id
        AND (a.unit_cost_pen IS DISTINCT FROM v_layer.unit_cost_pen
          OR a.cost_status IS DISTINCT FROM v_layer.cost_status);

      FOR v_sale_item_id IN
        SELECT DISTINCT a.sale_item_id
        FROM public.inventory_cost_allocations a
        JOIN public.stock_movements sm ON sm.id = a.stock_movement_id
        WHERE a.business_id = p_business_id
          AND a.inventory_cost_layer_id = v_layer.id
          AND a.sale_item_id IS NOT NULL
          AND sm.movement_type = 'sale'
        ORDER BY a.sale_item_id
      LOOP
        IF NOT (v_sale_item_id = ANY(v_affected_sale_item_ids)) THEN
          v_affected_sale_item_ids := pg_catalog.array_append(v_affected_sale_item_ids, v_sale_item_id);
        END IF;
      END LOOP;

      FOR v_child IN
        SELECT derived.*
        FROM public.inventory_cost_layers derived
        WHERE derived.business_id = p_business_id
          AND derived.origin_sale_layer_id = v_layer.id
          AND NOT (derived.id = ANY(v_seen_layer_ids))
        ORDER BY derived.fifo_sequence
        FOR UPDATE
      LOOP
        UPDATE public.inventory_cost_layers
        SET unit_cost_pen = v_layer.unit_cost_pen,
            cost_status = v_layer.cost_status
        WHERE business_id = p_business_id AND id = v_child.id;
        IF NOT (v_child.id = ANY(v_next_layer_ids)) THEN
          v_next_layer_ids := pg_catalog.array_append(v_next_layer_ids, v_child.id);
        END IF;
      END LOOP;
    END LOOP;
    v_layer_ids := v_next_layer_ids;
  END LOOP;

  -- Phase 2: recalculate every affected sale item after all allocations are current.
  FOREACH v_sale_item_id IN ARRAY v_affected_sale_item_ids LOOP
    SELECT * INTO v_sale_item
    FROM public.sale_items si
    WHERE si.business_id = p_business_id AND si.id = v_sale_item_id
    FOR UPDATE;
    IF NOT FOUND THEN CONTINUE; END IF;

    SELECT
      COALESCE(pg_catalog.sum(a.quantity), 0)::integer,
      COALESCE(pg_catalog.sum(a.quantity) FILTER (
        WHERE a.cost_status IN ('documented', 'verified')
          AND a.unit_cost_pen IS NOT NULL
      ), 0)::integer,
      COALESCE(pg_catalog.sum(a.quantity * a.unit_cost_pen) FILTER (
        WHERE a.cost_status IN ('documented', 'verified')
          AND a.unit_cost_pen IS NOT NULL
      ), 0)::numeric(18, 4),
      COALESCE(pg_catalog.bool_and(a.cost_status = 'verified' AND a.unit_cost_pen IS NOT NULL), false)
    INTO v_allocated_quantity, v_confirmed_quantity, v_confirmed_cost, v_all_verified
    FROM public.inventory_cost_allocations a
    JOIN public.stock_movements sm ON sm.id = a.stock_movement_id
    WHERE a.business_id = p_business_id
      AND a.sale_item_id = v_sale_item_id
      AND sm.movement_type = 'sale';

    IF v_allocated_quantity = v_sale_item.quantity
      AND v_confirmed_quantity = v_sale_item.quantity THEN
      UPDATE public.sale_items
      SET unit_cost_snapshot = v_confirmed_cost / v_sale_item.quantity,
          cost_status_snapshot = CASE WHEN v_all_verified THEN 'verified' ELSE 'documented' END
      WHERE business_id = p_business_id AND id = v_sale_item_id;
    ELSE
      UPDATE public.sale_items
      SET unit_cost_snapshot = NULL,
          cost_status_snapshot = 'pending_review'
      WHERE business_id = p_business_id AND id = v_sale_item_id;
    END IF;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public.review_inventory_cost_layer(uuid, uuid, numeric, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.review_inventory_cost_layer(uuid, uuid, numeric, text, text) TO authenticated;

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
    RAISE EXCEPTION 'El estado del respaldo de costo no es válido.';
  END IF;

  SELECT * INTO v_purchase
  FROM public.purchases p
  WHERE p.id = p_purchase_id AND p.business_id = p_business_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la compra.'; END IF;
  IF v_purchase.status <> 'draft' THEN
    RAISE EXCEPTION 'Solo puedes agregar productos a compras en borrador.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = p_product_id AND p.business_id = p_business_id AND p.is_active = true
  ) THEN
    RAISE EXCEPTION 'El producto no existe, no pertenece al negocio o está archivado.';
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

CREATE OR REPLACE FUNCTION public.add_sale_item(
  p_business_id uuid,
  p_sale_id uuid,
  p_product_id uuid,
  p_quantity integer,
  p_unit_price numeric
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_sale_status text;
  v_product public.products%rowtype;
  v_current_stock integer;
  v_already_in_sale integer;
  v_item_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'La cantidad debe ser mayor que cero.';
  END IF;
  IF p_unit_price IS NULL
    OR p_unit_price <= 0
    OR p_unit_price::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RAISE EXCEPTION 'El precio de venta debe ser mayor que cero.';
  END IF;

  SELECT s.status INTO v_sale_status
  FROM public.sales s
  WHERE s.id = p_sale_id AND s.business_id = p_business_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la venta.'; END IF;
  IF v_sale_status <> 'draft' THEN
    RAISE EXCEPTION 'Solo puedes agregar productos a una venta en borrador.';
  END IF;

  SELECT * INTO v_product
  FROM public.products p
  WHERE p.id = p_product_id
    AND p.business_id = p_business_id
    AND p.is_active = true
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El producto no existe, está archivado o no pertenece al negocio.';
  END IF;
  IF v_product.min_sale_price IS NOT NULL AND p_unit_price < v_product.min_sale_price THEN
    RAISE EXCEPTION 'El precio está por debajo del mínimo interno del producto. Ajusta el precio antes de continuar.';
  END IF;

  SELECT COALESCE(pg_catalog.sum(sm.quantity_delta), 0)::integer
  INTO v_current_stock
  FROM public.stock_movements sm
  WHERE sm.business_id = p_business_id AND sm.product_id = p_product_id;
  SELECT COALESCE(pg_catalog.sum(si.quantity), 0)::integer
  INTO v_already_in_sale
  FROM public.sale_items si
  WHERE si.business_id = p_business_id
    AND si.sale_id = p_sale_id
    AND si.product_id = p_product_id;
  IF v_current_stock < v_already_in_sale + p_quantity THEN
    RAISE EXCEPTION 'Stock insuficiente. Disponible: %, ya agregado a esta venta: %.',
      v_current_stock, v_already_in_sale;
  END IF;

  INSERT INTO public.sale_items (
    business_id, sale_id, product_id, quantity, unit_price,
    unit_cost_snapshot, discount_amount, product_name_snapshot,
    sku_snapshot, cost_status_snapshot, min_sale_price_snapshot
  ) VALUES (
    p_business_id, p_sale_id, p_product_id, p_quantity, p_unit_price,
    NULL, 0, v_product.name, v_product.sku,
    'pending_review', v_product.min_sale_price
  ) RETURNING id INTO v_item_id;

  UPDATE public.sale_items
  SET discount_amount = 0
  WHERE business_id = p_business_id AND sale_id = p_sale_id;

  UPDATE public.sales s
  SET product_subtotal = COALESCE((
        SELECT pg_catalog.sum(si.quantity * si.unit_price)
        FROM public.sale_items si
        WHERE si.business_id = p_business_id AND si.sale_id = p_sale_id
      ), 0),
      discount_amount = 0,
      total_amount = COALESCE((
        SELECT pg_catalog.sum(si.quantity * si.unit_price)
        FROM public.sale_items si
        WHERE si.business_id = p_business_id AND si.sale_id = p_sale_id
      ), 0),
      updated_at = pg_catalog.now()
  WHERE s.business_id = p_business_id AND s.id = p_sale_id;

  RETURN v_item_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.confirm_sale_payment(
  p_business_id uuid,
  p_payment_id uuid,
  p_cash_account_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_payment public.payments%rowtype;
  v_sale public.sales%rowtype;
  v_confirmed_before numeric(14, 2);
  v_confirmed_after numeric(14, 2);
  v_stock integer;
  r record;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments pm
  WHERE pm.business_id = p_business_id AND pm.id = p_payment_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró el registro de pago.'; END IF;
  IF v_payment.payment_status <> 'pending' THEN RAISE EXCEPTION 'Este pago ya fue procesado.'; END IF;

  SELECT * INTO v_sale
  FROM public.sales s
  WHERE s.business_id = p_business_id AND s.id = v_payment.sale_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la venta del pago.'; END IF;
  IF v_sale.status <> 'pending_payment' THEN RAISE EXCEPTION 'La venta no está pendiente de pago.'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.cash_accounts ca
    WHERE ca.business_id = p_business_id
      AND ca.id = p_cash_account_id
      AND ca.is_active = true
      AND ca.currency_code = 'PEN'
  ) THEN
    RAISE EXCEPTION 'Selecciona una cuenta de caja activa en PEN.';
  END IF;

  SELECT COALESCE(pg_catalog.sum(pm.amount), 0)::numeric(14, 2)
  INTO v_confirmed_before
  FROM public.payments pm
  WHERE pm.business_id = p_business_id
    AND pm.sale_id = v_sale.id
    AND pm.payment_status = 'confirmed';
  v_confirmed_after := v_confirmed_before + v_payment.amount;
  IF v_confirmed_after > v_sale.total_amount THEN
    RAISE EXCEPTION 'La confirmación superaría el total de la venta.';
  END IF;

  IF v_confirmed_after >= v_sale.total_amount THEN
    PERFORM p.id
    FROM public.products p
    JOIN (
      SELECT si.product_id
      FROM public.sale_items si
      WHERE si.business_id = p_business_id AND si.sale_id = v_sale.id
      GROUP BY si.product_id
    ) x ON x.product_id = p.id
    WHERE p.business_id = p_business_id
    ORDER BY p.id
    FOR UPDATE OF p;

    FOR r IN
      SELECT si.product_id, pg_catalog.sum(si.quantity)::integer AS quantity_needed
      FROM public.sale_items si
      WHERE si.business_id = p_business_id AND si.sale_id = v_sale.id
      GROUP BY si.product_id
      ORDER BY si.product_id
    LOOP
      SELECT COALESCE(pg_catalog.sum(sm.quantity_delta), 0)::integer
      INTO v_stock
      FROM public.stock_movements sm
      WHERE sm.business_id = p_business_id AND sm.product_id = r.product_id;
      IF v_stock < r.quantity_needed THEN
        RAISE EXCEPTION 'Stock insuficiente para completar la venta. Producto: %, disponible: %, requerido: %.',
          r.product_id, v_stock, r.quantity_needed;
      END IF;
    END LOOP;
  END IF;

  UPDATE public.payments
  SET payment_status = 'confirmed',
      received_at = pg_catalog.now(),
      verified_by = auth.uid(),
      cash_account_id = p_cash_account_id
  WHERE business_id = p_business_id AND id = p_payment_id;

  INSERT INTO public.cash_movements (
    business_id, cash_account_id, movement_type, direction,
    amount, effective_at, payment_method, external_reference,
    notes, created_by
  ) VALUES (
    p_business_id, p_cash_account_id, 'sale_receipt', 'in',
    v_payment.amount, pg_catalog.now(), v_payment.payment_method,
    'sale-payment:' || p_payment_id::text,
    'Pago de venta ' || COALESCE(v_sale.sale_number, v_sale.id::text) || ' verificado personalmente.',
    auth.uid()
  ) ON CONFLICT DO NOTHING;

  IF v_confirmed_after >= v_sale.total_amount THEN
    INSERT INTO public.stock_movements (
      business_id, product_id, movement_type, quantity_delta,
      unit_cost, notes, created_by, source_reference, source_date
    )
    SELECT
      si.business_id, si.product_id, 'sale', -si.quantity,
      NULL, 'Salida por venta ' || COALESCE(v_sale.sale_number, v_sale.id::text) || ' pagada al 100%.',
      auth.uid(), 'sale:' || v_sale.id::text || ':item:' || si.id::text,
      (pg_catalog.now() AT TIME ZONE 'America/Lima')::date
    FROM public.sale_items si
    WHERE si.business_id = p_business_id AND si.sale_id = v_sale.id
    ORDER BY si.product_id, si.id
    ON CONFLICT DO NOTHING;

    UPDATE public.sales
    SET status = 'paid',
        payment_status = 'confirmed',
        payment_confirmed_at = pg_catalog.now(),
        updated_at = pg_catalog.now()
    WHERE business_id = p_business_id AND id = v_sale.id;
  ELSE
    UPDATE public.sales
    SET payment_status = 'pending', updated_at = pg_catalog.now()
    WHERE business_id = p_business_id AND id = v_sale.id;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.register_sale_return(
  p_business_id uuid,
  p_sale_id uuid,
  p_sale_item_id uuid,
  p_product_id uuid,
  p_quantity integer,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_sale public.sales%rowtype;
  v_sale_item public.sale_items%rowtype;
  v_product public.products%rowtype;
  v_existing public.stock_movements%rowtype;
  v_source_reference text;
  v_returned_quantity integer;
  v_movement_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'La cantidad devuelta debe ser un entero mayor que cero.';
  END IF;
  IF p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9_-]{1,80}$' THEN
    RAISE EXCEPTION 'La clave de operación no es válida.';
  END IF;

  SELECT * INTO v_sale
  FROM public.sales s
  WHERE s.business_id = p_business_id AND s.id = p_sale_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'No se encontró la venta.'; END IF;
  IF v_sale.payment_status IS DISTINCT FROM 'confirmed'
    OR v_sale.status IS NULL
    OR v_sale.status NOT IN ('paid', 'preparing', 'shipped', 'delivered') THEN
    RAISE EXCEPTION 'Solo se pueden registrar devoluciones de ventas pagadas y confirmadas.';
  END IF;

  SELECT * INTO v_product
  FROM public.products p
  WHERE p.business_id = p_business_id AND p.id = p_product_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El producto no pertenece a este negocio.'; END IF;

  SELECT * INTO v_sale_item
  FROM public.sale_items si
  WHERE si.business_id = p_business_id
    AND si.sale_id = p_sale_id
    AND si.id = p_sale_item_id
    AND si.product_id = p_product_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'La línea y el producto no pertenecen a esta venta.'; END IF;

  v_source_reference := 'sale-return:' || p_sale_item_id::text || ':' || p_idempotency_key;
  SELECT * INTO v_existing
  FROM public.stock_movements sm
  WHERE sm.business_id = p_business_id
    AND sm.movement_type = 'return'
    AND sm.source_reference = v_source_reference;
  IF FOUND THEN
    IF v_existing.product_id <> p_product_id OR v_existing.quantity_delta <> p_quantity THEN
      RAISE EXCEPTION 'La clave de operación ya se utilizó con otros datos.';
    END IF;
    RETURN v_existing.id;
  END IF;

  SELECT COALESCE(pg_catalog.sum(sm.quantity_delta), 0)::integer
  INTO v_returned_quantity
  FROM public.stock_movements sm
  WHERE sm.business_id = p_business_id
    AND sm.movement_type = 'return'
    AND sm.source_reference LIKE 'sale-return:' || p_sale_item_id::text || ':%';
  IF v_returned_quantity + p_quantity > v_sale_item.quantity THEN
    RAISE EXCEPTION 'La devolución supera la cantidad originalmente vendida.';
  END IF;

  INSERT INTO public.stock_movements (
    business_id, product_id, movement_type, quantity_delta,
    notes, created_by, source_reference, source_date
  ) VALUES (
    p_business_id, p_product_id, 'return', p_quantity,
    'Devolución de unidades de venta confirmada.', auth.uid(),
    v_source_reference, (pg_catalog.now() AT TIME ZONE 'America/Lima')::date
  ) RETURNING id INTO v_movement_id;

  RETURN v_movement_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.register_sale_return(uuid, uuid, uuid, uuid, integer, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_sale_return(uuid, uuid, uuid, uuid, integer, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.receive_purchase_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(NEW.business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.purchase_items pi
    WHERE pi.business_id = NEW.business_id
      AND pi.purchase_id = NEW.id
      AND (pi.landed_unit_cost_pen IS NULL OR pi.landed_unit_cost_pen < 0
        OR pi.landed_unit_cost_pen::text IN ('NaN', 'Infinity', '-Infinity'))
  ) THEN
    RAISE EXCEPTION 'La compra contiene líneas sin costo final válido en PEN.';
  END IF;

  INSERT INTO public.stock_movements (
    business_id, product_id, purchase_id, purchase_item_id,
    movement_type, quantity_delta, unit_cost, notes, created_by
  )
  SELECT
    pi.business_id, pi.product_id, pi.purchase_id, pi.id,
    'purchase', pi.quantity, pi.landed_unit_cost_pen,
    'Ingreso por compra; costo aterrizado por unidad en PEN', auth.uid()
  FROM public.purchase_items pi
  WHERE pi.business_id = NEW.business_id AND pi.purchase_id = NEW.id
  ORDER BY pi.product_id, pi.id
  ON CONFLICT (business_id, purchase_item_id) DO NOTHING;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.receive_purchase_stock() FROM PUBLIC, anon, authenticated;

COMMIT;
