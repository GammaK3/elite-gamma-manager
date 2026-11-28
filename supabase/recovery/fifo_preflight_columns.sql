SELECT
    table_name,
    column_name,
    data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN (
      'stock_movements',
      'sale_items',
      'sales',
      'purchase_items',
      'products'
  )
ORDER BY table_name, ordinal_position;
