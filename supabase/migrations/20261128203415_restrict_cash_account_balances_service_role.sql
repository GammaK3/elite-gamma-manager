-- Remove the broad privilege restored by the recovery snapshot. The
-- service_role uses this view for reads only; no application call requires
-- mutation privileges on this view.
REVOKE ALL PRIVILEGES ON TABLE public.cash_account_balances FROM service_role;
GRANT SELECT ON TABLE public.cash_account_balances TO service_role;
