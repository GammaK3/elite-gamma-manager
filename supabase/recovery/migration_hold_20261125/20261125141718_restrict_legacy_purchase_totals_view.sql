-- purchase_totals exposes a legacy total calculation that no longer
-- matches the multi-currency landed-cost model. The application uses
-- purchase_financial_summary instead, so hide the legacy view from clients.
REVOKE SELECT ON TABLE public.purchase_totals FROM authenticated, anon;;
