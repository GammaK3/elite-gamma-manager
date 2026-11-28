BEGIN;

SELECT plan(69);

INSERT INTO auth.users (id, aud, role, email, encrypted_password, created_at, updated_at)
VALUES (
  'a0000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
  'fifo-test@example.test', '', pg_catalog.now(), pg_catalog.now()
);

INSERT INTO public.businesses (id, name, owner_id)
VALUES ('a0000000-0000-4000-8000-000000000002', 'FIFO test fixture', 'a0000000-0000-4000-8000-000000000001');

SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated"}', true);

INSERT INTO public.products (id, business_id, name, cost_price, cost_status, sale_price)
VALUES
  ('a0000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000002', 'FIFO layer test', 82.13, 'documented', 100),
  ('a0000000-0000-4000-8000-000000000004', 'a0000000-0000-4000-8000-000000000002', 'Pending cost test', 0, 'pending_review', 100),
  ('a0000000-0000-4000-8000-000000000005', 'a0000000-0000-4000-8000-000000000002', 'Count adjustment test', 10, 'verified', 20),
  ('a0000000-0000-4000-8000-000000000006', 'a0000000-0000-4000-8000-000000000002', 'Return chain propagation test', 0, 'pending_review', 100);
-- Independent draft sale for non-finite unit-price validation
INSERT INTO public.sales (
  id, business_id, status, payment_status, product_subtotal, total_amount
)
VALUES (
  'a0000000-0000-4000-8000-000000000801',
  'a0000000-0000-4000-8000-000000000002',
  'draft', 'pending', 0, 0
);

SELECT throws_ok(
  $$SELECT public.add_sale_item(
    'a0000000-0000-4000-8000-000000000002',
    'a0000000-0000-4000-8000-000000000801',
    'a0000000-0000-4000-8000-000000000003',
    1, 'NaN'::numeric
  )$$,
  'P0001',
  'El precio de venta debe ser mayor que cero.',
  'Sale RPC rejects NaN unit price'
);

SELECT throws_ok(
  $$SELECT public.add_sale_item(
    'a0000000-0000-4000-8000-000000000002',
    'a0000000-0000-4000-8000-000000000801',
    'a0000000-0000-4000-8000-000000000003',
    1, 'Infinity'::numeric
  )$$,
  'P0001',
  'El precio de venta debe ser mayor que cero.',
  'Sale RPC rejects positive infinity unit price'
);

