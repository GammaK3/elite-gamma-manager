-- Preserve product catalog cost provenance without changing the stored amount.
CREATE TABLE public.product_cost_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  product_id uuid NOT NULL,
  reviewed_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  reviewed_at timestamptz NOT NULL DEFAULT now(),
  previous_cost_price numeric NOT NULL,
  new_cost_price numeric NOT NULL,
  previous_cost_status text NOT NULL CHECK (previous_cost_status = 'pending_review'),
  new_cost_status text NOT NULL CHECK (new_cost_status = 'documented'),
  evidence_source text NOT NULL CHECK (length(btrim(evidence_source)) > 0),
  justification text NOT NULL CHECK (length(btrim(justification)) > 0),
  CONSTRAINT product_cost_reviews_business_product_fk
    FOREIGN KEY (business_id, product_id)
    REFERENCES public.products (business_id, id)
    ON DELETE RESTRICT,
  CONSTRAINT product_cost_reviews_amounts_check
    CHECK (
      previous_cost_price >= 0
      AND new_cost_price >= 0
      AND previous_cost_price::text NOT IN ('NaN', 'Infinity', '-Infinity')
      AND new_cost_price::text NOT IN ('NaN', 'Infinity', '-Infinity')
    ),
  CONSTRAINT product_cost_reviews_unchanged_amount_check
    CHECK (previous_cost_price = new_cost_price)
);

CREATE INDEX product_cost_reviews_business_product_reviewed_idx
  ON public.product_cost_reviews (business_id, product_id, reviewed_at DESC);

ALTER TABLE public.product_cost_reviews ENABLE ROW LEVEL SECURITY;

CREATE POLICY product_cost_reviews_owner_select
  ON public.product_cost_reviews
  FOR SELECT
  TO authenticated
  USING ((SELECT public.owns_business(business_id)));

REVOKE ALL ON TABLE public.product_cost_reviews FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.product_cost_reviews TO authenticated;

CREATE OR REPLACE FUNCTION public.guard_product_cost_review()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_review_id text;
BEGIN
  IF NEW.cost_price IS DISTINCT FROM OLD.cost_price THEN
    RAISE EXCEPTION 'El importe del costo de catálogo solo puede cambiar mediante un flujo de revisión auditada.';
  END IF;

  IF NEW.cost_status IS DISTINCT FROM OLD.cost_status THEN
    IF OLD.cost_status <> 'pending_review' OR NEW.cost_status <> 'documented' THEN
      RAISE EXCEPTION 'El estado del costo de catálogo solo puede pasar de pendiente a documentado mediante revisión auditada.';
    END IF;

    v_review_id := pg_catalog.current_setting('app.product_cost_review_id', true);
    IF v_review_id IS NULL OR NOT EXISTS (
      SELECT 1
      FROM public.product_cost_reviews r
      WHERE r.id::text = v_review_id
        AND r.business_id = OLD.business_id
        AND r.product_id = OLD.id
        AND r.reviewed_by = auth.uid()
        AND r.previous_cost_price = OLD.cost_price
        AND r.new_cost_price = NEW.cost_price
        AND r.previous_cost_status = OLD.cost_status
        AND r.new_cost_status = NEW.cost_status
    ) THEN
      RAISE EXCEPTION 'El cambio de estado requiere una revisión de costo de catálogo autorizada.';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.guard_product_cost_review() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER products_guard_cost_review
  BEFORE UPDATE OF cost_price, cost_status ON public.products
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_product_cost_review();

CREATE OR REPLACE FUNCTION public.review_product_catalog_cost(
  p_business_id uuid,
  p_product_id uuid,
  p_evidence_source text,
  p_justification text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_product public.products%rowtype;
  v_review_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.owns_business(p_business_id) THEN
    RAISE EXCEPTION 'No tienes acceso a este negocio.';
  END IF;
  IF p_evidence_source IS NULL OR pg_catalog.length(pg_catalog.btrim(p_evidence_source)) = 0 THEN
    RAISE EXCEPTION 'Indica la fuente del respaldo de costo.';
  END IF;
  IF p_justification IS NULL OR pg_catalog.length(pg_catalog.btrim(p_justification)) = 0 THEN
    RAISE EXCEPTION 'La justificación de la revisión es obligatoria.';
  END IF;

  SELECT p.* INTO v_product
  FROM public.products p
  WHERE p.business_id = p_business_id AND p.id = p_product_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró el producto en este negocio.';
  END IF;
  IF v_product.cost_status <> 'pending_review' THEN
    RAISE EXCEPTION 'Solo se pueden documentar costos de catálogo pendientes.';
  END IF;

  INSERT INTO public.product_cost_reviews (
    business_id, product_id, reviewed_by, previous_cost_price, new_cost_price,
    previous_cost_status, new_cost_status, evidence_source, justification
  ) VALUES (
    p_business_id, p_product_id, auth.uid(), v_product.cost_price, v_product.cost_price,
    v_product.cost_status, 'documented', pg_catalog.btrim(p_evidence_source),
    pg_catalog.btrim(p_justification)
  ) RETURNING id INTO v_review_id;

  PERFORM pg_catalog.set_config('app.product_cost_review_id', v_review_id::text, true);
  UPDATE public.products
  SET cost_status = 'documented', updated_at = pg_catalog.now()
  WHERE business_id = p_business_id AND id = p_product_id;
  PERFORM pg_catalog.set_config('app.product_cost_review_id', '', true);

  RETURN v_review_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.review_product_catalog_cost(uuid, uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.review_product_catalog_cost(uuid, uuid, text, text)
  TO authenticated;
