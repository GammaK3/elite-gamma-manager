BEGIN;

SELECT plan(26);

-- service_role must retain read access and have no other effective relation privileges.
SELECT ok(has_table_privilege('service_role', 'public.cash_account_balances', 'SELECT'), 'service_role can SELECT cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'INSERT'), 'service_role cannot INSERT into cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'UPDATE'), 'service_role cannot UPDATE cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'DELETE'), 'service_role cannot DELETE cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'TRUNCATE'), 'service_role cannot TRUNCATE cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'REFERENCES'), 'service_role cannot add REFERENCES on cash account balances');
SELECT ok(NOT has_table_privilege('service_role', 'public.cash_account_balances', 'TRIGGER'), 'service_role cannot create triggers on cash account balances');
SELECT is(
  (SELECT array_agg(a.privilege_type::text ORDER BY a.privilege_type)
   FROM pg_class c
   JOIN pg_namespace n ON n.oid = c.relnamespace
   CROSS JOIN LATERAL aclexplode(c.relacl) a
   WHERE n.nspname = 'public' AND c.relname = 'cash_account_balances'
     AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'service_role')),
  ARRAY['SELECT']::text[],
  'service_role has exactly SELECT in the direct ACL, with no extra relation privilege'
);
SELECT ok(
  NOT EXISTS (
    WITH RECURSIVE inherited_roles(role_oid, path) AS (
      SELECT r.oid, ARRAY[r.oid]::oid[] FROM pg_roles r WHERE r.rolname = 'service_role'
      UNION ALL
      SELECT parent.oid, inherited_roles.path || parent.oid
      FROM inherited_roles
      JOIN pg_auth_members m ON m.member = inherited_roles.role_oid
      JOIN pg_roles parent ON parent.oid = m.roleid
      WHERE NOT parent.oid = ANY(inherited_roles.path)
    )
    SELECT 1 FROM inherited_roles WHERE cardinality(path) > 1
  ),
  'service_role has no inherited role memberships that could add privileges'
);

-- anon and PUBLIC remain denied, and authenticated retains read-only access.
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'SELECT'), 'anon cannot SELECT cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'INSERT'), 'anon cannot INSERT into cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'UPDATE'), 'anon cannot UPDATE cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'DELETE'), 'anon cannot DELETE cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'TRUNCATE'), 'anon cannot TRUNCATE cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'REFERENCES'), 'anon cannot add REFERENCES on cash account balances');
SELECT ok(NOT has_table_privilege('anon', 'public.cash_account_balances', 'TRIGGER'), 'anon cannot create triggers on cash account balances');
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) a
    WHERE n.nspname = 'public' AND c.relname = 'cash_account_balances'
      AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'anon')
  ),
  'anon has no direct ACL entry on cash account balances'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) a
    WHERE n.nspname = 'public' AND c.relname = 'cash_account_balances' AND a.grantee = 0
  ),
  'PUBLIC has no ACL entry on cash account balances'
);

SELECT ok(has_table_privilege('authenticated', 'public.cash_account_balances', 'SELECT'), 'authenticated can SELECT cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'INSERT'), 'authenticated cannot INSERT into cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'UPDATE'), 'authenticated cannot UPDATE cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'DELETE'), 'authenticated cannot DELETE cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'TRUNCATE'), 'authenticated cannot TRUNCATE cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'REFERENCES'), 'authenticated cannot add REFERENCES on cash account balances');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cash_account_balances', 'TRIGGER'), 'authenticated cannot create triggers on cash account balances');
SELECT is(
  (SELECT array_agg(a.privilege_type::text ORDER BY a.privilege_type)
   FROM pg_class c
   JOIN pg_namespace n ON n.oid = c.relnamespace
   CROSS JOIN LATERAL aclexplode(c.relacl) a
   WHERE n.nspname = 'public' AND c.relname = 'cash_account_balances'
     AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'authenticated')),
  ARRAY['SELECT']::text[],
  'authenticated has exactly SELECT in the direct ACL'
);

SELECT * FROM finish();
ROLLBACK;
