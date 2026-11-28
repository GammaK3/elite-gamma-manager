BEGIN;

SELECT plan(15);

-- Usuario y negocio aislados para las pruebas.
INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, created_at, updated_at
)
VALUES (
    'b0000000-0000-4000-8000-000000000001',
    'authenticated',
    'authenticated',
    'purchase-expenses-test@example.test',
    '',
    now(),
    now()
);

INSERT INTO public.businesses (id, name, owner_id)
VALUES (
    'b0000000-0000-4000-8000-000000000002',
    'Purchase expenses test',
    'b0000000-0000-4000-8000-000000000001'
);

SELECT set_config(
    'request.jwt.claim.sub',
    'b0000000-0000-4000-8000-000000000001',
    true
);

SELECT set_config(
    'request.jwt.claims',
    '{"sub":"b0000000-0000-4000-8000-000000000001","role":"authenticated"}',
    true
);

-- Dos productos con costos y cantidades diferentes.
INSERT INTO public.products (
    id, business_id, name, cost_price, cost_status, sale_price
)
VALUES
(
    'b0000000-0000-4000-8000-000000000003',
    'b0000000-0000-4000-8000-000000000002',
    'Expense test product A', 38, 'documented', 60
),
(
    'b0000000-0000-4000-8000-000000000004',
    'b0000000-0000-4000-8000-000000000002',
    'Expense test product B', 114, 'documented', 160
);

INSERT INTO public.purchases (
    id,
    business_id,
    status,
    original_currency_code,
    exchange_rate,
    exchange_rate_date,
    shipping_cost_pen,
    other_costs_pen
)
VALUES (
    'b0000000-0000-4000-8000-000000000005',
    'b0000000-0000-4000-8000-000000000002',
    'draft',
    'USD',
    3.8,
    DATE '2026-11-26',
    0,
    0
);

INSERT INTO public.purchase_items (
    id,
    business_id,
    purchase_id,
    product_id,
    quantity,
    unit_cost,
    original_currency_code,
    original_unit_cost,
    exchange_rate,
    landed_unit_cost_pen,
    cost_status
)
VALUES
(
    'b0000000-0000-4000-8000-000000000006',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'b0000000-0000-4000-8000-000000000003',
    1, 10, 'USD', 10, 3.8, NULL, 'documented'
),
(
    'b0000000-0000-4000-8000-000000000007',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'b0000000-0000-4000-8000-000000000004',
    3, 30, 'USD', 30, 3.8, NULL, 'documented'
);

-- Cinco conceptos de gastos, todos expresados en PEN.
INSERT INTO public.purchase_expenses (
    id, business_id, purchase_id, expense_type, amount_pen
)
VALUES
(
    'b0000000-0000-4000-8000-000000000011',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'transport', 20
),
(
    'b0000000-0000-4000-8000-000000000012',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'insurance', 10
),
(
    'b0000000-0000-4000-8000-000000000013',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'customs', 5
),
(
    'b0000000-0000-4000-8000-000000000014',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'handling', 5
),
(
    'b0000000-0000-4000-8000-000000000015',
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005',
    'other', 10
);

SELECT throws_ok(
    $$INSERT INTO public.purchase_expenses
      (business_id, purchase_id, expense_type, amount_pen)
      VALUES (
        'b0000000-0000-4000-8000-000000000002',
        'b0000000-0000-4000-8000-000000000005',
        'invalid', 10
      )$$,
    '23514',
    NULL,
    'Rejects an unknown expense category'
);

SELECT throws_ok(
    $$INSERT INTO public.purchase_expenses
      (business_id, purchase_id, expense_type, amount_pen)
      VALUES (
        'b0000000-0000-4000-8000-000000000002',
        'b0000000-0000-4000-8000-000000000005',
        'other', 0
      )$$,
    '23514',
    NULL,
    'Rejects zero-value expenses'
);

