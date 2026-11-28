WITH movement_summary AS (
    SELECT
        movement_type,
        CASE
            WHEN quantity_delta > 0 THEN 'entrada'
            WHEN quantity_delta < 0 THEN 'salida'
            ELSE 'cero'
        END AS direction,
        COUNT(*) AS total_movements,
        SUM(ABS(quantity_delta)) AS total_units
    FROM public.stock_movements
    GROUP BY movement_type, direction
),
checks AS (
    SELECT
        'Movimientos con cantidad cero' AS check_name,
        COUNT(*) AS total
    FROM public.stock_movements
    WHERE quantity_delta = 0

    UNION ALL

    SELECT
        'Ventas con referencia mal formada',
        COUNT(*)
    FROM public.stock_movements
    WHERE movement_type = 'sale'
      AND quantity_delta < 0
      AND source_reference !~ '^sale:[0-9a-fA-F-]{36}:item:[0-9a-fA-F-]{36}$'

    UNION ALL

    SELECT
        'Ventas cuya línea no coincide',
        COUNT(*)
    FROM public.stock_movements sm
    WHERE sm.movement_type = 'sale'
      AND sm.quantity_delta < 0
      AND sm.source_reference ~ '^sale:[0-9a-fA-F-]{36}:item:[0-9a-fA-F-]{36}$'
      AND NOT EXISTS (
          SELECT 1
          FROM public.sale_items si
          WHERE si.business_id = sm.business_id
            AND si.id = split_part(sm.source_reference, ':item:', 2)::uuid
            AND si.product_id = sm.product_id
            AND si.quantity = -sm.quantity_delta
      )

    UNION ALL

    SELECT
        'Compras sin purchase_item vinculado',
        COUNT(*)
    FROM public.stock_movements sm
    WHERE sm.movement_type = 'purchase'
      AND sm.quantity_delta > 0
      AND NOT EXISTS (
          SELECT 1
          FROM public.purchase_items pi
          WHERE pi.business_id = sm.business_id
            AND pi.id = sm.purchase_item_id
      )

    UNION ALL

    SELECT
        'Devoluciones con referencia mal formada',
        COUNT(*)
    FROM public.stock_movements
    WHERE movement_type = 'return'
      AND quantity_delta > 0
      AND source_reference !~ '^sale-return:[0-9a-fA-F-]{36}:[^:]+$'
)
SELECT
    'MOVIMIENTO' AS section,
    movement_type AS detail,
    direction AS result,
    total_movements AS quantity
FROM movement_summary

UNION ALL

SELECT
    'CONTROL',
    check_name,
    'registros detectados',
    total
FROM checks

ORDER BY section, detail, result;