INSERT INTO public.stock_movements (
  id, business_id, product_id, movement_type, quantity_delta, unit_cost, source_reference, created_at
)
VALUES
  ('a0000000-0000-4000-8000-000000000011', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000003', 'opening', 2, 82.13, 'fifo-test:opening-a', pg_catalog.now() - interval '1 day'),
  ('a0000000-0000-4000-8000-000000000012', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000004', 'opening', 1, 0, 'fifo-test:opening-b', pg_catalog.now() - interval '1 day'),
  ('a0000000-0000-4000-8000-000000000013', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000005', 'opening', 2, 10, 'fifo-test:opening-c', pg_catalog.now() - interval '1 day'),
  ('a0000000-0000-4000-8000-000000000014', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000006', 'opening', 3, 0, 'fifo-test:opening-return-chain', pg_catalog.now() - interval '1 day');

SELECT is(
  (SELECT l.cost_status FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000011'),
  'documented',
  'Opening layer preserves its documented cost status'
);
SELECT is(
  (SELECT l.unit_cost_pen FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000011'),
  82.13::numeric,
  'Opening layer preserves its source unit cost'
);

INSERT INTO public.purchases (id, business_id, original_currency_code, exchange_rate, shipping_cost_pen, other_costs_pen)
VALUES ('a0000000-0000-4000-8000-000000000101', 'a0000000-0000-4000-8000-000000000002', 'PEN', 1, 0, 0);

INSERT INTO public.purchases (id, business_id, original_currency_code, exchange_rate, shipping_cost_pen, other_costs_pen)
VALUES ('a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000002', 'PEN', 1, 0, 0);

SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 'NaN'::numeric, 'documented')$$,
  'P0001', null, 'Purchase RPC rejects NaN unit cost'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 'Infinity'::numeric, 'documented')$$,
  'P0001', null, 'Purchase RPC rejects positive infinity unit cost'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, '-Infinity'::numeric, 'documented')$$,
  'P0001', null, 'Purchase RPC rejects negative infinity unit cost'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 10, 'verified')$$,
  'P0001', U&'El estado del respaldo de costo no es v\00E1lido.', 'Purchase RPC requires verification through the audited review flow'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 10, NULL)$$,
  'P0001', U&'El estado del respaldo de costo no es v\00E1lido.', 'Purchase RPC rejects null cost evidence status'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 10, 'unreviewed')$$,
  'P0001', U&'El estado del respaldo de costo no es v\00E1lido.', 'Purchase RPC rejects invalid cost evidence status'
);
SELECT pg_catalog.set_config(
  'test.pending_purchase_item_id',
  public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, 10, 'pending_review')::text,
  true
);
SELECT is(
  (SELECT pi.id = pg_catalog.current_setting('test.pending_purchase_item_id')::uuid AND pi.cost_status = 'pending_review'
   FROM public.purchase_items pi
   WHERE pi.id = pg_catalog.current_setting('test.pending_purchase_item_id')::uuid),
  true,
  'Purchase RPC returns an ID for an inserted pending_review line'
);
SELECT pg_catalog.set_config(
  'test.documented_purchase_item_id',
  public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000004', 1, 10, 'documented')::text,
  true
);
SELECT is(
  (SELECT pi.id = pg_catalog.current_setting('test.documented_purchase_item_id')::uuid AND pi.cost_status = 'documented'
   FROM public.purchase_items pi
   WHERE pi.id = pg_catalog.current_setting('test.documented_purchase_item_id')::uuid),
  true,
  'Purchase RPC returns an ID for an inserted documented line'
);
SELECT throws_ok(
  $$SELECT public.add_purchase_item_with_cost_status('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000102', 'a0000000-0000-4000-8000-000000000003', 1, -0.01, 'documented')$$,
  'P0001', null, 'Purchase RPC rejects negative unit cost'
);

INSERT INTO public.purchase_items (
  id, business_id, purchase_id, product_id, quantity, unit_cost,
  original_currency_code, original_unit_cost, exchange_rate, landed_unit_cost_pen, cost_status
)
VALUES
  ('a0000000-0000-4000-8000-000000000111', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000101', 'a0000000-0000-4000-8000-000000000003', 3, 75, 'PEN', 75, 1, 75, 'documented'),
  ('a0000000-0000-4000-8000-000000000112', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000101', 'a0000000-0000-4000-8000-000000000004', 1, 50, 'PEN', 50, 1, 50, 'documented');

SELECT throws_ok(
  $$UPDATE public.purchase_items SET unit_cost = 'NaN'::numeric WHERE id = 'a0000000-0000-4000-8000-000000000111'$$,
  '23514', null, 'Database constraint rejects NaN unit cost'
);
SELECT throws_ok(
  $$UPDATE public.purchase_items SET original_unit_cost = 'NaN'::numeric WHERE id = 'a0000000-0000-4000-8000-000000000111'$$,
  '23514', null, 'Database constraint rejects NaN original unit cost'
);
SELECT throws_ok(
  $$UPDATE public.purchase_items SET landed_unit_cost_pen = 'NaN'::numeric WHERE id = 'a0000000-0000-4000-8000-000000000111'$$,
  '23514', null, 'Database constraint rejects NaN landed PEN cost'
);

SELECT public.receive_purchase('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000101');

SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.stock_movements sm WHERE sm.purchase_item_id = 'a0000000-0000-4000-8000-000000000111'),
  1,
  'Receiving a purchase creates exactly one stock movement'
);
SELECT is(
  (SELECT l.quantity_original FROM public.inventory_cost_layers l JOIN public.stock_movements sm ON sm.id = l.source_movement_id WHERE sm.purchase_item_id = 'a0000000-0000-4000-8000-000000000111'),
  3,
  'A received purchase creates one FIFO layer with the received quantity'
);
SELECT is(
  (SELECT opening.fifo_sequence < purchase.fifo_sequence
   FROM public.inventory_cost_layers opening
   JOIN public.inventory_cost_layers purchase
     ON purchase.source_movement_id = (
       SELECT sm.id FROM public.stock_movements sm
       WHERE sm.purchase_item_id = 'a0000000-0000-4000-8000-000000000111'
     )
   WHERE opening.source_movement_id = 'a0000000-0000-4000-8000-000000000011'),
  true,
  'Purchase layer receives a sequence after previously backfilled opening layers'
);

