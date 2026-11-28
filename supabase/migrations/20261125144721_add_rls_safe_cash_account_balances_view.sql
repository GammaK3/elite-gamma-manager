CREATE OR REPLACE VIEW public.cash_account_balances
WITH (security_invoker = true)
AS
SELECT
  ca.business_id,
  ca.id AS cash_account_id,
  ca.name AS cash_account_name,
  ca.currency_code,
  ca.is_active,
  COALESCE(
    SUM(
      CASE
        WHEN cm.direction = 'in' THEN cm.amount
        WHEN cm.direction = 'out' THEN -cm.amount
        ELSE 0
      END
    ),
    0
  )::numeric(14,2) AS balance,
  COUNT(cm.id)::bigint AS movement_count
FROM public.cash_accounts ca
LEFT JOIN public.cash_movements cm
  ON cm.business_id = ca.business_id
 AND cm.cash_account_id = ca.id
GROUP BY
  ca.business_id,
  ca.id,
  ca.name,
  ca.currency_code,
  ca.is_active;

REVOKE ALL ON TABLE public.cash_account_balances FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.cash_account_balances TO authenticated, service_role;;
