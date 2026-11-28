
-- Core covering indexes for relationships used by ELITE GAMMA's day-to-day workflows.
-- Import-batch and audit-user foreign keys are intentionally left out until import
-- and audit histories become high-volume query paths.

CREATE INDEX IF NOT EXISTS cash_movements_business_cash_account_idx
  ON public.cash_movements (business_id, cash_account_id);

CREATE INDEX IF NOT EXISTS payments_business_sale_idx
  ON public.payments (business_id, sale_id);

CREATE INDEX IF NOT EXISTS payments_business_cash_account_idx
  ON public.payments (business_id, cash_account_id);

CREATE INDEX IF NOT EXISTS sales_business_customer_idx
  ON public.sales (business_id, customer_id);

CREATE INDEX IF NOT EXISTS sale_items_business_sale_idx
  ON public.sale_items (business_id, sale_id);

CREATE INDEX IF NOT EXISTS sale_items_business_product_idx
  ON public.sale_items (business_id, product_id);

CREATE INDEX IF NOT EXISTS purchases_business_supplier_idx
  ON public.purchases (business_id, supplier_id);

CREATE INDEX IF NOT EXISTS purchase_items_business_product_idx
  ON public.purchase_items (business_id, product_id);

CREATE INDEX IF NOT EXISTS products_business_brand_idx
  ON public.products (business_id, brand_id);

CREATE INDEX IF NOT EXISTS products_business_category_idx
  ON public.products (business_id, category_id);

CREATE INDEX IF NOT EXISTS inventory_count_items_business_product_idx
  ON public.inventory_count_items (business_id, product_id);

CREATE INDEX IF NOT EXISTS inventory_discrepancies_business_product_idx
  ON public.inventory_discrepancies (business_id, product_id);

CREATE INDEX IF NOT EXISTS stock_movements_business_purchase_idx
  ON public.stock_movements (business_id, purchase_id);
;