INSERT INTO public.cash_accounts (id, business_id, name, account_type, currency_code, is_active)
VALUES ('a0000000-0000-4000-8000-000000000201', 'a0000000-0000-4000-8000-000000000002', 'FIFO test cash', 'cash', 'PEN', true);

INSERT INTO public.sales (id, business_id, status, payment_status, product_subtotal, total_amount)
VALUES ('a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000002', 'pending_payment', 'pending', 300, 300);
INSERT INTO public.sale_items (
  id, business_id, sale_id, product_id, quantity, unit_price,
  unit_cost_snapshot, discount_amount, product_name_snapshot, cost_status_snapshot
)
VALUES ('a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000003', 3, 100, NULL, 0, 'FIFO layer test', 'pending_review');
SELECT throws_ok(
  $$SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'unpaid')$$,
  'P0001', null,
  'An unpaid sale cannot register a return'
);
INSERT INTO public.payments (id, business_id, sale_id, amount, payment_method)
VALUES ('a0000000-0000-4000-8000-000000000321', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 50, 'yape');

SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000321', 'a0000000-0000-4000-8000-000000000201');
SELECT is(
  (SELECT pg_catalog.sum(l.quantity_remaining)::integer FROM public.inventory_cost_layers l WHERE l.product_id = 'a0000000-0000-4000-8000-000000000003'),
  5,
  'A partial payment does not consume any FIFO layer'
);

INSERT INTO public.payments (id, business_id, sale_id, amount, payment_method)
VALUES ('a0000000-0000-4000-8000-000000000322', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 250, 'plin');
SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000322', 'a0000000-0000-4000-8000-000000000201');

