BEGIN;

SELECT plan(25);

INSERT INTO auth.users (id, aud, role, email, encrypted_password, created_at, updated_at)
VALUES
  ('a5000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'catalog-owner@example.test', '', now(), now()),
  ('a5000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'other-owner@example.test', '', now(), now());

INSERT INTO public.businesses (id, name, owner_id)
VALUES
  ('a5000000-0000-4000-8000-000000000011', 'Catalog owner business', 'a5000000-0000-4000-8000-000000000001'),
  ('a5000000-0000-4000-8000-000000000012', 'Other owner business', 'a5000000-0000-4000-8000-000000000002');

INSERT INTO public.products (id, business_id, name, cost_price, cost_status, sale_price)
VALUES
  ('a5000000-0000-4000-8000-000000000021', 'a5000000-0000-4000-8000-000000000011', 'Historical catalog cost test', 106.47, 'pending_review', 139),
  ('a5000000-0000-4000-8000-000000000022', 'a5000000-0000-4000-8000-000000000012', 'Other business catalog test', 50, 'pending_review', 70);

SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a5000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    '   ',
    'Source note'
  )$$,
  'P0001', 'Indica la fuente del respaldo de costo.',
  'Empty evidence source is rejected'
);

SELECT throws_ok(
  $$SELECT public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    'Excel de costos históricos',
    '   '
  )$$,
  'P0001', 'La justificación de la revisión es obligatoria.',
  'Empty justification is rejected'
);

SELECT pg_catalog.set_config(
  'test.product_cost_review_id',
  public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    'Excel de costos históricos',
    'Costo histórico documentado según Excel de costos provisto por el propietario; no se afirma la existencia de factura.'
  )::text,
  true
);

SELECT ok(
  pg_catalog.current_setting('test.product_cost_review_id') ~ '^[0-9a-f-]{36}$',
  'Authorized owner receives the audit event UUID'
);

SELECT is(
  (SELECT count(*)::integer FROM public.product_cost_reviews
   WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  1,
  'Audit event is persisted'
);

SELECT is(
  (SELECT cost_status FROM public.products WHERE id = 'a5000000-0000-4000-8000-000000000021'),
  'documented',
  'Product catalog status becomes documented'
);

SELECT is(
  (SELECT cost_price FROM public.products WHERE id = 'a5000000-0000-4000-8000-000000000021'),
  106.47::numeric,
  'Documenting provenance preserves the catalog amount'
);

SELECT is(
  (SELECT previous_cost_price FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  106.47::numeric,
  'Audit retains previous amount'
);

SELECT is(
  (SELECT new_cost_price FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  106.47::numeric,
  'Audit records the unchanged new amount'
);

SELECT is(
  (SELECT previous_cost_status FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'pending_review',
  'Audit retains previous status'
);

SELECT is(
  (SELECT new_cost_status FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'documented',
  'Audit records documented status, never verified'
);

SELECT is(
  (SELECT evidence_source FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'Excel de costos históricos',
  'Audit records the Excel evidence source'
);

SELECT is(
  (SELECT justification FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'Costo histórico documentado según Excel de costos provisto por el propietario; no se afirma la existencia de factura.',
  'Audit retains the justification without claiming an invoice'
);

SELECT is(
  (SELECT reviewed_by FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'a5000000-0000-4000-8000-000000000001'::uuid,
  'Audit records the authenticated owner'
);

SELECT ok(
  (SELECT reviewed_at IS NOT NULL FROM public.product_cost_reviews WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid),
  'Audit records a review timestamp'
);

SELECT is(
  (SELECT count(*)::integer FROM public.product_cost_reviews),
  1,
  'Owner can read this business audit event through RLS'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a5000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a5000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    'Excel', 'Unauthorized attempt'
  )$$,
  'P0001', 'No tienes acceso a este negocio.',
  'A user from another business cannot document this product'
);

SELECT is(
  (SELECT count(*)::integer FROM public.product_cost_reviews),
  0,
  'RLS hides the other business audit event'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', 'a5000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('request.jwt.claims', '{"sub":"a5000000-0000-4000-8000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000022',
    'Excel', 'Wrong business product'
  )$$,
  'P0001', 'No se encontró el producto en este negocio.',
  'A product from another business cannot be attached to the owner business'
);

SELECT throws_ok(
  $$SELECT public.review_product_catalog_cost(
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    'Excel', 'Duplicate attempt'
  )$$,
  'P0001', 'Solo se pueden documentar costos de catálogo pendientes.',
  'Documented products cannot create duplicate reviews'
);

SELECT is(
  (SELECT count(*)::integer FROM public.product_cost_reviews),
  1,
  'Rejected attempts do not duplicate the audit event'
);

SELECT throws_ok(
  $$UPDATE public.products SET cost_status = 'verified'
    WHERE id = 'a5000000-0000-4000-8000-000000000021'$$,
  CASE WHEN has_table_privilege('authenticated', 'public.products', 'UPDATE') THEN 'P0001' ELSE '42501' END,
  CASE WHEN has_table_privilege('authenticated', 'public.products', 'UPDATE') THEN 'El estado del costo de catálogo solo puede pasar de pendiente a documentado mediante revisión auditada.' ELSE NULL END,
  'Authenticated users cannot bypass the audited RPC or assign verified directly'
);

SELECT throws_ok(
  $$UPDATE public.products SET cost_price = 999
    WHERE id = 'a5000000-0000-4000-8000-000000000021'$$,
  CASE WHEN has_table_privilege('authenticated', 'public.products', 'UPDATE') THEN 'P0001' ELSE '42501' END,
  CASE WHEN has_table_privilege('authenticated', 'public.products', 'UPDATE') THEN 'El importe del costo de catálogo solo puede cambiar mediante un flujo de revisión auditada.' ELSE NULL END,
  'Authenticated users cannot change the catalog amount without an audited flow'
);

SELECT throws_ok(
  $$INSERT INTO public.product_cost_reviews (
    business_id, product_id, reviewed_by, previous_cost_price, new_cost_price,
    previous_cost_status, new_cost_status, evidence_source, justification
  ) VALUES (
    'a5000000-0000-4000-8000-000000000011',
    'a5000000-0000-4000-8000-000000000021',
    'a5000000-0000-4000-8000-000000000001', 106.47, 106.47,
    'pending_review', 'documented', 'Excel', 'Direct insert attempt'
  )$$,
  '42501', NULL,
  'Authenticated users cannot forge audit rows directly'
);

SELECT throws_ok(
  $$UPDATE public.product_cost_reviews
    SET justification = 'Forged audit change'
    WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid$$,
  '42501', NULL,
  'Authenticated users cannot alter audit history directly'
);

SELECT throws_ok(
  $$DELETE FROM public.product_cost_reviews
    WHERE id = pg_catalog.current_setting('test.product_cost_review_id')::uuid$$,
  '42501', NULL,
  'Authenticated users cannot delete audit history directly'
);

SELECT * FROM finish();

ROLLBACK;
