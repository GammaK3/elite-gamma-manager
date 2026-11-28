SELECT
    p.sku,
    sm.id AS movement_id,
    sm.quantity_delta,
    sm.unit_cost AS movement_unit_cost,
    p.original_unit_cost,
    p.cost_status AS product_cost_status,
    CASE
        WHEN sm.unit_cost IS NULL THEN 'SIN COSTO EN MOVIMIENTO'
        WHEN sm.unit_cost <> p.original_unit_cost THEN 'COSTOS DIFERENTES'
        ELSE 'COINCIDE'
    END AS cost_comparison
FROM public.stock_movements sm
JOIN public.products p
    ON p.id = sm.product_id
   AND p.business_id = sm.business_id
WHERE sm.movement_type = 'opening'
ORDER BY p.sku;