SELECT is(
  (SELECT a.quantity FROM public.inventory_cost_allocations a JOIN public.inventory_cost_layers l ON l.id = a.inventory_cost_layer_id WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000311' AND l.source_movement_id = 'a0000000-0000-4000-8000-000000000011'),
  2,
  'FIFO consumes both units from the oldest opening layer first'
);
SELECT is(
  (SELECT pg_catalog.sum(a.quantity)::integer FROM public.inventory_cost_allocations a JOIN public.stock_movements sm ON sm.id = a.stock_movement_id WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000311' AND sm.movement_type = 'sale'),
  3,
  'The allocation ledger records all units consumed across multiple layers'
);
SELECT is(
  (SELECT cogs_pen FROM public.inventory_fifo_sale_costs WHERE sale_id = 'a0000000-0000-4000-8000-000000000301'),
  239.26::numeric,
  'Sale COGS equals two units at 82.13 and one unit at 75.00'
);
SELECT is(
  (SELECT si.unit_cost_snapshot FROM public.sale_items si WHERE si.id = 'a0000000-0000-4000-8000-000000000311'),
  79.75::numeric,
  'Sale item unit cost snapshot reflects the weighted FIFO allocation'
);
SELECT throws_ok(
  $$SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000322', 'a0000000-0000-4000-8000-000000000201')$$,
  'P0001',
  'Este pago ya fue procesado.',
  'Retrying a confirmed payment cannot duplicate FIFO consumption'
);

SELECT is(
  public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 2, 'r1') IS NOT NULL,
  true,
  'A paid sale can register a return through the secure RPC'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.inventory_cost_layers l JOIN public.stock_movements sm ON sm.id = l.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r1'),
  2,
  'A two-unit return is split and traced across both original FIFO layers'
);
SELECT is(
  (SELECT l.origin_sale_layer_id FROM public.inventory_cost_layers l JOIN public.stock_movements sm ON sm.id = l.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r1' ORDER BY l.fifo_sequence LIMIT 1),
  (SELECT a.inventory_cost_layer_id FROM public.inventory_cost_allocations a JOIN public.stock_movements sm ON sm.id = a.stock_movement_id JOIN public.inventory_cost_layers origin ON origin.id = a.inventory_cost_layer_id WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000311' AND sm.movement_type = 'sale' ORDER BY origin.fifo_sequence DESC LIMIT 1),
  'Reverse FIFO restores the latest consumed layer first'
);
SELECT is(
  (SELECT r.cogs_reduction_pen FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r1'),
  157.13::numeric,
  'Return COGS reduction exactly equals one unit at 75 and one at 82.13'
);
SELECT is(
  (SELECT r.returned_quantity FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r1'),
  2,
  'Split return layers are represented as one return movement in the COGS view'
);
SELECT is(
  public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'r2') IS NOT NULL,
  true,
  'A successive return can recover the remaining sold unit'
);
SELECT is(
  (SELECT r.cogs_reduction_pen FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r2'),
  82.13::numeric,
  'The next return preserves the exact cost of the remaining original layer'
);
SELECT is(
  public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'r2'),
  (SELECT sm.id FROM public.stock_movements sm WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000311:r2'),
  'Retrying a successful return reuses the same movement without duplication'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.stock_movements sm WHERE sm.movement_type = 'return' AND sm.source_reference LIKE 'sale-return:a0000000-0000-4000-8000-000000000311:%'),
  2,
  'Idempotent return retries create no extra movement'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.cash_movements cm WHERE cm.business_id = 'a0000000-0000-4000-8000-000000000002'),
  2,
  'Registering returns does not create cash income or expense movements'
);
SELECT throws_ok(
  $$SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'excess')$$,
  'P0001', null,
  'Returns cannot exceed the originally sold quantity'
);
SELECT throws_ok(
  $$SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'wrong-business')$$,
  'P0001', null,
  'A caller cannot register a return for a business they do not own'
);
INSERT INTO auth.users (id, aud, role, email, encrypted_password, created_at, updated_at)
VALUES ('a0000000-0000-4000-8000-000000000601', 'authenticated', 'authenticated', 'fifo-other@example.test', '', pg_catalog.now(), pg_catalog.now());
SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-000000000601', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-000000000601","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'wrong-user')$$,
  'P0001', null,
  'A different authenticated user cannot register the business return'
);
SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
SELECT pg_catalog.set_config('request.jwt.claim.sub', '', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{}', true);
SELECT throws_ok(
  $$SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000003', 1, 'no-session')$$,
  'P0001', null,
  'An unauthenticated request cannot register a return'
);
SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.inventory_cost_layers l WHERE l.product_id = 'a0000000-0000-4000-8000-000000000004' AND l.cost_status = 'pending_review'),
  1,
  'A pending opening layer remains pending after a documented purchase is received'
);
SELECT is(
  (SELECT b.valued_quantity FROM public.inventory_fifo_product_balances b WHERE b.product_id = 'a0000000-0000-4000-8000-000000000004'),
  1,
  'Only the documented purchase contributes to confirmed inventory valuation'
);

