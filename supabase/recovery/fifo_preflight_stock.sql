SELECT
    c.relname AS view_name,
    pg_get_viewdef(c.oid, true) AS view_definition
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relname = 'product_stock';

SELECT
    column_name,
    data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'product_stock'
ORDER BY ordinal_position;

SELECT
    COUNT(*) AS total_products,
    COUNT(*) FILTER (
        WHERE source_stock_initial IS NULL
    ) AS missing_source_stock,
    COUNT(*) FILTER (
        WHERE physical_stock_at_opening IS NULL
    ) AS missing_opening_stock,
    COUNT(*) FILTER (
        WHERE original_unit_cost IS NULL
    ) AS missing_original_cost,
    COUNT(*) FILTER (
        WHERE cost_status IS NULL
    ) AS missing_cost_status
FROM public.products;