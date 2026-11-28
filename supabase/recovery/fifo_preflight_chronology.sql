WITH ordered_movements AS (
    SELECT
        business_id,
        product_id,
        id,
        movement_type,
        quantity_delta,
        created_at,
        SUM(quantity_delta) OVER (
            PARTITION BY business_id, product_id
            ORDER BY created_at, id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS running_balance
    FROM public.stock_movements
),
checks AS (
    SELECT
        'Productos con saldo cronológico negativo' AS check_name,
        COUNT(*) AS total
    FROM (
        SELECT business_id, product_id
        FROM ordered_movements
        GROUP BY business_id, product_id
        HAVING MIN(running_balance) < 0
    ) x

    UNION ALL

    SELECT
        'Movimientos que dejan saldo negativo',
        COUNT(*)
    FROM ordered_movements
    WHERE running_balance < 0

    UNION ALL

    SELECT
        'Grupos con fechas de creación repetidas',
        COUNT(*)
    FROM (
        SELECT business_id, product_id, created_at
        FROM public.stock_movements
        GROUP BY business_id, product_id, created_at
        HAVING COUNT(*) > 1
    ) x
)
SELECT
    'TIPOS' AS section,
    movement_type AS detail,
    COUNT(*)::bigint AS total,
    SUM(quantity_delta)::bigint AS net_units
FROM public.stock_movements
GROUP BY movement_type

UNION ALL

SELECT
    'CONTROL',
    check_name,
    total,
    NULL::bigint
FROM checks

UNION ALL

SELECT
    'RESUMEN',
    'Total de movimientos',
    COUNT(*)::bigint,
    SUM(quantity_delta)::bigint
FROM public.stock_movements

ORDER BY section, detail;
