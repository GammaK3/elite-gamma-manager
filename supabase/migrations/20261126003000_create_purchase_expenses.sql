-- Gastos de adquisición desglosados por concepto.
-- Todos los importes se registran en PEN.

CREATE TABLE public.purchase_expenses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL,
    purchase_id uuid NOT NULL,
    expense_type text NOT NULL,
    amount_pen numeric(14,2) NOT NULL,
    description text,
    created_at timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT purchase_expenses_type_check
        CHECK (expense_type IN (
            'transport',
            'insurance',
            'customs',
            'handling',
            'other'
        )),

    CONSTRAINT purchase_expenses_amount_check
        CHECK (
            amount_pen > 0
            AND amount_pen::text NOT IN ('NaN', 'Infinity', '-Infinity')
        ),

    CONSTRAINT purchase_expenses_purchase_fk
        FOREIGN KEY (business_id, purchase_id)
        REFERENCES public.purchases (business_id, id)
        ON DELETE CASCADE
);

CREATE INDEX purchase_expenses_purchase_idx
    ON public.purchase_expenses (business_id, purchase_id);

ALTER TABLE public.purchase_expenses ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.purchase_expenses FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE
    ON public.purchase_expenses TO authenticated;

CREATE POLICY purchase_expenses_owner_select
ON public.purchase_expenses
FOR SELECT TO authenticated
USING (
    (SELECT public.owns_business(business_id))
);

CREATE POLICY purchase_expenses_owner_insert
ON public.purchase_expenses
FOR INSERT TO authenticated
WITH CHECK (
    (SELECT public.owns_business(business_id))
    AND EXISTS (
        SELECT 1
        FROM public.purchases p
        WHERE p.business_id = purchase_expenses.business_id
          AND p.id = purchase_expenses.purchase_id
          AND p.status = 'draft'
    )
);

CREATE POLICY purchase_expenses_owner_update
ON public.purchase_expenses
FOR UPDATE TO authenticated
USING (
    (SELECT public.owns_business(business_id))
    AND EXISTS (
        SELECT 1
        FROM public.purchases p
        WHERE p.business_id = purchase_expenses.business_id
          AND p.id = purchase_expenses.purchase_id
          AND p.status = 'draft'
    )
)
WITH CHECK (
    (SELECT public.owns_business(business_id))
    AND EXISTS (
        SELECT 1
        FROM public.purchases p
        WHERE p.business_id = purchase_expenses.business_id
          AND p.id = purchase_expenses.purchase_id
          AND p.status = 'draft'
    )
);

CREATE POLICY purchase_expenses_owner_delete
ON public.purchase_expenses
FOR DELETE TO authenticated
USING (
    (SELECT public.owns_business(business_id))
    AND EXISTS (
        SELECT 1
        FROM public.purchases p
        WHERE p.business_id = purchase_expenses.business_id
          AND p.id = purchase_expenses.purchase_id
          AND p.status = 'draft'
    )
);

-- Serializa los cambios de gastos con la recepción de la compra.
-- Evita insertar o modificar gastos mientras se recibe la compra.
CREATE OR REPLACE FUNCTION public.guard_purchase_expense_draft()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_business_id uuid;
    v_purchase_id uuid;
    v_status text;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.business_id <> OLD.business_id
           OR NEW.purchase_id <> OLD.purchase_id THEN
            RAISE EXCEPTION 'No puedes cambiar la compra asociada a un gasto.';
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        v_business_id := OLD.business_id;
        v_purchase_id := OLD.purchase_id;
    ELSE
        v_business_id := NEW.business_id;
        v_purchase_id := NEW.purchase_id;
    END IF;

    IF auth.uid() IS NULL
       OR NOT public.owns_business(v_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT p.status
    INTO v_status
    FROM public.purchases p
    WHERE p.business_id = v_business_id
      AND p.id = v_purchase_id
    FOR UPDATE;

    IF NOT FOUND OR v_status <> 'draft' THEN
        RAISE EXCEPTION 'Solo puedes modificar gastos de compras en borrador.';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.guard_purchase_expense_draft() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER purchase_expenses_draft_guard
BEFORE INSERT OR UPDATE OR DELETE
ON public.purchase_expenses
FOR EACH ROW
EXECUTE FUNCTION public.guard_purchase_expense_draft();