INSERT INTO public.sales (id, business_id, status, payment_status, product_subtotal, total_amount)
VALUES ('a0000000-0000-4000-8000-000000000401', 'a0000000-0000-4000-8000-000000000002', 'pending_payment', 'pending', 100, 100);
INSERT INTO public.sale_items (
  id, business_id, sale_id, product_id, quantity, unit_price,
  unit_cost_snapshot, discount_amount, product_name_snapshot, cost_status_snapshot
)
VALUES ('a0000000-0000-4000-8000-000000000411', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000401', 'a0000000-0000-4000-8000-000000000004', 1, 100, NULL, 0, 'Pending cost test', 'pending_review');
INSERT INTO public.payments (id, business_id, sale_id, amount, payment_method)
VALUES ('a0000000-0000-4000-8000-000000000421', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000401', 100, 'bank_transfer');
SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000421', 'a0000000-0000-4000-8000-000000000201');

SELECT is(
  (SELECT si.unit_cost_snapshot FROM public.sale_items si WHERE si.id = 'a0000000-0000-4000-8000-000000000411'),
  NULL::numeric,
  'A sale consuming a pending layer keeps its cost snapshot NULL'
);
SELECT is(
  (SELECT cogs_pen FROM public.inventory_fifo_sale_costs WHERE sale_id = 'a0000000-0000-4000-8000-000000000401'),
  NULL::numeric,
  'A pending layer cannot produce confirmed COGS'
);

SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000401', 'a0000000-0000-4000-8000-000000000411', 'a0000000-0000-4000-8000-000000000004', 1, 'pending-r1');
SELECT is(
  (SELECT r.cogs_reduction_pen FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000411:pending-r1'),
  NULL::numeric,
  'A return from a sale with unconfirmed cost has no confirmed COGS adjustment'
);
SELECT is(
  (SELECT r.cost_confirmed FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000411:pending-r1'),
  false,
  'A return linked to pending sale cost remains pending'
);

SELECT throws_ok(
  $$SELECT public.review_inventory_cost_layer('a0000000-0000-4000-8000-000000000002', (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000012'), -1, 'documented', 'Respaldo de prueba')$$,
  'P0001',
  'El costo confirmado debe ser un importe finito igual o mayor que cero.',
  'Cost review rejects negative unit costs'
);
SELECT throws_ok(
  $$SELECT public.review_inventory_cost_layer('a0000000-0000-4000-8000-000000000002', (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000012'), 50, 'documented', '   ')$$,
  'P0001',
  'La justificación de la revisión es obligatoria.',
  'Cost review requires a non-empty justification'
);

SELECT public.review_inventory_cost_layer(
  'a0000000-0000-4000-8000-000000000002',
  (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000012'),
  50,
  'documented',
  'Costo contrastado con el comprobante de apertura de prueba.'
);
SELECT is(
  (SELECT si.unit_cost_snapshot FROM public.sale_items si WHERE si.id = 'a0000000-0000-4000-8000-000000000411'),
  50.00::numeric,
  'Reviewing the pending source layer recalculates the sale item snapshot'
);
SELECT is(
  (SELECT cogs_pen FROM public.inventory_fifo_sale_costs WHERE sale_id = 'a0000000-0000-4000-8000-000000000401'),
  50.00::numeric,
  'Reviewing all units of a sale changes its COGS from pending to confirmed'
);
SELECT is(
  (SELECT l.cost_status FROM public.inventory_cost_layers l JOIN public.stock_movements sm ON sm.id = l.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000411:pending-r1'),
  'documented',
  'Reviewing a sale cost propagates the confirmed state to its return layer'
);
SELECT is(
  (SELECT r.cogs_reduction_pen FROM public.inventory_fifo_return_cogs r WHERE r.return_reference = 'sale-return:a0000000-0000-4000-8000-000000000411:pending-r1'),
  50.00::numeric,
  'A reviewed return layer becomes a confirmed COGS reduction'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.inventory_cost_layer_reviews r WHERE r.inventory_cost_layer_id = (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000012') AND r.reviewed_by = 'a0000000-0000-4000-8000-000000000001' AND r.justification <> ''),
  1,
  'Cost review records its actor and justification'
);

SELECT is(
  (SELECT l.quantity_original FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000014'),
  3,
  'Propagation scenario starts with three units in one pending layer'
);

INSERT INTO public.sales (id, business_id, status, payment_status, product_subtotal, total_amount)
VALUES ('a0000000-0000-4000-8000-000000000701', 'a0000000-0000-4000-8000-000000000002', 'pending_payment', 'pending', 100, 100);
INSERT INTO public.sale_items (
  id, business_id, sale_id, product_id, quantity, unit_price,
  unit_cost_snapshot, discount_amount, product_name_snapshot, cost_status_snapshot
)
VALUES ('a0000000-0000-4000-8000-000000000711', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000701', 'a0000000-0000-4000-8000-000000000006', 1, 100, NULL, 0, 'Return chain propagation test', 'pending_review');
INSERT INTO public.payments (id, business_id, sale_id, amount, payment_method)
VALUES ('a0000000-0000-4000-8000-000000000721', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000701', 100, 'yape');
SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000721', 'a0000000-0000-4000-8000-000000000201');
SELECT is(
  (SELECT pg_catalog.sum(a.quantity)::integer FROM public.inventory_cost_allocations a WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000711'),
  1,
  'First sale consumes one unit from the pending original layer'
);
SELECT public.register_sale_return('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000701', 'a0000000-0000-4000-8000-000000000711', 'a0000000-0000-4000-8000-000000000006', 1, 'propagation-chain-r1');
SELECT is(
  (SELECT d.origin_sale_layer_id FROM public.inventory_cost_layers d JOIN public.stock_movements sm ON sm.id = d.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000711:propagation-chain-r1'),
  (SELECT id FROM public.inventory_cost_layers WHERE source_movement_id = 'a0000000-0000-4000-8000-000000000014'),
  'Return layer directly references its original pending layer'
);

INSERT INTO public.sales (id, business_id, status, payment_status, product_subtotal, total_amount)
VALUES ('a0000000-0000-4000-8000-000000000702', 'a0000000-0000-4000-8000-000000000002', 'pending_payment', 'pending', 300, 300);
INSERT INTO public.sale_items (
  id, business_id, sale_id, product_id, quantity, unit_price,
  unit_cost_snapshot, discount_amount, product_name_snapshot, cost_status_snapshot
)
VALUES ('a0000000-0000-4000-8000-000000000712', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000702', 'a0000000-0000-4000-8000-000000000006', 3, 100, NULL, 0, 'Return chain propagation test', 'pending_review');
INSERT INTO public.payments (id, business_id, sale_id, amount, payment_method)
VALUES ('a0000000-0000-4000-8000-000000000722', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000702', 300, 'plin');
SELECT public.confirm_sale_payment('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000722', 'a0000000-0000-4000-8000-000000000201');
SELECT is(
  (SELECT pg_catalog.sum(a.quantity)::integer FROM public.inventory_cost_allocations a WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000712'),
  3,
  'Second sale consumes the two original units and the returned unit'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.inventory_cost_allocations a WHERE a.sale_item_id = 'a0000000-0000-4000-8000-000000000712'),
  2,
  'Second sale has distinct allocations for the original and derived layers'
);

SELECT public.review_inventory_cost_layer(
  'a0000000-0000-4000-8000-000000000002',
  (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000014'),
  40,
  'verified',
  'Review original layer for the return propagation scenario.'
);
SELECT is(
  (SELECT d.cost_status FROM public.inventory_cost_layers d JOIN public.stock_movements sm ON sm.id = d.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000711:propagation-chain-r1'),
  'verified',
  'Authorized audited review can verify a cost and propagates it to the derived return layer'
);
SELECT is(
  (SELECT count(*)::integer FROM public.inventory_cost_layer_reviews r WHERE r.inventory_cost_layer_id = (SELECT l.id FROM public.inventory_cost_layers l WHERE l.source_movement_id = 'a0000000-0000-4000-8000-000000000014') AND r.reviewed_by = 'a0000000-0000-4000-8000-000000000001' AND r.new_cost_status = 'verified' AND r.justification = 'Review original layer for the return propagation scenario.'),
  1::integer,
  'Authorized verified review records the reviewer and justification'
);
SELECT is(
  (SELECT d.unit_cost_pen FROM public.inventory_cost_layers d JOIN public.stock_movements sm ON sm.id = d.source_movement_id WHERE sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000711:propagation-chain-r1'),
  40.00::numeric,
  'Derived return layer inherits the exact reviewed unit cost'
);
SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM public.inventory_cost_allocations a WHERE a.sale_item_id IN ('a0000000-0000-4000-8000-000000000711', 'a0000000-0000-4000-8000-000000000712') AND a.cost_status = 'verified' AND a.unit_cost_pen = 40),
  3,
  'Allocations for both sales are updated after propagation completes'
);
SELECT is(
  (SELECT si.unit_cost_snapshot FROM public.sale_items si WHERE si.id = 'a0000000-0000-4000-8000-000000000711'),
  40.00::numeric,
  'First sale snapshot recalculates after derived costs are updated'
);
SELECT is(
  (SELECT si.unit_cost_snapshot FROM public.sale_items si WHERE si.id = 'a0000000-0000-4000-8000-000000000712'),
  40.00::numeric,
  'Second sale snapshot recalculates once using both updated layers'
);
SELECT is(
  (SELECT cogs_pen FROM public.inventory_fifo_sale_costs WHERE sale_id = 'a0000000-0000-4000-8000-000000000701'),
  40.00::numeric,
  'First sale COGS becomes confirmed'
);
SELECT is(
  (SELECT cogs_pen FROM public.inventory_fifo_sale_costs WHERE sale_id = 'a0000000-0000-4000-8000-000000000702'),
  120.00::numeric,
  'Second sale COGS becomes confirmed across original and return allocations'
);
SELECT is(
  (SELECT pg_catalog.count(*) = 1 AND pg_catalog.sum(sm.quantity_delta) = 1
   FROM public.stock_movements sm
   WHERE sm.business_id = 'a0000000-0000-4000-8000-000000000002'
     AND sm.movement_type = 'return'
     AND sm.source_reference = 'sale-return:a0000000-0000-4000-8000-000000000711:propagation-chain-r1'),
  true,
  'Propagation does not duplicate the return movement or its quantity'
);

INSERT INTO public.inventory_counts (id, business_id, status, count_date, created_by)
VALUES ('a0000000-0000-4000-8000-000000000501', 'a0000000-0000-4000-8000-000000000002', 'draft', pg_catalog.now(), 'a0000000-0000-4000-8000-000000000001');
INSERT INTO public.inventory_count_items (business_id, inventory_count_id, product_id, system_quantity, counted_quantity)
VALUES ('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000501', 'a0000000-0000-4000-8000-000000000005', 2, 3);
SELECT public.complete_inventory_count('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000501');

INSERT INTO public.inventory_counts (id, business_id, status, count_date, created_by)
VALUES ('a0000000-0000-4000-8000-000000000502', 'a0000000-0000-4000-8000-000000000002', 'draft', pg_catalog.now(), 'a0000000-0000-4000-8000-000000000001');
INSERT INTO public.inventory_count_items (business_id, inventory_count_id, product_id, system_quantity, counted_quantity)
VALUES ('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000502', 'a0000000-0000-4000-8000-000000000005', 3, 1);
SELECT public.complete_inventory_count('a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000502');

SELECT is(
  (SELECT b.pending_quantity FROM public.inventory_fifo_product_balances b WHERE b.product_id = 'a0000000-0000-4000-8000-000000000005'),
  1,
  'Positive count adjustment creates a pending layer and negative adjustment consumes FIFO'
);
SELECT is(
  (SELECT b.quantity_difference FROM public.inventory_fifo_product_balances b WHERE b.product_id = 'a0000000-0000-4000-8000-000000000005'),
  0,
  'FIFO layer quantities reconcile to stock movement quantities after count adjustments'
);

SELECT * FROM finish();
ROLLBACK;