SELECT is(
    (
        SELECT sum(amount_pen)
        FROM public.purchase_expenses
        WHERE purchase_id = 'b0000000-0000-4000-8000-000000000005'
          AND expense_type = 'transport'
    ),
    20::numeric,
    'Transport expenses total 20 PEN'
);

SELECT is(
    (
        SELECT sum(amount_pen)
        FROM public.purchase_expenses
        WHERE purchase_id = 'b0000000-0000-4000-8000-000000000005'
          AND expense_type IN ('insurance', 'customs', 'handling', 'other')
    ),
    30::numeric,
    'Non-transport acquisition expenses total 30 PEN'
);

-- Recepción: costo original USD convertido a PEN + gastos asignados.
SELECT public.receive_purchase(
    'b0000000-0000-4000-8000-000000000002',
    'b0000000-0000-4000-8000-000000000005'
);

SELECT is(
    (
        SELECT landed_unit_cost_pen
        FROM public.purchase_items
        WHERE id = 'b0000000-0000-4000-8000-000000000006'
    ),
    43.00::numeric,
    'Product A receives its proportional acquisition cost'
);

SELECT is(
    (
        SELECT landed_unit_cost_pen
        FROM public.purchase_items
        WHERE id = 'b0000000-0000-4000-8000-000000000007'
    ),
    129.00::numeric,
    'Product B receives its proportional acquisition cost'
);

SELECT is(
    (
        SELECT allocated_shipping_pen
        FROM public.purchases
        WHERE id = 'b0000000-0000-4000-8000-000000000005'
    ),
    20.00::numeric,
    'Allocated transport includes the new transport expense'
);

SELECT is(
    (
        SELECT allocated_other_costs_pen
        FROM public.purchases
        WHERE id = 'b0000000-0000-4000-8000-000000000005'
    ),
    30.00::numeric,
    'Allocated other costs include insurance, customs, handling and other'
);

SELECT is(
    (
        SELECT landed_total_pen
        FROM public.purchases
        WHERE id = 'b0000000-0000-4000-8000-000000000005'
    ),
    430.00::numeric,
    'Landed purchase total includes converted products and all expenses'
);

SELECT is(
    (
        SELECT status
        FROM public.purchases
        WHERE id = 'b0000000-0000-4000-8000-000000000005'
    ),
    'received',
    'Purchase is received after successful cost calculation'
);

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.stock_movements
        WHERE purchase_item_id IN (
            'b0000000-0000-4000-8000-000000000006',
            'b0000000-0000-4000-8000-000000000007'
        )
    ),
    2::integer,
    'Receipt creates exactly one stock movement per purchase item'
);

SELECT is(
    (
        SELECT sum(unit_cost)
        FROM public.stock_movements
        WHERE purchase_item_id IN (
            'b0000000-0000-4000-8000-000000000006',
            'b0000000-0000-4000-8000-000000000007'
        )
    ),
    172.00::numeric,
    'Stock movements preserve the calculated PEN unit costs'
);

SELECT throws_ok(
    $$INSERT INTO public.purchase_expenses
      (business_id, purchase_id, expense_type, amount_pen)
      VALUES (
        'b0000000-0000-4000-8000-000000000002',
        'b0000000-0000-4000-8000-000000000005',
        'other', 1
      )$$,
    'P0001',
    'Solo puedes modificar gastos de compras en borrador.',
    'Cannot insert expenses after receipt'
);

SELECT throws_ok(
    $$UPDATE public.purchase_expenses
      SET amount_pen = 25
      WHERE id = 'b0000000-0000-4000-8000-000000000011'$$,
    'P0001',
    'Solo puedes modificar gastos de compras en borrador.',
    'Cannot update expenses after receipt'
);

SELECT throws_ok(
    $$DELETE FROM public.purchase_expenses
      WHERE id = 'b0000000-0000-4000-8000-000000000011'$$,
    'P0001',
    'Solo puedes modificar gastos de compras en borrador.',
    'Cannot delete expenses after receipt'
);

SELECT * FROM finish();

ROLLBACK;
