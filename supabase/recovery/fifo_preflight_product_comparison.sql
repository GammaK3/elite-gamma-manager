SELECT
    p.sku,
    p.id AS product_id,
    p.source_stock_initial,
    p.physical_stock_at_opening,
    COALESCE(SUM(sm.quantity_delta) FILTER (
        WHERE sm.movement_type = 'opening'
    ), 0) AS opening_movement_qty,
    COALESCE(SUM(sm.quantity_delta), 0) AS movement_stock,
    ps.stock_quantity AS view_stock,
    p.original_unit_cost,
    p.cost_status
FROM public.products p
LEFT JOIN public.stock_movements sm
    ON sm.business_id = p.business_id
   AND sm.product_id = p.id
LEFT JOIN public.product_stock ps
    ON ps.business_id = p.business_id
   AND ps.product_id = p.id
GROUP BY
    p.id,
    p.sku,
    p.source_stock_initial,
    p.physical_stock_at_opening,
    p.original_unit_cost,
    p.cost_status,
    ps.stock_quantity
ORDER BY p.sku;