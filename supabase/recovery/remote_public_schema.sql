


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "public"."add_purchase_item"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_purchase public.purchases%rowtype;
    v_item_id uuid;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if p_quantity is null or p_quantity <= 0 then
        raise exception 'La cantidad debe ser mayor que cero.';
    end if;

    if p_original_unit_cost is null or p_original_unit_cost < 0 then
        raise exception 'El costo unitario original debe ser igual o mayor que cero.';
    end if;

    select * into v_purchase
    from public.purchases p
    where p.id = p_purchase_id
      and p.business_id = p_business_id
    for update;

    if not found then
        raise exception 'No se encontró la compra.';
    end if;

    if v_purchase.status <> 'draft' then
        raise exception 'Solo puedes agregar productos a compras en borrador.';
    end if;

    if not exists (
        select 1 from public.products p
        where p.id = p_product_id
          and p.business_id = p_business_id
          and p.is_active = true
    ) then
        raise exception 'El producto no existe, no pertenece al negocio o está archivado.';
    end if;

    insert into public.purchase_items (
        business_id,
        purchase_id,
        product_id,
        quantity,
        unit_cost,
        original_currency_code,
        original_unit_cost,
        exchange_rate,
        landed_unit_cost_pen
    ) values (
        p_business_id,
        p_purchase_id,
        p_product_id,
        p_quantity,
        p_original_unit_cost,
        v_purchase.original_currency_code,
        p_original_unit_cost,
        v_purchase.exchange_rate,
        null
    )
    returning id into v_item_id;

    return v_item_id;
end;
$$;


ALTER FUNCTION "public"."add_purchase_item"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."add_sale_item"("p_business_id" "uuid", "p_sale_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_unit_price" numeric) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_sale_status text;
    v_product public.products%rowtype;
    v_current_stock integer;
    v_already_in_sale integer;
    v_item_id uuid;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if p_quantity is null or p_quantity <= 0 then
        raise exception 'La cantidad debe ser mayor que cero.';
    end if;
    if p_unit_price is null or p_unit_price <= 0 then
        raise exception 'El precio de venta debe ser mayor que cero.';
    end if;

    select s.status into v_sale_status
    from public.sales s
    where s.id = p_sale_id and s.business_id = p_business_id
    for update;

    if not found then
        raise exception 'No se encontro la venta.';
    end if;
    if v_sale_status <> 'draft' then
        raise exception 'Solo puedes agregar productos a una venta en borrador.';
    end if;

    select * into v_product
    from public.products p
    where p.id = p_product_id
      and p.business_id = p_business_id
      and p.is_active = true
    for update;

    if not found then
        raise exception 'El producto no existe, esta archivado o no pertenece al negocio.';
    end if;

    if v_product.min_sale_price is not null
       and p_unit_price < v_product.min_sale_price then
        raise exception 'El precio esta por debajo del minimo interno del producto. Ajusta el precio antes de continuar.';
    end if;

    select coalesce(sum(sm.quantity_delta), 0)::integer
    into v_current_stock
    from public.stock_movements sm
    where sm.business_id = p_business_id
      and sm.product_id = p_product_id;

    select coalesce(sum(si.quantity), 0)::integer
    into v_already_in_sale
    from public.sale_items si
    where si.business_id = p_business_id
      and si.sale_id = p_sale_id
      and si.product_id = p_product_id;

    if v_current_stock < v_already_in_sale + p_quantity then
        raise exception 'Stock insuficiente. Disponible: %, ya agregado a esta venta: %.',
            v_current_stock, v_already_in_sale;
    end if;

    insert into public.sale_items (
        business_id, sale_id, product_id, quantity,
        unit_price, unit_cost_snapshot, discount_amount,
        product_name_snapshot, sku_snapshot,
        cost_status_snapshot, min_sale_price_snapshot
    ) values (
        p_business_id, p_sale_id, p_product_id, p_quantity,
        p_unit_price, coalesce(v_product.cost_price, 0), 0,
        v_product.name, v_product.sku,
        coalesce(v_product.cost_status, 'pending_review'),
        v_product.min_sale_price
    )
    returning id into v_item_id;

    -- Al modificar lineas se reinicia el descuento para evitar que
    -- permanezca una distribucion antigua sobre un nuevo subtotal.
    update public.sale_items
    set discount_amount = 0
    where business_id = p_business_id and sale_id = p_sale_id;

    update public.sales s
    set product_subtotal = coalesce((
            select sum(si.quantity * si.unit_price)
            from public.sale_items si
            where si.business_id = p_business_id and si.sale_id = p_sale_id
        ), 0),
        discount_amount = 0,
        total_amount = coalesce((
            select sum(si.quantity * si.unit_price)
            from public.sale_items si
            where si.business_id = p_business_id and si.sale_id = p_sale_id
        ), 0),
        updated_at = pg_catalog.now()
    where s.business_id = p_business_id and s.id = p_sale_id;

    return v_item_id;
end;
$$;


ALTER FUNCTION "public"."add_sale_item"("p_business_id" "uuid", "p_sale_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_unit_price" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancel_expense_record"("p_business_id" "uuid", "p_expense_id" "uuid", "p_reason" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_expense public.expenses%rowtype;
    v_reason text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select * into v_expense
    from public.expenses
    where business_id = p_business_id
      and id = p_expense_id
    for update;

    if not found then
        raise exception 'No se encontro el gasto.';
    end if;
    if v_expense.record_status <> 'recorded'
       or v_expense.payment_status <> 'pending_confirmation' then
        raise exception 'Solo se pueden cancelar gastos activos y pendientes de pago.';
    end if;

    v_reason := nullif(pg_catalog.btrim(coalesce(p_reason, '')), '');

    update public.expenses
    set record_status = 'cancelled',
        payment_status = 'cancelled',
        notes = concat_ws(E'\n', nullif(notes, ''),
            case when v_reason is not null then 'Cancelado: ' || v_reason else 'Cancelado desde Finanzas.' end)
    where business_id = p_business_id
      and id = p_expense_id;
end;
$$;


ALTER FUNCTION "public"."cancel_expense_record"("p_business_id" "uuid", "p_expense_id" "uuid", "p_reason" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null then
        raise exception 'Debes iniciar sesion.';
    end if;

    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    update public.inventory_counts
    set status = 'cancelled',
        completed_by = auth.uid(),
        completed_at = now()
    where business_id = p_business_id
      and id = p_count_id
      and status = 'draft';

    if not found then
        raise exception 'No se encontro un conteo en borrador para cancelar.';
    end if;
end;
$$;


ALTER FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") IS 'Cancela un conteo en borrador sin eliminar su historial.';



CREATE OR REPLACE FUNCTION "public"."cancel_purchase_draft"("p_business_id" "uuid", "p_purchase_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select status into v_status
    from public.purchases
    where id = p_purchase_id
      and business_id = p_business_id
    for update;

    if v_status is distinct from 'draft' then
        raise exception 'Solo puedes cancelar compras en borrador.';
    end if;

    update public.purchases
    set status = 'cancelled'
    where id = p_purchase_id
      and business_id = p_business_id;
end;
$$;


ALTER FUNCTION "public"."cancel_purchase_draft"("p_business_id" "uuid", "p_purchase_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancel_sale_draft"("p_business_id" "uuid", "p_sale_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
    v_confirmed numeric(14,2);
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select s.status into v_status
    from public.sales s
    where s.business_id = p_business_id and s.id = p_sale_id
    for update;
    if not found then raise exception 'No se encontro la venta.'; end if;
    if v_status not in ('draft', 'pending_payment') then
        raise exception 'Solo puedes cancelar un borrador o una venta pendiente de pago.';
    end if;

    select coalesce(sum(pm.amount), 0)::numeric(14,2)
    into v_confirmed
    from public.payments pm
    where pm.business_id = p_business_id
      and pm.sale_id = p_sale_id
      and pm.payment_status = 'confirmed';

    if v_confirmed > 0 then
        raise exception 'Esta venta tiene pagos confirmados. Se requiere el flujo de devolucion antes de cancelarla.';
    end if;

    update public.payments
    set payment_status = 'rejected'
    where business_id = p_business_id
      and sale_id = p_sale_id
      and payment_status = 'pending';

    update public.sales
    set status = 'cancelled', updated_at = pg_catalog.now()
    where business_id = p_business_id and id = p_sale_id;
end;
$$;


ALTER FUNCTION "public"."cancel_sale_draft"("p_business_id" "uuid", "p_sale_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_count public.inventory_counts%rowtype;
    v_item record;
    v_current_stock integer;
    v_delta integer;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Debes iniciar sesion.';
    END IF;

    IF NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT *
    INTO v_count
    FROM public.inventory_counts ic
    WHERE ic.business_id = p_business_id
      AND ic.id = p_count_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontro el conteo.';
    END IF;

    IF v_count.status <> 'draft' THEN
        RAISE EXCEPTION 'El conteo ya no esta en borrador.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.inventory_count_items i
        WHERE i.business_id = p_business_id
          AND i.inventory_count_id = p_count_id
    ) THEN
        RAISE EXCEPTION 'El conteo no tiene productos.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.inventory_count_items i
        WHERE i.business_id = p_business_id
          AND i.inventory_count_id = p_count_id
          AND i.counted_quantity IS NULL
    ) THEN
        RAISE EXCEPTION 'Debes registrar la cantidad fisica de todos los productos.';
    END IF;

    -- Bloquear productos en orden estable para reducir conflictos concurrentes.
    PERFORM p.id
    FROM public.products p
    JOIN public.inventory_count_items i
      ON i.business_id = p.business_id
     AND i.product_id = p.id
    WHERE i.business_id = p_business_id
      AND i.inventory_count_id = p_count_id
    ORDER BY p.id
    FOR UPDATE OF p;

    -- No aplicar diferencias sobre una fotografia desactualizada.
    IF EXISTS (
        SELECT 1
        FROM public.inventory_count_items i
        LEFT JOIN LATERAL (
            SELECT COALESCE(SUM(sm.quantity_delta), 0)::integer AS quantity
            FROM public.stock_movements sm
            WHERE sm.business_id = i.business_id
              AND sm.product_id = i.product_id
        ) current_stock ON true
        WHERE i.business_id = p_business_id
          AND i.inventory_count_id = p_count_id
          AND current_stock.quantity <> i.system_quantity
    ) THEN
        RAISE EXCEPTION 'El inventario cambio durante el conteo. Cancelalo e inicia uno nuevo.';
    END IF;

    FOR v_item IN
        SELECT
            i.id AS item_id,
            i.product_id,
            i.system_quantity,
            i.counted_quantity,
            i.notes
        FROM public.inventory_count_items i
        JOIN public.products p
          ON p.business_id = i.business_id
         AND p.id = i.product_id
        WHERE i.business_id = p_business_id
          AND i.inventory_count_id = p_count_id
        ORDER BY p.id
    LOOP
        v_delta := v_item.counted_quantity - v_item.system_quantity;

        IF v_delta <> 0 THEN
            INSERT INTO public.stock_movements (
                business_id,
                product_id,
                movement_type,
                quantity_delta,
                unit_cost,
                notes,
                created_by,
                source_reference,
                source_date
            )
            VALUES (
                p_business_id,
                v_item.product_id,
                'adjustment',
                v_delta,
                NULL,
                COALESCE(
                    NULLIF(pg_catalog.btrim(COALESCE(v_item.notes, '')), ''),
                    'Ajuste por conteo fisico; costo pendiente de valoracion'
                ),
                auth.uid(),
                'inventory-count:' || p_count_id::text || ':' || v_item.item_id::text,
                (pg_catalog.now() AT TIME ZONE 'America/Lima')::date
            );
        END IF;

        UPDATE public.products
        SET inventory_status = 'verified',
            last_counted_at = pg_catalog.now()
        WHERE business_id = p_business_id
          AND id = v_item.product_id;
    END LOOP;

    UPDATE public.inventory_counts
    SET status = 'completed',
        completed_by = auth.uid(),
        completed_at = pg_catalog.now()
    WHERE business_id = p_business_id
      AND id = p_count_id;
END;
$$;


ALTER FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") IS 'Completa un conteo fisico, valida que el stock no haya cambiado y genera movimientos de ajuste atomicos.';



CREATE OR REPLACE FUNCTION "public"."confirm_expense_payment"("p_business_id" "uuid", "p_expense_id" "uuid", "p_cash_account_id" "uuid", "p_payment_method" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_expense public.expenses%rowtype;
    v_movement_id uuid;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT *
    INTO v_expense
    FROM public.expenses
    WHERE id = p_expense_id
      AND business_id = p_business_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró el gasto.';
    END IF;

    IF v_expense.record_status <> 'recorded' THEN
        RAISE EXCEPTION 'El gasto no está activo.';
    END IF;

    IF v_expense.payment_status = 'confirmed' THEN
        RAISE EXCEPTION 'Este gasto ya tiene un pago confirmado.';
    END IF;

    IF v_expense.payment_status <> 'pending_confirmation' THEN
        RAISE EXCEPTION 'El gasto no está pendiente de pago.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.cash_accounts
        WHERE id = p_cash_account_id
          AND business_id = p_business_id
          AND is_active = true
          AND currency_code = 'PEN'
    ) THEN
        RAISE EXCEPTION
            'Selecciona una cuenta activa en PEN.';
    END IF;

    IF p_payment_method IS NULL
       OR p_payment_method NOT IN (
           'yape', 'plin', 'bank_transfer', 'cash', 'other'
       ) THEN
        RAISE EXCEPTION 'Método de pago no válido.';
    END IF;

    INSERT INTO public.cash_movements (
        business_id,
        cash_account_id,
        movement_type,
        direction,
        amount,
        effective_at,
        payment_method,
        external_reference,
        notes,
        created_by
    )
    VALUES (
        p_business_id,
        p_cash_account_id,
        'expense_payment',
        'out',
        v_expense.amount,
        pg_catalog.now(),
        p_payment_method,
        'expense-payment:' || v_expense.id::text,
        'Pago confirmado: ' || v_expense.description,
        auth.uid()
    )
    RETURNING id INTO v_movement_id;

    UPDATE public.expenses
    SET payment_status = 'confirmed',
        payment_method = p_payment_method,
        paid_at = pg_catalog.now()
    WHERE id = v_expense.id
      AND business_id = p_business_id;

    RETURN v_movement_id;
END;
$$;


ALTER FUNCTION "public"."confirm_expense_payment"("p_business_id" "uuid", "p_expense_id" "uuid", "p_cash_account_id" "uuid", "p_payment_method" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_sale_id uuid;
    v_delivery_status text;
    v_sale_status text;
    v_payment_status text;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT
        d.sale_id,
        d.delivery_status,
        s.status,
        s.payment_status
    INTO
        v_sale_id,
        v_delivery_status,
        v_sale_status,
        v_payment_status
    FROM public.deliveries d
    JOIN public.sales s
      ON s.business_id = d.business_id
     AND s.id = d.sale_id
    WHERE d.business_id = p_business_id
      AND d.id = p_delivery_id
    FOR UPDATE OF d, s;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró la entrega.';
    END IF;

    IF v_payment_status <> 'confirmed' THEN
        RAISE EXCEPTION
            'La venta no tiene el pago completo confirmado.';
    END IF;

    IF v_delivery_status NOT IN ('picked_up', 'in_transit')
       OR v_sale_status <> 'shipped' THEN
        RAISE EXCEPTION
            'Solo puedes confirmar una entrega que salió con el conductor.';
    END IF;

    UPDATE public.deliveries
    SET delivery_status = 'delivered',
        confirmation_code_received_at = pg_catalog.now(),
        delivered_at = pg_catalog.now()
    WHERE business_id = p_business_id
      AND id = p_delivery_id;

    UPDATE public.sales
    SET status = 'delivered',
        updated_at = pg_catalog.now()
    WHERE business_id = p_business_id
      AND id = v_sale_id;
END;
$$;


ALTER FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") IS 'Confirma que el destinatario comunico el codigo de entrega inDrive. No guarda el codigo, solo la fecha/hora de confirmacion.';



CREATE OR REPLACE FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_payment public.payments%rowtype;
    v_sale public.sales%rowtype;
    v_confirmed_before numeric(14,2);
    v_confirmed_after numeric(14,2);
    v_stock integer;
    v_needed integer;
    r record;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select * into v_payment
    from public.payments pm
    where pm.business_id = p_business_id and pm.id = p_payment_id
    for update;
    if not found then raise exception 'No se encontro el registro de pago.'; end if;
    if v_payment.payment_status <> 'pending' then raise exception 'Este pago ya fue procesado.'; end if;

    select * into v_sale
    from public.sales s
    where s.business_id = p_business_id and s.id = v_payment.sale_id
    for update;
    if not found then raise exception 'No se encontro la venta del pago.'; end if;
    if v_sale.status <> 'pending_payment' then raise exception 'La venta no esta pendiente de pago.'; end if;

    if not exists (
        select 1 from public.cash_accounts ca
        where ca.business_id = p_business_id
          and ca.id = p_cash_account_id
          and ca.is_active = true
          and ca.currency_code = 'PEN'
    ) then
        raise exception 'Selecciona una cuenta de caja activa en PEN.';
    end if;

    select coalesce(sum(pm.amount), 0)::numeric(14,2)
    into v_confirmed_before
    from public.payments pm
    where pm.business_id = p_business_id
      and pm.sale_id = v_sale.id
      and pm.payment_status = 'confirmed';

    v_confirmed_after := v_confirmed_before + v_payment.amount;
    if v_confirmed_after > v_sale.total_amount then
        raise exception 'La confirmacion superaria el total de la venta.';
    end if;

    -- Antes de completar el pago, bloquear productos y validar stock.
    if v_confirmed_after >= v_sale.total_amount then
        perform p.id
        from public.products p
        join (
            select si.product_id
            from public.sale_items si
            where si.business_id = p_business_id and si.sale_id = v_sale.id
            group by si.product_id
        ) x on x.product_id = p.id
        where p.business_id = p_business_id
        order by p.id
        for update of p;

        for r in
            select si.product_id, sum(si.quantity)::integer as quantity_needed
            from public.sale_items si
            where si.business_id = p_business_id and si.sale_id = v_sale.id
            group by si.product_id
            order by si.product_id
        loop
            select coalesce(sum(sm.quantity_delta), 0)::integer
            into v_stock
            from public.stock_movements sm
            where sm.business_id = p_business_id
              and sm.product_id = r.product_id;

            v_needed := r.quantity_needed;
            if v_stock < v_needed then
                raise exception 'Stock insuficiente para completar la venta. Producto: %, disponible: %, requerido: %.',
                    r.product_id, v_stock, v_needed;
            end if;
        end loop;
    end if;

    update public.payments
    set payment_status = 'confirmed',
        received_at = pg_catalog.now(),
        verified_by = auth.uid(),
        cash_account_id = p_cash_account_id
    where business_id = p_business_id and id = p_payment_id;

    insert into public.cash_movements (
        business_id, cash_account_id, movement_type, direction,
        amount, effective_at, payment_method, external_reference,
        notes, created_by
    ) values (
        p_business_id, p_cash_account_id, 'sale_receipt', 'in',
        v_payment.amount, pg_catalog.now(), v_payment.payment_method,
        'sale-payment:' || p_payment_id::text,
        'Pago de venta ' || coalesce(v_sale.sale_number, v_sale.id::text) || ' verificado personalmente.',
        auth.uid()
    )
    on conflict do nothing;

    if v_confirmed_after >= v_sale.total_amount then
        insert into public.stock_movements (
            business_id, product_id, movement_type, quantity_delta,
            unit_cost, notes, created_by, source_reference, source_date
        )
        select
            si.business_id,
            si.product_id,
            'sale',
            -si.quantity,
            si.unit_cost_snapshot,
            'Salida por venta ' || coalesce(v_sale.sale_number, v_sale.id::text) || ' pagada al 100%.',
            auth.uid(),
            'sale:' || v_sale.id::text || ':item:' || si.id::text,
            (pg_catalog.now() at time zone 'America/Lima')::date
        from public.sale_items si
        where si.business_id = p_business_id and si.sale_id = v_sale.id
        on conflict do nothing;

        update public.sales
        set status = 'paid',
            payment_status = 'confirmed',
            payment_confirmed_at = pg_catalog.now(),
            updated_at = pg_catalog.now()
        where business_id = p_business_id and id = v_sale.id;
    else
        update public.sales
        set payment_status = 'pending',
            updated_at = pg_catalog.now()
        where business_id = p_business_id and id = v_sale.id;
    end if;
end;
$$;


ALTER FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") IS 'Verifica manualmente el pago, crea el ingreso de caja y, solo al completar el 100%, registra la salida de stock en una transaccion atomica.';



CREATE OR REPLACE FUNCTION "public"."create_expense_record"("p_business_id" "uuid", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_expense_date" "date", "p_due_date" "date", "p_notes" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_expense_id uuid;
    v_description text;
    v_category text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    v_description := pg_catalog.btrim(coalesce(p_description, ''));
    v_category := pg_catalog.btrim(coalesce(p_category, ''));

    if v_description = '' then
        raise exception 'Escribe una descripcion para el gasto.';
    end if;
    if v_category = '' then
        raise exception 'Selecciona una categoria para el gasto.';
    end if;
    if p_amount is null or p_amount <= 0 or p_amount > 100000000 then
        raise exception 'El importe del gasto debe ser mayor que cero.';
    end if;
    if p_expense_date is null then
        raise exception 'Indica la fecha del gasto.';
    end if;
    if p_due_date is not null and p_due_date < p_expense_date then
        raise exception 'La fecha de vencimiento no puede ser anterior a la fecha del gasto.';
    end if;

    insert into public.expenses (
        business_id, description, category, amount,
        expense_date, due_date, record_status, payment_status, notes
    ) values (
        p_business_id, v_description, v_category, round(p_amount, 2),
        p_expense_date, p_due_date, 'recorded', 'pending_confirmation',
        nullif(pg_catalog.btrim(coalesce(p_notes, '')), '')
    )
    returning id into v_expense_id;

    return v_expense_id;
end;
$$;


ALTER FUNCTION "public"."create_expense_record"("p_business_id" "uuid", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_expense_date" "date", "p_due_date" "date", "p_notes" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text" DEFAULT NULL::"text", "p_model_name" "text" DEFAULT NULL::"text", "p_color" "text" DEFAULT NULL::"text", "p_description" "text" DEFAULT NULL::"text", "p_brand_id" "uuid" DEFAULT NULL::"uuid", "p_category_id" "uuid" DEFAULT NULL::"uuid", "p_manufacturer_sku" "text" DEFAULT NULL::"text", "p_cost_price" numeric DEFAULT 0, "p_sale_price" numeric DEFAULT 0, "p_offer_price" numeric DEFAULT NULL::numeric, "p_min_sale_price" numeric DEFAULT NULL::numeric, "p_minimum_stock" integer DEFAULT 0, "p_condition_status" "text" DEFAULT 'unknown'::"text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_product_id uuid;
    v_sku text;
begin
    if auth.uid() is null then
        raise exception 'Debes iniciar sesion.';
    end if;

    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if p_name is null or pg_catalog.length(pg_catalog.btrim(p_name)) = 0 then
        raise exception 'El nombre del producto es obligatorio.';
    end if;

    v_sku := nullif(pg_catalog.btrim(coalesce(p_sku, '')), '');

    if p_cost_price is null or p_cost_price < 0
       or p_sale_price is null or p_sale_price < 0 then
        raise exception 'El costo y el precio publicado deben ser numeros iguales o mayores que cero.';
    end if;

    if p_offer_price is not null and p_offer_price < 0 then
        raise exception 'El precio objetivo no puede ser negativo.';
    end if;

    if p_min_sale_price is not null and p_min_sale_price < 0 then
        raise exception 'El precio minimo interno no puede ser negativo.';
    end if;

    if p_minimum_stock is null or p_minimum_stock < 0 then
        raise exception 'El stock minimo no puede ser negativo.';
    end if;

    if p_condition_status not in ('sealed', 'open_box_unused', 'used', 'unknown') then
        raise exception 'Estado del producto no valido.';
    end if;

    if p_brand_id is not null and not exists (
        select 1
        from public.brands b
        where b.id = p_brand_id
          and b.business_id = p_business_id
    ) then
        raise exception 'La marca no pertenece a ELITE GAMMA.';
    end if;

    if p_category_id is not null and not exists (
        select 1
        from public.categories c
        where c.id = p_category_id
          and c.business_id = p_business_id
    ) then
        raise exception 'La categoria no pertenece a ELITE GAMMA.';
    end if;

    insert into public.products (
        business_id,
        sku,
        name,
        model_name,
        color,
        description,
        manufacturer_sku,
        technical_specs,
        brand_id,
        category_id,
        cost_price,
        sale_price,
        offer_price,
        min_sale_price,
        minimum_stock,
        condition_status,
        inventory_status,
        cost_status,
        is_active
    )
    values (
        p_business_id,
        v_sku,
        pg_catalog.btrim(p_name),
        nullif(pg_catalog.btrim(coalesce(p_model_name, '')), ''),
        nullif(pg_catalog.btrim(coalesce(p_color, '')), ''),
        nullif(pg_catalog.btrim(coalesce(p_description, '')), ''),
        nullif(pg_catalog.btrim(coalesce(p_manufacturer_sku, '')), ''),
        '{}'::jsonb,
        p_brand_id,
        p_category_id,
        p_cost_price,
        p_sale_price,
        p_offer_price,
        p_min_sale_price,
        p_minimum_stock,
        p_condition_status,
        'pending_count',
        'pending_review',
        true
    )
    returning id into v_product_id;

    return v_product_id;
end;
$$;


ALTER FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_model_name" "text", "p_color" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_manufacturer_sku" "text", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_condition_status" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_model_name" "text", "p_color" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_manufacturer_sku" "text", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_condition_status" "text") IS 'Crea un producto para el negocio propietario autenticado. No crea ni modifica existencias; el inventario se gestiona mediante movimientos y conteos.';



CREATE OR REPLACE FUNCTION "public"."create_product_with_stock"("p_business_id" "uuid", "p_name" "text", "p_sku" "text" DEFAULT NULL::"text", "p_description" "text" DEFAULT NULL::"text", "p_brand_id" "uuid" DEFAULT NULL::"uuid", "p_category_id" "uuid" DEFAULT NULL::"uuid", "p_cost_price" numeric DEFAULT 0, "p_sale_price" numeric DEFAULT 0, "p_offer_price" numeric DEFAULT NULL::numeric, "p_min_sale_price" numeric DEFAULT NULL::numeric, "p_minimum_stock" integer DEFAULT 0, "p_initial_stock" integer DEFAULT 0) RETURNS "uuid"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$

declare
    new_product_id uuid;

begin

    -- Verificar sesión
    if auth.uid() is null then
        raise exception 'Debes iniciar sesión.';
    end if;

    -- Verificar propiedad del negocio
    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    -- Validaciones
    if p_name is null or pg_catalog.length(pg_catalog.btrim(p_name)) = 0 then
        raise exception 'El nombre del producto es obligatorio.';
    end if;

    if p_cost_price is null or p_sale_price is null
       or p_cost_price < 0 or p_sale_price < 0 then
        raise exception 'Los precios no pueden ser negativos ni nulos.';
    end if;

    if p_offer_price < 0 or p_min_sale_price < 0 then
        raise exception 'Los precios adicionales no pueden ser negativos.';
    end if;

    if p_minimum_stock < 0 or p_initial_stock < 0 then
        raise exception 'Las cantidades no pueden ser negativas.';
    end if;

    -- Crear producto
    insert into public.products (
        business_id,
        name,
        sku,
        description,
        brand_id,
        category_id,
        cost_price,
        sale_price,
        offer_price,
        min_sale_price,
        minimum_stock
    )
    values (
        p_business_id,
        pg_catalog.btrim(p_name),
        nullif(pg_catalog.btrim(coalesce(p_sku, '')), ''),
        p_description,
        p_brand_id,
        p_category_id,
        p_cost_price,
        p_sale_price,
        p_offer_price,
        p_min_sale_price,
        p_minimum_stock
    )
    returning id into new_product_id;

    -- Registrar stock inicial
    if p_initial_stock > 0 then

        insert into public.stock_movements (
            business_id,
            product_id,
            movement_type,
            quantity_delta,
            unit_cost,
            notes
        )
        values (
            p_business_id,
            new_product_id,
            'opening',
            p_initial_stock,
            p_cost_price,
            'Stock inicial del producto'
        );

    end if;

    return new_product_id;

end;

$$;


ALTER FUNCTION "public"."create_product_with_stock"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_initial_stock" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_purchase_id uuid;
    v_currency text;
    v_rate numeric;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    v_currency := pg_catalog.upper(pg_catalog.btrim(coalesce(p_original_currency_code, '')));
    v_rate := p_exchange_rate;

    if pg_catalog.length(v_currency) <> 3 then
        raise exception 'Indica una moneda valida de tres letras, por ejemplo PEN o USD.';
    end if;

    if v_rate is null or v_rate <= 0 then
        raise exception 'El tipo de cambio debe ser mayor que cero.';
    end if;

    if v_currency = 'PEN' and v_rate <> 1 then
        raise exception 'Para compras en PEN, el tipo de cambio debe ser 1.';
    end if;

    if v_currency <> 'PEN' and p_exchange_rate_date is null then
        raise exception 'Indica la fecha del tipo de cambio para compras en moneda extranjera.';
    end if;

    if coalesce(p_shipping_cost, 0) < 0 or coalesce(p_other_costs, 0) < 0 then
        raise exception 'Los gastos de transporte y otros costos no pueden ser negativos.';
    end if;

    if p_supplier_id is not null and not exists (
        select 1
        from public.suppliers s
        where s.id = p_supplier_id
          and s.business_id = p_business_id
          and s.is_active = true
    ) then
        raise exception 'El proveedor no existe, no pertenece al negocio o está archivado.';
    end if;

    insert into public.purchases (
        business_id,
        supplier_id,
        document_number,
        status,
        purchase_date,
        original_currency_code,
        exchange_rate,
        exchange_rate_date,
        shipping_cost,
        shipping_cost_pen,
        other_costs,
        other_costs_pen,
        notes,
        created_by
    ) values (
        p_business_id,
        p_supplier_id,
        nullif(pg_catalog.btrim(coalesce(p_document_number, '')), ''),
        'draft',
        coalesce(p_purchase_date, current_date),
        v_currency,
        v_rate,
        coalesce(p_exchange_rate_date, coalesce(p_purchase_date, current_date)),
        0,
        coalesce(p_shipping_cost, 0),
        0,
        coalesce(p_other_costs, 0),
        nullif(pg_catalog.btrim(coalesce(p_notes, '')), ''),
        auth.uid()
    )
    returning id into v_purchase_id;

    return v_purchase_id;
end;
$$;


ALTER FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") IS 'Crea un borrador. Los productos usan la moneda original de la factura; p_shipping_cost y p_other_costs siempre se interpretan en PEN.';



CREATE OR REPLACE FUNCTION "public"."create_recurring_expense_schedule"("p_business_id" "uuid", "p_schedule_code" "text", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_frequency_months" integer, "p_start_date" "date") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_schedule_id uuid;
    v_code text;
    v_description text;
    v_category text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    v_description := pg_catalog.btrim(coalesce(p_description, ''));
    v_category := pg_catalog.btrim(coalesce(p_category, ''));
    v_code := coalesce(
        nullif(pg_catalog.btrim(coalesce(p_schedule_code, '')), ''),
        're-' || gen_random_uuid()::text
    );

    if v_description = '' or v_category = '' then
        raise exception 'Completa la descripcion y categoria de la obligacion.';
    end if;
    if p_amount is null or p_amount <= 0 or p_amount > 100000000 then
        raise exception 'El importe recurrente debe ser mayor que cero.';
    end if;
    if p_frequency_months is null or p_frequency_months < 1 or p_frequency_months > 12 then
        raise exception 'La frecuencia debe estar entre 1 y 12 meses.';
    end if;
    if p_start_date is null then
        raise exception 'Indica la fecha de inicio.';
    end if;

    insert into public.recurring_expense_schedules (
        business_id, schedule_code, description, category,
        amount, currency_code, frequency_months,
        start_date, next_due_date, is_active
    ) values (
        p_business_id, v_code, v_description, v_category,
        round(p_amount, 2), 'PEN', p_frequency_months,
        p_start_date, p_start_date, true
    )
    returning id into v_schedule_id;

    return v_schedule_id;
end;
$$;


ALTER FUNCTION "public"."create_recurring_expense_schedule"("p_business_id" "uuid", "p_schedule_code" "text", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_frequency_months" integer, "p_start_date" "date") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_sale_draft"("p_business_id" "uuid", "p_customer_id" "uuid", "p_channel" "text", "p_notes" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_sale_id uuid;
    v_period text;
    v_next_number bigint;
    v_sale_number text;
    v_channel text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if p_customer_id is not null and not exists (
        select 1 from public.customers c
        where c.id = p_customer_id and c.business_id = p_business_id
    ) then
        raise exception 'El cliente no pertenece a ELITE GAMMA.';
    end if;

    v_channel := pg_catalog.lower(pg_catalog.btrim(coalesce(p_channel, 'facebook_marketplace')));
    if v_channel not in ('facebook_marketplace', 'whatsapp', 'instagram', 'other') then
        raise exception 'Canal de venta no valido.';
    end if;

    v_period := pg_catalog.to_char(
        pg_catalog.now() at time zone 'America/Lima',
        'YYYYMM'
    );

    insert into public.sale_number_counters (business_id, period_key, last_number)
    values (p_business_id, v_period, 1)
    on conflict (business_id, period_key)
    do update set last_number = public.sale_number_counters.last_number + 1
    returning last_number into v_next_number;

    v_sale_number := 'EG-' || v_period || '-' || pg_catalog.lpad(v_next_number::text, 4, '0');

    insert into public.sales (
        business_id, customer_id, sale_number, channel, status,
        payment_status, product_subtotal, discount_amount, total_amount,
        notes, created_by
    ) values (
        p_business_id, p_customer_id, v_sale_number, v_channel, 'draft',
        'pending', 0, 0, 0,
        nullif(pg_catalog.btrim(coalesce(p_notes, '')), ''), auth.uid()
    )
    returning id into v_sale_id;

    return v_sale_id;
end;
$$;


ALTER FUNCTION "public"."create_sale_draft"("p_business_id" "uuid", "p_customer_id" "uuid", "p_channel" "text", "p_notes" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_product public.products%rowtype;
    v_has_history boolean;
begin
    if auth.uid() is null then
        raise exception 'Debes iniciar sesion.';
    end if;

    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select p.*
    into v_product
    from public.products p
    where p.business_id = p_business_id
      and p.id = p_product_id
    for update;

    if not found then
        raise exception 'El producto no existe o no pertenece a este negocio.';
    end if;

    if not v_product.is_active then
        return 'already_archived';
    end if;

    select
        exists (
            select 1 from public.stock_movements sm
            where sm.business_id = p_business_id
              and sm.product_id = p_product_id
        )
        or exists (
            select 1 from public.purchase_items pi
            where pi.business_id = p_business_id
              and pi.product_id = p_product_id
        )
        or exists (
            select 1 from public.sale_items si
            where si.business_id = p_business_id
              and si.product_id = p_product_id
        )
        or exists (
            select 1 from public.inventory_count_items ici
            where ici.business_id = p_business_id
              and ici.product_id = p_product_id
        )
        or exists (
            select 1 from public.inventory_discrepancies d
            where d.business_id = p_business_id
              and d.product_id = p_product_id
        )
        or exists (
            select 1 from public.product_price_snapshots s
            where s.business_id = p_business_id
              and s.product_id = p_product_id
        )
    into v_has_history;

    if not v_has_history then
        begin
            delete from public.products p
            where p.business_id = p_business_id
              and p.id = p_product_id;

            return 'deleted';
        exception
            when foreign_key_violation then
                -- Si existe una relacion adicional no contemplada,
                -- conservar el registro y retirarlo del catalogo activo.
                update public.products p
                set is_active = false,
                    updated_at = now()
                where p.business_id = p_business_id
                  and p.id = p_product_id;

                return 'archived';
        end;
    end if;

    update public.products p
    set is_active = false,
        updated_at = now()
    where p.business_id = p_business_id
      and p.id = p_product_id;

    return 'archived';
end;
$$;


ALTER FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") IS 'Elimina permanentemente solo productos sin referencias historicas; de lo contrario los archiva mediante is_active=false.';



CREATE OR REPLACE FUNCTION "public"."generate_due_recurring_expenses"("p_business_id" "uuid") RETURNS integer
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    r record;
    v_due_date date;
    v_created integer := 0;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    for r in
        select *
        from public.recurring_expense_schedules
        where business_id = p_business_id
          and is_active = true
          and next_due_date <= (now() at time zone 'America/Lima')::date
        order by next_due_date
        for update
    loop
        v_due_date := r.next_due_date;

        while v_due_date <= (now() at time zone 'America/Lima')::date loop
            insert into public.expenses (
                business_id,
                recurring_schedule_id,
                description,
                category,
                amount,
                expense_date,
                due_date,
                record_status,
                payment_status,
                source_reference,
                notes
            ) values (
                p_business_id,
                r.id,
                r.description,
                r.category,
                r.amount,
                v_due_date,
                v_due_date,
                'recorded',
                'pending_confirmation',
                'recurring:' || r.schedule_code || ':' || v_due_date::text,
                'Obligacion recurrente generada automaticamente; pendiente de confirmar pago.'
            )
            on conflict do nothing;

            v_due_date := (v_due_date + make_interval(months => r.frequency_months))::date;
            v_created := v_created + 1;
        end loop;

        update public.recurring_expense_schedules
        set next_due_date = v_due_date,
            updated_at = now()
        where id = r.id
          and business_id = p_business_id;
    end loop;

    return v_created;
end;
$$;


ALTER FUNCTION "public"."generate_due_recurring_expenses"("p_business_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guard_purchase_items"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
declare
    current_status text;
begin
    if tg_op = 'UPDATE' or tg_op = 'DELETE' then
        select p.status into current_status
        from public.purchases p
        where p.business_id = old.business_id
          and p.id = old.purchase_id;

        if current_status is distinct from 'draft' then
            raise exception 'No puedes modificar productos de una compra finalizada.';
        end if;
    end if;

    if tg_op = 'INSERT' or tg_op = 'UPDATE' then
        select p.status into current_status
        from public.purchases p
        where p.business_id = new.business_id
          and p.id = new.purchase_id;

        if current_status is distinct from 'draft' then
            raise exception 'Solo puedes modificar compras en borrador.';
        end if;
    end if;

    if tg_op = 'DELETE' then
        return old;
    end if;

    return new;
end;
$$;


ALTER FUNCTION "public"."guard_purchase_items"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guard_purchase_status"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
declare
    v_item_count integer;
    v_invalid_cost_count integer;
begin
    if tg_op = 'INSERT' then
        if new.status <> 'draft' then
            raise exception 'Las compras deben comenzar como borrador.';
        end if;

        return new;
    end if;

    if old.status <> 'draft' and new.status <> old.status then
        raise exception 'Una compra finalizada no puede cambiar de estado.';
    end if;

    if old.status = 'draft' and new.status = 'received' then
        if new.original_currency_code is null
           or pg_catalog.length(pg_catalog.btrim(new.original_currency_code)) <> 3
           or new.original_currency_code <> pg_catalog.upper(new.original_currency_code) then
            raise exception 'Indica una moneda original valida (por ejemplo PEN o USD) antes de recibir la compra.';
        end if;

        if new.exchange_rate is null or new.exchange_rate <= 0 then
            raise exception 'Indica un tipo de cambio positivo antes de recibir la compra.';
        end if;

        select
            count(*)::integer,
            count(*) filter (
                where pi.landed_unit_cost_pen is null
                   or pi.landed_unit_cost_pen < 0
            )::integer
        into v_item_count, v_invalid_cost_count
        from public.purchase_items pi
        where pi.business_id = new.business_id
          and pi.purchase_id = new.id;

        if v_item_count = 0 then
            raise exception 'No puedes recibir una compra sin productos.';
        end if;

        if v_invalid_cost_count > 0 then
            raise exception 'No puedes recibir la compra: todas las lineas necesitan un costo final por unidad en PEN.';
        end if;
    end if;

    return new;
end;
$$;


ALTER FUNCTION "public"."guard_purchase_status"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."mark_sale_preparing"("p_business_id" "uuid", "p_sale_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    update public.sales
    set status = 'preparing', updated_at = pg_catalog.now()
    where business_id = p_business_id and id = p_sale_id
      and status = 'paid' and payment_status = 'confirmed';

    if not found then
        raise exception 'Solo puedes preparar una venta cuyo pago completo este confirmado.';
    end if;
end;
$$;


ALTER FUNCTION "public"."mark_sale_preparing"("p_business_id" "uuid", "p_sale_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."owns_business"("target_business_id" "uuid") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    select exists (
        select 1
        from public.businesses b
        where b.id = target_business_id
          and b.owner_id = (select auth.uid())
    );
$$;


ALTER FUNCTION "public"."owns_business"("target_business_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_purchase public.purchases%rowtype;
    v_item_count integer;
    v_invalid_cost_count integer;
    v_total_qty integer;
    v_original_subtotal numeric(18,6);
    v_extra_costs_pen numeric(18,6);
    v_landed_total_pen numeric(18,2);
    v_shipping_pen numeric(18,2);
    v_other_pen numeric(18,2);
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select * into v_purchase
    from public.purchases p
    where p.id = p_purchase_id
      and p.business_id = p_business_id
    for update;

    if not found then
        raise exception 'No se encontró la compra.';
    end if;

    if v_purchase.status <> 'draft' then
        raise exception 'Solo puedes recibir compras en borrador.';
    end if;

    if v_purchase.original_currency_code is null
       or pg_catalog.length(pg_catalog.btrim(v_purchase.original_currency_code)) <> 3 then
        raise exception 'La moneda original de la compra no es válida.';
    end if;

    if v_purchase.exchange_rate is null or v_purchase.exchange_rate <= 0 then
        raise exception 'El tipo de cambio debe ser mayor que cero.';
    end if;

    if v_purchase.original_currency_code = 'PEN'
       and v_purchase.exchange_rate <> 1 then
        raise exception 'Para compras en PEN, el tipo de cambio debe ser 1.';
    end if;

    if v_purchase.original_currency_code <> 'PEN'
       and v_purchase.exchange_rate_date is null then
        raise exception 'Falta la fecha del tipo de cambio.';
    end if;

    select
        count(*)::integer,
        coalesce(sum(pi.quantity), 0)::integer,
        coalesce(sum(pi.quantity * pi.original_unit_cost), 0)::numeric(18,6),
        count(*) filter (
            where pi.original_unit_cost is null or pi.original_unit_cost < 0
        )::integer
    into v_item_count, v_total_qty, v_original_subtotal, v_invalid_cost_count
    from public.purchase_items pi
    where pi.business_id = p_business_id
      and pi.purchase_id = p_purchase_id;

    if v_item_count = 0 then
        raise exception 'No puedes recibir una compra sin productos.';
    end if;

    -- Revalidar los costos, cantidades y productos antes de recibir.
    if v_invalid_cost_count > 0 then
        raise exception 'La compra contiene costos unitarios inválidos.';
    end if;

    if exists (
        select 1
        from public.purchase_items pi
        left join public.products p
          on p.business_id = pi.business_id
         and p.id = pi.product_id
        where pi.business_id = p_business_id
          and pi.purchase_id = p_purchase_id
          and (
              pi.quantity <= 0
              or pi.original_unit_cost is null
              or pi.original_unit_cost < 0
              or p.id is null
          )
    ) then
        raise exception 'La compra contiene líneas con producto, cantidad o costo inválido.';
    end if;

    if v_total_qty <= 0 then
        raise exception 'La cantidad total de la compra debe ser mayor que cero.';
    end if;

    -- Ambos gastos adicionales ya están expresados en PEN; no se convierten.
    v_shipping_pen := pg_catalog.round(v_purchase.shipping_cost_pen, 2);
    v_other_pen := pg_catalog.round(v_purchase.other_costs_pen, 2);
    v_extra_costs_pen := v_shipping_pen + v_other_pen;

    -- unit_cost y line_total permanecen en moneda original.
    -- landed_unit_cost_pen guarda el costo final unitario en soles.
    update public.purchase_items pi
    set unit_cost = pi.original_unit_cost,
        original_currency_code = v_purchase.original_currency_code,
        exchange_rate = v_purchase.exchange_rate,
        landed_unit_cost_pen = pg_catalog.round(
            (pi.original_unit_cost * v_purchase.exchange_rate)
            + (
                v_extra_costs_pen
                * case
                    when v_original_subtotal > 0
                        then (pi.quantity * pi.original_unit_cost) / v_original_subtotal
                    else pi.quantity::numeric / v_total_qty
                  end
                / pi.quantity
            ),
            2
        )
    where pi.business_id = p_business_id
      and pi.purchase_id = p_purchase_id;

    select coalesce(sum(pi.quantity * pi.landed_unit_cost_pen), 0)::numeric(18,2)
    into v_landed_total_pen
    from public.purchase_items pi
    where pi.business_id = p_business_id
      and pi.purchase_id = p_purchase_id;

    update public.purchases
    set original_subtotal = v_original_subtotal,
        allocated_shipping_pen = v_shipping_pen,
        allocated_other_costs_pen = v_other_pen,
        landed_total_pen = v_landed_total_pen
    where id = p_purchase_id
      and business_id = p_business_id;

    -- El trigger BEFORE valida landed_unit_cost_pen.
    -- El trigger AFTER crea los movimientos de stock una sola vez.
    update public.purchases
    set status = 'received'
    where id = p_purchase_id
      and business_id = p_business_id;
end;
$$;


ALTER FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") IS 'Calcula costos aterrizados en PEN: transporte y otros gastos se suman directamente en PEN; solo los costos de productos se convierten según el tipo de cambio.';



CREATE OR REPLACE FUNCTION "public"."receive_purchase_stock"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    -- Aunque la funcion es SECURITY DEFINER, validar siempre
    -- que la operacion pertenece al negocio del usuario actual.
    if auth.uid() is null
       or not public.owns_business(new.business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if exists (
        select 1
        from public.purchase_items pi
        where pi.business_id = new.business_id
          and pi.purchase_id = new.id
          and (
              pi.landed_unit_cost_pen is null
              or pi.landed_unit_cost_pen < 0
          )
    ) then
        raise exception 'La compra contiene lineas sin costo final valido en PEN.';
    end if;

    insert into public.stock_movements (
        business_id,
        product_id,
        purchase_id,
        purchase_item_id,
        movement_type,
        quantity_delta,
        unit_cost,
        notes,
        created_by
    )
    select
        pi.business_id,
        pi.product_id,
        pi.purchase_id,
        pi.id,
        'purchase',
        pi.quantity,
        pi.landed_unit_cost_pen,
        'Ingreso por compra; costo aterrizado por unidad en PEN',
        auth.uid()
    from public.purchase_items pi
    where pi.business_id = new.business_id
      and pi.purchase_id = new.id
    on conflict (business_id, purchase_item_id) do nothing;

    -- No actualizar products.cost_price aqui.
    -- El costo de catalogo no debe convertirse implicitamente
    -- en costo promedio ni en ultimo costo hasta que ELITE GAMMA
    -- defina formalmente el metodo de valuacion.

    return new;
end;
$$;


ALTER FUNCTION "public"."receive_purchase_stock"() OWNER TO "postgres";


COMMENT ON FUNCTION "public"."receive_purchase_stock"() IS 'Registra movimientos de compra usando landed_unit_cost_pen. No cambia products.cost_price hasta definir metodo de valuacion.';



CREATE OR REPLACE FUNCTION "public"."register_sale_payment"("p_business_id" "uuid", "p_sale_id" "uuid", "p_amount" numeric, "p_payment_method" "text", "p_reference" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_sale public.sales%rowtype;
    v_recorded numeric(14,2);
    v_payment_id uuid;
    v_method text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select * into v_sale
    from public.sales s
    where s.business_id = p_business_id and s.id = p_sale_id
    for update;
    if not found then raise exception 'No se encontro la venta.'; end if;
    if v_sale.status <> 'pending_payment' then raise exception 'La venta no esta pendiente de pago.'; end if;

    if p_amount is null or p_amount <= 0 then raise exception 'El importe del pago debe ser mayor que cero.'; end if;
    v_method := pg_catalog.lower(pg_catalog.btrim(coalesce(p_payment_method, '')));
    if v_method not in ('yape', 'plin', 'bank_transfer') then
        raise exception 'Metodo no permitido. Usa Yape, Plin o transferencia bancaria.';
    end if;

    select coalesce(sum(pm.amount), 0)::numeric(14,2)
    into v_recorded
    from public.payments pm
    where pm.business_id = p_business_id
      and pm.sale_id = p_sale_id
      and pm.payment_status in ('pending', 'confirmed');

    if v_recorded + p_amount > v_sale.total_amount then
        raise exception 'El pago supera el saldo pendiente de la venta.';
    end if;

    insert into public.payments (
        business_id, sale_id, amount, payment_method,
        payment_status, reference
    ) values (
        p_business_id, p_sale_id, p_amount, v_method,
        'pending', nullif(pg_catalog.btrim(coalesce(p_reference, '')), '')
    )
    returning id into v_payment_id;

    return v_payment_id;
end;
$$;


ALTER FUNCTION "public"."register_sale_payment"("p_business_id" "uuid", "p_sale_id" "uuid", "p_amount" numeric, "p_payment_method" "text", "p_reference" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."remove_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select p.status into v_status
    from public.purchases p
    join public.purchase_items pi
      on pi.business_id = p.business_id
     and pi.purchase_id = p.id
    where pi.business_id = p_business_id
      and pi.id = p_purchase_item_id
    for update of p;

    if v_status is distinct from 'draft' then
        raise exception 'Solo puedes quitar líneas de compras en borrador.';
    end if;

    delete from public.purchase_items
    where business_id = p_business_id
      and id = p_purchase_item_id;
end;
$$;


ALTER FUNCTION "public"."remove_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."remove_sale_item"("p_business_id" "uuid", "p_sale_item_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_sale_id uuid;
    v_status text;
    v_subtotal numeric(14,2);
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select si.sale_id, s.status
    into v_sale_id, v_status
    from public.sale_items si
    join public.sales s
      on s.business_id = si.business_id and s.id = si.sale_id
    where si.business_id = p_business_id and si.id = p_sale_item_id
    for update of s;

    if not found then
        raise exception 'No se encontro la linea de venta.';
    end if;
    if v_status <> 'draft' then
        raise exception 'Solo puedes quitar productos de una venta en borrador.';
    end if;

    delete from public.sale_items
    where business_id = p_business_id and id = p_sale_item_id;

    update public.sale_items
    set discount_amount = 0
    where business_id = p_business_id and sale_id = v_sale_id;

    select coalesce(sum(si.quantity * si.unit_price), 0)::numeric(14,2)
    into v_subtotal
    from public.sale_items si
    where si.business_id = p_business_id and si.sale_id = v_sale_id;

    update public.sales
    set product_subtotal = v_subtotal,
        discount_amount = 0,
        total_amount = v_subtotal,
        updated_at = pg_catalog.now()
    where business_id = p_business_id and id = v_sale_id;
end;
$$;


ALTER FUNCTION "public"."remove_sale_item"("p_business_id" "uuid", "p_sale_item_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."restore_product_catalog_item"("p_business_id" "uuid", "p_product_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null then
        raise exception 'Debes iniciar sesion.';
    end if;

    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    update public.products p
    set is_active = true,
        updated_at = now()
    where p.business_id = p_business_id
      and p.id = p_product_id;

    if not found then
        raise exception 'El producto no existe o fue eliminado definitivamente.';
    end if;
end;
$$;


ALTER FUNCTION "public"."restore_product_catalog_item"("p_business_id" "uuid", "p_product_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_sale public.sales%rowtype;
    v_delivery_id uuid;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    SELECT *
    INTO v_sale
    FROM public.sales s
    WHERE s.business_id = p_business_id
      AND s.id = p_sale_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró la venta.';
    END IF;

    IF v_sale.status NOT IN ('paid', 'preparing')
       OR v_sale.payment_status <> 'confirmed' THEN
        RAISE EXCEPTION
            'El delivery requiere el pago completo confirmado.';
    END IF;

    IF pg_catalog.length(pg_catalog.btrim(
        COALESCE(p_recipient_name, '')
    )) = 0
    OR pg_catalog.length(pg_catalog.btrim(
        COALESCE(p_recipient_phone, '')
    )) = 0
    OR pg_catalog.length(pg_catalog.btrim(
        COALESCE(p_delivery_address, '')
    )) = 0 THEN
        RAISE EXCEPTION
            'Completa nombre, teléfono y dirección.';
    END IF;

    IF p_delivery_cost IS NULL OR p_delivery_cost < 0 THEN
        RAISE EXCEPTION 'Costo de delivery inválido.';
    END IF;

    UPDATE public.sales
    SET status = 'preparing',
        updated_at = pg_catalog.now()
    WHERE business_id = p_business_id
      AND id = p_sale_id
      AND status = 'paid';

    INSERT INTO public.deliveries (
        business_id,
        sale_id,
        provider,
        recipient_name,
        recipient_phone,
        delivery_address,
        address_reference,
        delivery_cost,
        delivery_paid_by,
        delivery_status,
        notes
    )
    VALUES (
        p_business_id,
        p_sale_id,
        'inDrive',
        pg_catalog.btrim(p_recipient_name),
        pg_catalog.btrim(p_recipient_phone),
        pg_catalog.btrim(p_delivery_address),
        NULLIF(pg_catalog.btrim(
            COALESCE(p_address_reference, '')
        ), ''),
        p_delivery_cost,
        'customer',
        'requested',
        NULLIF(pg_catalog.btrim(COALESCE(p_notes, '')), '')
    )
    ON CONFLICT (business_id, sale_id)
    DO UPDATE SET
        recipient_name = EXCLUDED.recipient_name,
        recipient_phone = EXCLUDED.recipient_phone,
        delivery_address = EXCLUDED.delivery_address,
        address_reference = EXCLUDED.address_reference,
        delivery_cost = EXCLUDED.delivery_cost,
        delivery_paid_by = 'customer',
        delivery_status = 'requested',
        driver_reference = NULL,
        notes = EXCLUDED.notes
    WHERE public.deliveries.delivery_status
          IN ('requested', 'failed')
    RETURNING id INTO v_delivery_id;

    IF v_delivery_id IS NULL THEN
        RAISE EXCEPTION
            'No se puede modificar una entrega ya recogida, entregada o cancelada.';
    END IF;

    RETURN v_delivery_id;
END;
$$;


ALTER FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") IS 'Registra entrega inDrive pagada directamente por el cliente al conductor. El costo no se registra en caja de ELITE GAMMA.';



CREATE OR REPLACE FUNCTION "public"."set_inventory_count_item"("p_business_id" "uuid", "p_count_id" "uuid", "p_product_id" "uuid", "p_counted_quantity" integer, "p_notes" "text" DEFAULT NULL::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_count_status text;
    v_updated_rows integer;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    IF p_counted_quantity IS NOT NULL AND p_counted_quantity < 0 THEN
        RAISE EXCEPTION 'La cantidad fisica no puede ser negativa.';
    END IF;

    -- Bloquear el conteo padre: serializa esta edicion con completar/cancelar.
    SELECT ic.status
    INTO v_count_status
    FROM public.inventory_counts ic
    WHERE ic.business_id = p_business_id
      AND ic.id = p_count_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontro el conteo.';
    END IF;

    IF v_count_status <> 'draft' THEN
        RAISE EXCEPTION 'Solo puedes editar productos de un conteo en borrador.';
    END IF;

    UPDATE public.inventory_count_items i
    SET counted_quantity = p_counted_quantity,
        notes = NULLIF(
            pg_catalog.btrim(COALESCE(p_notes, '')),
            ''
        )
    WHERE i.business_id = p_business_id
      AND i.inventory_count_id = p_count_id
      AND i.product_id = p_product_id;

    GET DIAGNOSTICS v_updated_rows = ROW_COUNT;

    IF v_updated_rows = 0 THEN
        RAISE EXCEPTION 'El producto no pertenece a este conteo.';
    END IF;
END;
$$;


ALTER FUNCTION "public"."set_inventory_count_item"("p_business_id" "uuid", "p_count_id" "uuid", "p_product_id" "uuid", "p_counted_quantity" integer, "p_notes" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_recurring_expense_schedule_active"("p_business_id" "uuid", "p_schedule_id" "uuid", "p_is_active" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    update public.recurring_expense_schedules
    set is_active = coalesce(p_is_active, false),
        updated_at = pg_catalog.now()
    where business_id = p_business_id
      and id = p_schedule_id;

    if not found then
        raise exception 'No se encontro la obligacion recurrente.';
    end if;
end;
$$;


ALTER FUNCTION "public"."set_recurring_expense_schedule_active"("p_business_id" "uuid", "p_schedule_id" "uuid", "p_is_active" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_sale_discount"("p_business_id" "uuid", "p_sale_id" "uuid", "p_discount_amount" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
    v_subtotal numeric(14,2);
    v_discount numeric(14,2);
    v_remaining numeric(14,2);
    v_alloc numeric(14,2);
    r record;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select s.status into v_status
    from public.sales s
    where s.business_id = p_business_id and s.id = p_sale_id
    for update;
    if not found then raise exception 'No se encontro la venta.'; end if;
    if v_status <> 'draft' then raise exception 'Solo puedes modificar el descuento de una venta en borrador.'; end if;

    select coalesce(sum(si.quantity * si.unit_price), 0)::numeric(14,2)
    into v_subtotal
    from public.sale_items si
    where si.business_id = p_business_id and si.sale_id = p_sale_id;

    v_discount := coalesce(p_discount_amount, 0);
    if v_discount < 0 or (v_subtotal > 0 and v_discount >= v_subtotal) then
        raise exception 'El descuento debe ser menor que el subtotal.';
    end if;

    update public.sale_items
    set discount_amount = 0
    where business_id = p_business_id and sale_id = p_sale_id;

    v_remaining := v_discount;
    for r in
        select si.id,
               si.quantity,
               si.unit_price,
               si.min_sale_price_snapshot,
               (si.quantity * si.unit_price)::numeric(14,2) as line_subtotal,
               row_number() over (order by si.created_at, si.id) as row_num,
               count(*) over () as row_count
        from public.sale_items si
        where si.business_id = p_business_id and si.sale_id = p_sale_id
        order by si.created_at, si.id
    loop
        if r.row_num = r.row_count then
            v_alloc := v_remaining;
        elsif v_subtotal > 0 then
            v_alloc := pg_catalog.round(v_discount * r.line_subtotal / v_subtotal, 2);
        else
            v_alloc := 0;
        end if;

        if r.min_sale_price_snapshot is not null
           and ((r.line_subtotal - v_alloc) / r.quantity) < r.min_sale_price_snapshot then
            raise exception 'El descuento deja un producto por debajo de su precio minimo interno. Descuento maximo permitido: menor o igual al descuento actual permitido por los productos.';
        end if;

        update public.sale_items
        set discount_amount = v_alloc
        where business_id = p_business_id and id = r.id;

        v_remaining := v_remaining - v_alloc;
    end loop;

    update public.sales
    set product_subtotal = v_subtotal,
        discount_amount = v_discount,
        total_amount = v_subtotal - v_discount,
        updated_at = pg_catalog.now()
    where business_id = p_business_id and id = p_sale_id;
end;
$$;


ALTER FUNCTION "public"."set_sale_discount"("p_business_id" "uuid", "p_sale_id" "uuid", "p_discount_amount" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin
    new.updated_at = now();
    return new;
end;
$$;


ALTER FUNCTION "public"."set_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text" DEFAULT NULL::"text") RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_count_id uuid;
    v_item_count integer;
begin
    if auth.uid() is null then
        raise exception 'Debes iniciar sesion.';
    end if;

    if not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if exists (
        select 1
        from public.inventory_counts ic
        where ic.business_id = p_business_id
          and ic.status = 'draft'
    ) then
        raise exception 'Ya existe un conteo en borrador. Continualo o cancelalo antes de iniciar otro.';
    end if;

    insert into public.inventory_counts (
        business_id, status, count_date, notes, created_by
    )
    values (
        p_business_id,
        'draft',
        now(),
        nullif(pg_catalog.btrim(coalesce(p_notes, '')), ''),
        auth.uid()
    )
    returning id into v_count_id;

    insert into public.inventory_count_items (
        business_id,
        inventory_count_id,
        product_id,
        system_quantity
    )
    select
        p.business_id,
        v_count_id,
        p.id,
        coalesce(sum(sm.quantity_delta), 0)::integer
    from public.products p
    left join public.stock_movements sm
      on sm.business_id = p.business_id
     and sm.product_id = p.id
    where p.business_id = p_business_id
      and p.is_active = true
    group by p.business_id, p.id;

    get diagnostics v_item_count = row_count;

    if v_item_count = 0 then
        raise exception 'No hay productos activos para contar.';
    end if;

    return v_count_id;
end;
$$;


ALTER FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text") IS 'Abre un conteo fisico y captura el stock actual de todos los productos activos.';



CREATE OR REPLACE FUNCTION "public"."submit_sale_for_payment"("p_business_id" "uuid", "p_sale_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
    v_item_count integer;
    v_subtotal numeric(14,2);
    v_discount numeric(14,2);
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    select s.status, s.discount_amount
    into v_status, v_discount
    from public.sales s
    where s.business_id = p_business_id and s.id = p_sale_id
    for update;

    if not found then raise exception 'No se encontro la venta.'; end if;
    if v_status <> 'draft' then raise exception 'La venta ya no esta en borrador.'; end if;

    select count(*)::integer,
           coalesce(sum(si.quantity * si.unit_price), 0)::numeric(14,2)
    into v_item_count, v_subtotal
    from public.sale_items si
    where si.business_id = p_business_id and si.sale_id = p_sale_id;

    if v_item_count = 0 then raise exception 'Agrega al menos un producto antes de continuar.'; end if;
    if v_subtotal <= 0 or (v_subtotal - v_discount) <= 0 then raise exception 'El total de la venta debe ser mayor que cero.'; end if;
    if v_discount < 0 or v_discount >= v_subtotal then raise exception 'El descuento de la venta no es valido.'; end if;

    update public.sales
    set product_subtotal = v_subtotal,
        total_amount = v_subtotal - v_discount,
        status = 'pending_payment',
        payment_status = 'pending',
        updated_at = pg_catalog.now()
    where business_id = p_business_id and id = p_sale_id;
end;
$$;


ALTER FUNCTION "public"."submit_sale_for_payment"("p_business_id" "uuid", "p_sale_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if coalesce(p_shipping_cost, 0) < 0 or coalesce(p_other_costs, 0) < 0 then
        raise exception 'Los gastos no pueden ser negativos.';
    end if;

    select status into v_status
    from public.purchases
    where id = p_purchase_id
      and business_id = p_business_id
    for update;

    if v_status is distinct from 'draft' then
        raise exception 'Solo puedes actualizar gastos de compras en borrador.';
    end if;

    update public.purchases
    set shipping_cost_pen = coalesce(p_shipping_cost, 0),
        other_costs_pen = coalesce(p_other_costs, 0),
        shipping_cost = 0,
        other_costs = 0,
        notes = nullif(pg_catalog.btrim(coalesce(p_notes, '')), '')
    where id = p_purchase_id
      and business_id = p_business_id;
end;
$$;


ALTER FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") OWNER TO "postgres";


COMMENT ON FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") IS 'Actualiza transporte y otros gastos en PEN, y las notas de una compra en borrador.';



CREATE OR REPLACE FUNCTION "public"."update_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
    v_status text;
begin
    if auth.uid() is null or not public.owns_business(p_business_id) then
        raise exception 'No tienes acceso a este negocio.';
    end if;

    if p_quantity is null or p_quantity <= 0 then
        raise exception 'La cantidad debe ser mayor que cero.';
    end if;

    if p_original_unit_cost is null or p_original_unit_cost < 0 then
        raise exception 'El costo unitario original debe ser igual o mayor que cero.';
    end if;

    select p.status into v_status
    from public.purchases p
    join public.purchase_items pi
      on pi.business_id = p.business_id
     and pi.purchase_id = p.id
    where pi.business_id = p_business_id
      and pi.id = p_purchase_item_id
    for update of p;

    if v_status is distinct from 'draft' then
        raise exception 'Solo puedes editar líneas de compras en borrador.';
    end if;

    update public.purchase_items
    set quantity = p_quantity,
        unit_cost = p_original_unit_cost,
        original_unit_cost = p_original_unit_cost,
        landed_unit_cost_pen = null
    where business_id = p_business_id
      and id = p_purchase_item_id;
end;
$$;


ALTER FUNCTION "public"."update_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_sale_delivery_status"("p_business_id" "uuid", "p_delivery_id" "uuid", "p_delivery_status" "text", "p_driver_reference" "text", "p_notes" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_sale_id uuid;
    v_current_status text;
    v_sale_status text;
    v_payment_status text;
    v_new_status text;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.owns_business(p_business_id) THEN
        RAISE EXCEPTION 'No tienes acceso a este negocio.';
    END IF;

    v_new_status := pg_catalog.lower(
        pg_catalog.btrim(COALESCE(p_delivery_status, ''))
    );

    IF v_new_status NOT IN (
        'requested',
        'picked_up',
        'in_transit',
        'failed'
    ) THEN
        RAISE EXCEPTION 'Estado de entrega no válido.';
    END IF;

    SELECT
        d.sale_id,
        d.delivery_status,
        s.status,
        s.payment_status
    INTO
        v_sale_id,
        v_current_status,
        v_sale_status,
        v_payment_status
    FROM public.deliveries d
    JOIN public.sales s
      ON s.business_id = d.business_id
     AND s.id = d.sale_id
    WHERE d.business_id = p_business_id
      AND d.id = p_delivery_id
    FOR UPDATE OF d, s;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró la entrega.';
    END IF;

    IF v_current_status IN ('delivered', 'cancelled') THEN
        RAISE EXCEPTION 'La entrega ya fue finalizada.';
    END IF;

    IF v_payment_status <> 'confirmed' THEN
        RAISE EXCEPTION
            'No puedes despachar una venta sin el pago completo confirmado.';
    END IF;

    IF v_sale_status NOT IN ('preparing', 'shipped') THEN
        RAISE EXCEPTION
            'La venta no está en un estado válido para despacho.';
    END IF;

    -- Solicitar nuevamente una entrega.
    IF v_new_status = 'requested' THEN

        IF v_current_status NOT IN ('requested', 'failed')
           OR v_sale_status <> 'preparing' THEN
            RAISE EXCEPTION
                'Solo puedes solicitar una entrega nueva o reintentar una fallida.';
        END IF;

    -- El conductor recoge el producto.
    ELSIF v_new_status = 'picked_up' THEN

        IF v_current_status <> 'requested'
           OR v_sale_status <> 'preparing' THEN
            RAISE EXCEPTION
                'La recogida requiere una entrega solicitada y un pedido preparado.';
        END IF;

    -- El producto ya está en tránsito.
    ELSIF v_new_status = 'in_transit' THEN

        IF v_current_status <> 'picked_up'
           OR v_sale_status <> 'shipped' THEN
            RAISE EXCEPTION
                'Primero debes confirmar la recogida del conductor.';
        END IF;

    -- Entrega fallida.
    ELSIF v_new_status = 'failed' THEN

        IF v_current_status NOT IN (
            'requested',
            'picked_up',
            'in_transit'
        ) THEN
            RAISE EXCEPTION
                'No se puede marcar esta entrega como fallida.';
        END IF;

    END IF;

    UPDATE public.deliveries
    SET delivery_status = v_new_status,
        driver_reference = COALESCE(
            NULLIF(pg_catalog.btrim(
                COALESCE(p_driver_reference, '')
            ), ''),
            driver_reference
        ),
        notes = COALESCE(
            NULLIF(pg_catalog.btrim(
                COALESCE(p_notes, '')
            ), ''),
            notes
        )
    WHERE business_id = p_business_id
      AND id = p_delivery_id;

    IF v_new_status = 'picked_up' THEN

        UPDATE public.sales
        SET status = 'shipped',
            updated_at = pg_catalog.now()
        WHERE business_id = p_business_id
          AND id = v_sale_id
          AND status = 'preparing';

    ELSIF v_new_status = 'failed'
       AND v_sale_status = 'shipped' THEN

        UPDATE public.sales
        SET status = 'preparing',
            updated_at = pg_catalog.now()
        WHERE business_id = p_business_id
          AND id = v_sale_id
          AND status = 'shipped';

    END IF;
END;
$$;


ALTER FUNCTION "public"."update_sale_delivery_status"("p_business_id" "uuid", "p_delivery_id" "uuid", "p_delivery_status" "text", "p_driver_reference" "text", "p_notes" "text") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."accounts_receivable" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "import_batch_id" "uuid",
    "reference_label" "text",
    "description" "text" NOT NULL,
    "original_amount" numeric(14,2) NOT NULL,
    "collected_amount" numeric(14,2) DEFAULT 0 NOT NULL,
    "balance" numeric(14,2) GENERATED ALWAYS AS (("original_amount" - "collected_amount")) STORED,
    "record_status" "text" DEFAULT 'pending_confirmation'::"text" NOT NULL,
    "source_date" "date",
    "due_date" "date",
    "source_reference" "text",
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "accounts_receivable_check" CHECK ((("collected_amount" >= (0)::numeric) AND ("collected_amount" <= "original_amount"))),
    CONSTRAINT "accounts_receivable_original_amount_check" CHECK (("original_amount" > (0)::numeric)),
    CONSTRAINT "accounts_receivable_record_status_check" CHECK (("record_status" = ANY (ARRAY['pending_confirmation'::"text", 'confirmed'::"text", 'settled'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."accounts_receivable" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."brands" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "brands_name_check" CHECK (("length"(TRIM(BOTH FROM "name")) > 0))
);


ALTER TABLE "public"."brands" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."business_settings" (
    "business_id" "uuid" NOT NULL,
    "currency_code" "text" DEFAULT 'PEN'::"text" NOT NULL,
    "timezone" "text" DEFAULT 'America/Lima'::"text" NOT NULL,
    "source_cutoff_date" "date",
    "opened_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "delivery_payment_policy" "text" DEFAULT 'prepaid_only'::"text" NOT NULL,
    "delivery_cost_paid_by" "text" DEFAULT 'customer_directly_to_driver'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "business_settings_currency_code_check" CHECK (("currency_code" = 'PEN'::"text")),
    CONSTRAINT "business_settings_delivery_cost_paid_by_check" CHECK (("delivery_cost_paid_by" = 'customer_directly_to_driver'::"text")),
    CONSTRAINT "business_settings_delivery_payment_policy_check" CHECK (("delivery_payment_policy" = 'prepaid_only'::"text"))
);


ALTER TABLE "public"."business_settings" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."businesses" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "owner_id" "uuid" NOT NULL,
    "currency_code" "text" DEFAULT 'PEN'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "legal_name" "text",
    "tax_id" "text",
    "contact_email" "text",
    "contact_phone" "text",
    "address" "text",
    CONSTRAINT "businesses_currency_code_check" CHECK ((("char_length"("currency_code") = 3) AND ("currency_code" = "upper"("currency_code")))),
    CONSTRAINT "businesses_name_check" CHECK (("length"(TRIM(BOTH FROM "name")) > 0))
);


ALTER TABLE "public"."businesses" OWNER TO "postgres";


COMMENT ON COLUMN "public"."businesses"."legal_name" IS 'Razón social del negocio. Campo opcional.';



COMMENT ON COLUMN "public"."businesses"."tax_id" IS 'Identificador fiscal (RUC en Perú). Se almacena como texto para conservar ceros iniciales.';



COMMENT ON COLUMN "public"."businesses"."contact_email" IS 'Correo comercial de contacto. No reemplaza el correo de autenticación del propietario.';



COMMENT ON COLUMN "public"."businesses"."contact_phone" IS 'Teléfono comercial de contacto.';



COMMENT ON COLUMN "public"."businesses"."address" IS 'Dirección comercial del negocio.';



CREATE TABLE IF NOT EXISTS "public"."cash_accounts" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "account_type" "text" DEFAULT 'cash'::"text" NOT NULL,
    "currency_code" "text" DEFAULT 'PEN'::"text" NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "cash_accounts_account_type_check" CHECK (("account_type" = ANY (ARRAY['cash'::"text", 'bank'::"text", 'mobile_wallet'::"text"]))),
    CONSTRAINT "cash_accounts_currency_code_check" CHECK (("currency_code" = 'PEN'::"text"))
);


ALTER TABLE "public"."cash_accounts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."cash_movements" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "cash_account_id" "uuid" NOT NULL,
    "import_batch_id" "uuid",
    "movement_type" "text" NOT NULL,
    "direction" "text" NOT NULL,
    "amount" numeric(14,2) NOT NULL,
    "effective_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "source_date" "date",
    "payment_method" "text",
    "external_reference" "text",
    "notes" "text",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "cash_movements_amount_check" CHECK (("amount" > (0)::numeric)),
    CONSTRAINT "cash_movements_direction_check" CHECK (("direction" = ANY (ARRAY['in'::"text", 'out'::"text"]))),
    CONSTRAINT "cash_movements_movement_type_check" CHECK (("movement_type" = ANY (ARRAY['opening_balance'::"text", 'sale_receipt'::"text", 'expense_payment'::"text", 'receivable_collection'::"text", 'refund'::"text", 'adjustment'::"text", 'transfer_in'::"text", 'transfer_out'::"text"])))
);


ALTER TABLE "public"."cash_movements" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."cash_account_balances" WITH ("security_invoker"='true') AS
 SELECT "ca"."business_id",
    "ca"."id" AS "cash_account_id",
    "ca"."name" AS "cash_account_name",
    "ca"."currency_code",
    "ca"."is_active",
    (COALESCE("sum"(
        CASE
            WHEN ("cm"."direction" = 'in'::"text") THEN "cm"."amount"
            WHEN ("cm"."direction" = 'out'::"text") THEN (- "cm"."amount")
            ELSE (0)::numeric
        END), (0)::numeric))::numeric(14,2) AS "balance",
    "count"("cm"."id") AS "movement_count"
   FROM ("public"."cash_accounts" "ca"
     LEFT JOIN "public"."cash_movements" "cm" ON ((("cm"."business_id" = "ca"."business_id") AND ("cm"."cash_account_id" = "ca"."id"))))
  GROUP BY "ca"."business_id", "ca"."id", "ca"."name", "ca"."currency_code", "ca"."is_active";


ALTER VIEW "public"."cash_account_balances" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."categories" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "categories_name_check" CHECK (("length"(TRIM(BOTH FROM "name")) > 0))
);


ALTER TABLE "public"."categories" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."customers" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "full_name" "text" NOT NULL,
    "phone" "text",
    "email" "text",
    "address" "text",
    "district" "text",
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."customers" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."data_import_batches" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "source_key" "text" NOT NULL,
    "source_file_name" "text" NOT NULL,
    "source_cutoff_date" "date",
    "system_opened_at" timestamp with time zone NOT NULL,
    "status" "text" DEFAULT 'completed'::"text" NOT NULL,
    "notes" "text",
    "imported_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "data_import_batches_status_check" CHECK (("status" = ANY (ARRAY['prepared'::"text", 'completed'::"text", 'reversed'::"text"])))
);


ALTER TABLE "public"."data_import_batches" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."deliveries" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "sale_id" "uuid" NOT NULL,
    "provider" "text" DEFAULT 'inDrive'::"text" NOT NULL,
    "recipient_name" "text",
    "recipient_phone" "text",
    "delivery_address" "text",
    "address_reference" "text",
    "delivery_cost" numeric(12,2) DEFAULT 0 NOT NULL,
    "delivery_paid_by" "text" DEFAULT 'customer'::"text" NOT NULL,
    "delivery_status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "driver_reference" "text",
    "confirmation_code_received_at" timestamp with time zone,
    "delivered_at" timestamp with time zone,
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "deliveries_delivery_cost_check" CHECK (("delivery_cost" >= (0)::numeric)),
    CONSTRAINT "deliveries_delivery_paid_by_check" CHECK (("delivery_paid_by" = ANY (ARRAY['customer'::"text", 'business'::"text"]))),
    CONSTRAINT "deliveries_delivery_status_check" CHECK (("delivery_status" = ANY (ARRAY['pending'::"text", 'requested'::"text", 'picked_up'::"text", 'in_transit'::"text", 'delivered'::"text", 'failed'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."deliveries" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."expenses" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "recurring_schedule_id" "uuid",
    "import_batch_id" "uuid",
    "description" "text" NOT NULL,
    "category" "text" NOT NULL,
    "amount" numeric(12,2) NOT NULL,
    "expense_date" "date" NOT NULL,
    "due_date" "date",
    "record_status" "text" DEFAULT 'recorded'::"text" NOT NULL,
    "payment_status" "text" DEFAULT 'pending_confirmation'::"text" NOT NULL,
    "payment_method" "text",
    "paid_at" timestamp with time zone,
    "source_reference" "text",
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "expenses_amount_check" CHECK (("amount" > (0)::numeric)),
    CONSTRAINT "expenses_payment_status_check" CHECK (("payment_status" = ANY (ARRAY['pending_confirmation'::"text", 'confirmed'::"text", 'cancelled'::"text"]))),
    CONSTRAINT "expenses_record_status_check" CHECK (("record_status" = ANY (ARRAY['recorded'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."expenses" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."inventory_count_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "inventory_count_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "system_quantity" integer NOT NULL,
    "counted_quantity" integer,
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "inventory_count_items_counted_quantity_check" CHECK ((("counted_quantity" IS NULL) OR ("counted_quantity" >= 0))),
    CONSTRAINT "inventory_count_items_system_quantity_check" CHECK (("system_quantity" >= 0))
);


ALTER TABLE "public"."inventory_count_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."inventory_counts" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "count_date" timestamp with time zone DEFAULT "now"() NOT NULL,
    "notes" "text",
    "created_by" "uuid",
    "completed_by" "uuid",
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "inventory_counts_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'completed'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."inventory_counts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."inventory_discrepancies" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "import_batch_id" "uuid",
    "source_reference" "text" NOT NULL,
    "source_stock_initial" integer NOT NULL,
    "physical_stock_confirmed" integer NOT NULL,
    "difference" integer GENERATED ALWAYS AS (("physical_stock_confirmed" - "source_stock_initial")) STORED,
    "status" "text" DEFAULT 'pending_identification'::"text" NOT NULL,
    "explanation" "text",
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "inventory_discrepancies_status_check" CHECK (("status" = ANY (ARRAY['pending_identification'::"text", 'explained'::"text", 'resolved'::"text"])))
);


ALTER TABLE "public"."inventory_discrepancies" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."payments" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "sale_id" "uuid" NOT NULL,
    "amount" numeric(14,2) NOT NULL,
    "payment_method" "text" NOT NULL,
    "payment_status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "reference" "text",
    "received_at" timestamp with time zone,
    "verified_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "cash_account_id" "uuid",
    CONSTRAINT "payments_amount_check" CHECK (("amount" > (0)::numeric)),
    CONSTRAINT "payments_payment_method_check" CHECK (("payment_method" = ANY (ARRAY['yape'::"text", 'plin'::"text", 'bank_transfer'::"text", 'cash'::"text", 'other'::"text"]))),
    CONSTRAINT "payments_payment_status_check" CHECK (("payment_status" = ANY (ARRAY['pending'::"text", 'confirmed'::"text", 'rejected'::"text", 'refunded'::"text"])))
);


ALTER TABLE "public"."payments" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."product_price_snapshots" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "reviewed_on" "date" NOT NULL,
    "competitor_range" "text",
    "publication_price" numeric(12,2),
    "target_price" numeric(12,2),
    "source_gross_profit" numeric(12,2),
    "source_gross_margin" numeric(10,6),
    "minimum_margin" numeric(10,6),
    "source_minimum_price" numeric(12,2),
    "strategy" "text",
    "source_sheet" "text" DEFAULT 'CATALOGO VENTAS'::"text" NOT NULL,
    "source_row" integer,
    "import_batch_id" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."product_price_snapshots" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."products" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "sku" "text",
    "name" "text" NOT NULL,
    "description" "text",
    "brand_id" "uuid",
    "category_id" "uuid",
    "cost_price" numeric(12,2) DEFAULT 0 NOT NULL,
    "sale_price" numeric(12,2) DEFAULT 0 NOT NULL,
    "offer_price" numeric(12,2),
    "min_sale_price" numeric(12,2),
    "minimum_stock" integer DEFAULT 0 NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "model_name" "text",
    "color" "text",
    "manufacturer_sku" "text",
    "technical_specs" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "condition_status" "text" DEFAULT 'unknown'::"text" NOT NULL,
    "inventory_status" "text" DEFAULT 'pending_count'::"text" NOT NULL,
    "cost_status" "text" DEFAULT 'pending_review'::"text" NOT NULL,
    "source_stock_initial" integer,
    "physical_stock_at_opening" integer,
    "original_unit_cost" numeric(12,2),
    "original_currency_code" "text",
    "fx_rate" numeric(14,6),
    "cost_source_note" "text",
    "last_counted_at" timestamp with time zone,
    "count_date_note" "text",
    "import_batch_id" "uuid",
    CONSTRAINT "products_condition_status_check" CHECK (("condition_status" = ANY (ARRAY['sealed'::"text", 'open_box_unused'::"text", 'used'::"text", 'unknown'::"text"]))),
    CONSTRAINT "products_cost_price_check" CHECK (("cost_price" >= (0)::numeric)),
    CONSTRAINT "products_cost_status_check" CHECK (("cost_status" = ANY (ARRAY['pending_review'::"text", 'documented'::"text", 'verified'::"text"]))),
    CONSTRAINT "products_inventory_status_check" CHECK (("inventory_status" = ANY (ARRAY['pending_count'::"text", 'verified'::"text"]))),
    CONSTRAINT "products_min_sale_price_check" CHECK ((("min_sale_price" IS NULL) OR ("min_sale_price" >= (0)::numeric))),
    CONSTRAINT "products_minimum_stock_check" CHECK (("minimum_stock" >= 0)),
    CONSTRAINT "products_name_check" CHECK (("length"(TRIM(BOTH FROM "name")) > 0)),
    CONSTRAINT "products_offer_price_check" CHECK ((("offer_price" IS NULL) OR ("offer_price" >= (0)::numeric))),
    CONSTRAINT "products_sale_price_check" CHECK (("sale_price" >= (0)::numeric))
);


ALTER TABLE "public"."products" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."stock_movements" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "purchase_id" "uuid",
    "purchase_item_id" "uuid",
    "movement_type" "text" NOT NULL,
    "quantity_delta" integer NOT NULL,
    "unit_cost" numeric(12,2),
    "notes" "text",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "import_batch_id" "uuid",
    "source_reference" "text",
    "source_date" "date",
    CONSTRAINT "movements_purchase_reference_check" CHECK ((("movement_type" <> 'purchase'::"text") OR (("purchase_id" IS NOT NULL) AND ("purchase_item_id" IS NOT NULL)))),
    CONSTRAINT "stock_movements_movement_type_check" CHECK (("movement_type" = ANY (ARRAY['opening'::"text", 'purchase'::"text", 'sale'::"text", 'adjustment'::"text", 'return'::"text", 'damage'::"text", 'correction'::"text"]))),
    CONSTRAINT "stock_movements_quantity_delta_check" CHECK (("quantity_delta" <> 0)),
    CONSTRAINT "stock_movements_unit_cost_check" CHECK ((("unit_cost" IS NULL) OR ("unit_cost" >= (0)::numeric)))
);


ALTER TABLE "public"."stock_movements" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."product_stock" WITH ("security_invoker"='true') AS
 SELECT "p"."business_id",
    "p"."id" AS "product_id",
    "p"."sku",
    "p"."name",
    "p"."minimum_stock",
    (COALESCE("sum"("sm"."quantity_delta"), (0)::bigint))::integer AS "stock_quantity",
    "p"."inventory_status",
    "p"."cost_status",
    "p"."last_counted_at"
   FROM ("public"."products" "p"
     LEFT JOIN "public"."stock_movements" "sm" ON ((("sm"."business_id" = "p"."business_id") AND ("sm"."product_id" = "p"."id"))))
  GROUP BY "p"."business_id", "p"."id", "p"."sku", "p"."name", "p"."minimum_stock", "p"."inventory_status", "p"."cost_status", "p"."last_counted_at";


ALTER VIEW "public"."product_stock" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."purchase_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "purchase_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "quantity" integer NOT NULL,
    "unit_cost" numeric(12,2) NOT NULL,
    "line_total" numeric(14,2) GENERATED ALWAYS AS ((("quantity")::numeric * "unit_cost")) STORED,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "original_currency_code" "text",
    "original_unit_cost" numeric(12,2),
    "exchange_rate" numeric(14,6),
    "landed_unit_cost_pen" numeric(12,2),
    CONSTRAINT "purchase_items_quantity_check" CHECK (("quantity" > 0)),
    CONSTRAINT "purchase_items_unit_cost_check" CHECK (("unit_cost" >= (0)::numeric))
);


ALTER TABLE "public"."purchase_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."purchases" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "supplier_id" "uuid",
    "document_number" "text",
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "purchase_date" "date" DEFAULT CURRENT_DATE NOT NULL,
    "shipping_cost" numeric(12,2) DEFAULT 0 NOT NULL,
    "other_costs" numeric(12,2) DEFAULT 0 NOT NULL,
    "notes" "text",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "original_currency_code" "text" DEFAULT 'PEN'::"text",
    "exchange_rate" numeric(14,6),
    "exchange_rate_date" "date",
    "original_subtotal" numeric(14,2),
    "allocated_shipping_pen" numeric(14,2),
    "allocated_other_costs_pen" numeric(14,2),
    "landed_total_pen" numeric(14,2),
    "shipping_cost_pen" numeric(14,2) DEFAULT 0 NOT NULL,
    "other_costs_pen" numeric(14,2) DEFAULT 0 NOT NULL,
    CONSTRAINT "purchases_other_costs_check" CHECK (("other_costs" >= (0)::numeric)),
    CONSTRAINT "purchases_shipping_cost_check" CHECK (("shipping_cost" >= (0)::numeric)),
    CONSTRAINT "purchases_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'received'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."purchases" OWNER TO "postgres";


COMMENT ON COLUMN "public"."purchases"."shipping_cost" IS 'Campo legado. Las nuevas operaciones guardan el transporte en shipping_cost_pen.';



COMMENT ON COLUMN "public"."purchases"."other_costs" IS 'Campo legado. Las nuevas operaciones guardan otros gastos en other_costs_pen.';



COMMENT ON COLUMN "public"."purchases"."shipping_cost_pen" IS 'Transporte/flete de la compra expresado siempre en soles peruanos (PEN), independientemente de la moneda de los productos.';



COMMENT ON COLUMN "public"."purchases"."other_costs_pen" IS 'Otros gastos asociados a la compra expresados siempre en soles peruanos (PEN), independientemente de la moneda de los productos.';



CREATE OR REPLACE VIEW "public"."purchase_financial_summary" WITH ("security_invoker"='true') AS
 SELECT "p"."business_id",
    "p"."id" AS "purchase_id",
    "p"."status",
    "p"."purchase_date",
    "p"."document_number",
    "p"."supplier_id",
    "p"."original_currency_code",
    "p"."original_subtotal",
    "p"."exchange_rate",
    "p"."exchange_rate_date",
    "p"."shipping_cost",
    "p"."other_costs",
    "p"."allocated_shipping_pen",
    "p"."allocated_other_costs_pen",
    "p"."landed_total_pen",
    ("count"("pi"."id"))::integer AS "item_count",
    (COALESCE("sum"((("pi"."quantity")::numeric * "pi"."original_unit_cost")) FILTER (WHERE ("pi"."original_unit_cost" IS NOT NULL)), (0)::numeric))::numeric(14,2) AS "line_subtotal_original",
    ("count"(*) FILTER (WHERE (("pi"."id" IS NOT NULL) AND ("pi"."landed_unit_cost_pen" IS NULL))))::integer AS "lines_missing_landed_cost",
    (COALESCE("sum"((("pi"."quantity")::numeric * "pi"."landed_unit_cost_pen")) FILTER (WHERE ("pi"."landed_unit_cost_pen" IS NOT NULL)), (0)::numeric))::numeric(14,2) AS "lines_landed_total_pen",
        CASE
            WHEN ("p"."landed_total_pen" IS NULL) THEN NULL::numeric
            ELSE (("p"."landed_total_pen" - COALESCE("sum"((("pi"."quantity")::numeric * "pi"."landed_unit_cost_pen")) FILTER (WHERE ("pi"."landed_unit_cost_pen" IS NOT NULL)), (0)::numeric)))::numeric(14,2)
        END AS "landed_total_difference_pen",
    "p"."shipping_cost_pen",
    "p"."other_costs_pen"
   FROM ("public"."purchases" "p"
     LEFT JOIN "public"."purchase_items" "pi" ON ((("pi"."business_id" = "p"."business_id") AND ("pi"."purchase_id" = "p"."id"))))
  GROUP BY "p"."business_id", "p"."id", "p"."status", "p"."purchase_date", "p"."document_number", "p"."supplier_id", "p"."original_currency_code", "p"."original_subtotal", "p"."exchange_rate", "p"."exchange_rate_date", "p"."shipping_cost", "p"."other_costs", "p"."allocated_shipping_pen", "p"."allocated_other_costs_pen", "p"."landed_total_pen", "p"."shipping_cost_pen", "p"."other_costs_pen";


ALTER VIEW "public"."purchase_financial_summary" OWNER TO "postgres";


COMMENT ON VIEW "public"."purchase_financial_summary" IS 'Vista de conciliacion de compras. No reemplaza purchase_totals; expone importes originales y costos aterrizados en PEN sin mezclar monedas.';



CREATE OR REPLACE VIEW "public"."purchase_totals" WITH ("security_invoker"='true') AS
 SELECT "p"."business_id",
    "p"."id" AS "purchase_id",
    "p"."status",
    (COALESCE("sum"("pi"."line_total"), (0)::numeric))::numeric(14,2) AS "subtotal",
    "p"."shipping_cost",
    "p"."other_costs",
    (((COALESCE("sum"("pi"."line_total"), (0)::numeric) + "p"."shipping_cost") + "p"."other_costs"))::numeric(14,2) AS "total_amount"
   FROM ("public"."purchases" "p"
     LEFT JOIN "public"."purchase_items" "pi" ON ((("pi"."business_id" = "p"."business_id") AND ("pi"."purchase_id" = "p"."id"))))
  GROUP BY "p"."business_id", "p"."id", "p"."status", "p"."shipping_cost", "p"."other_costs";


ALTER VIEW "public"."purchase_totals" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."recurring_expense_schedules" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "schedule_code" "text" NOT NULL,
    "description" "text" NOT NULL,
    "category" "text" NOT NULL,
    "amount" numeric(12,2) NOT NULL,
    "currency_code" "text" DEFAULT 'PEN'::"text" NOT NULL,
    "frequency_months" integer DEFAULT 1 NOT NULL,
    "start_date" "date" NOT NULL,
    "next_due_date" "date" NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "recurring_expense_schedules_amount_check" CHECK (("amount" > (0)::numeric)),
    CONSTRAINT "recurring_expense_schedules_currency_code_check" CHECK (("currency_code" = 'PEN'::"text")),
    CONSTRAINT "recurring_expense_schedules_frequency_months_check" CHECK (("frequency_months" > 0))
);


ALTER TABLE "public"."recurring_expense_schedules" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."sale_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "sale_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "quantity" integer NOT NULL,
    "unit_price" numeric(12,2) NOT NULL,
    "unit_cost_snapshot" numeric(12,2) NOT NULL,
    "discount_amount" numeric(12,2) DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "product_name_snapshot" "text",
    "sku_snapshot" "text",
    "cost_status_snapshot" "text",
    "min_sale_price_snapshot" numeric(12,2),
    CONSTRAINT "sale_items_discount_amount_check" CHECK (("discount_amount" >= (0)::numeric)),
    CONSTRAINT "sale_items_quantity_check" CHECK (("quantity" > 0)),
    CONSTRAINT "sale_items_unit_cost_snapshot_check" CHECK (("unit_cost_snapshot" >= (0)::numeric)),
    CONSTRAINT "sale_items_unit_price_check" CHECK (("unit_price" >= (0)::numeric))
);


ALTER TABLE "public"."sale_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."sale_number_counters" (
    "business_id" "uuid" NOT NULL,
    "period_key" "text" NOT NULL,
    "last_number" bigint DEFAULT 0 NOT NULL,
    CONSTRAINT "sale_number_counters_last_number_check" CHECK (("last_number" >= 0))
);


ALTER TABLE "public"."sale_number_counters" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."sales" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "customer_id" "uuid",
    "sale_number" "text",
    "sale_date" timestamp with time zone DEFAULT "now"() NOT NULL,
    "channel" "text" DEFAULT 'facebook_marketplace'::"text" NOT NULL,
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "payment_status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "product_subtotal" numeric(14,2) DEFAULT 0 NOT NULL,
    "discount_amount" numeric(14,2) DEFAULT 0 NOT NULL,
    "total_amount" numeric(14,2) DEFAULT 0 NOT NULL,
    "payment_confirmed_at" timestamp with time zone,
    "notes" "text",
    "created_by" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "import_batch_id" "uuid",
    "source_reference" "text",
    CONSTRAINT "sales_discount_amount_check" CHECK (("discount_amount" >= (0)::numeric)),
    CONSTRAINT "sales_payment_status_check" CHECK (("payment_status" = ANY (ARRAY['pending'::"text", 'confirmed'::"text", 'refunded'::"text"]))),
    CONSTRAINT "sales_product_subtotal_check" CHECK (("product_subtotal" >= (0)::numeric)),
    CONSTRAINT "sales_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'pending_payment'::"text", 'paid'::"text", 'preparing'::"text", 'shipped'::"text", 'delivered'::"text", 'cancelled'::"text"]))),
    CONSTRAINT "sales_total_amount_check" CHECK (("total_amount" >= (0)::numeric))
);


ALTER TABLE "public"."sales" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."suppliers" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "business_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "contact_name" "text",
    "phone" "text",
    "email" "text",
    "address" "text",
    "notes" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."suppliers" OWNER TO "postgres";


ALTER TABLE ONLY "public"."accounts_receivable"
    ADD CONSTRAINT "accounts_receivable_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."accounts_receivable"
    ADD CONSTRAINT "accounts_receivable_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."brands"
    ADD CONSTRAINT "brands_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."brands"
    ADD CONSTRAINT "brands_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."business_settings"
    ADD CONSTRAINT "business_settings_pkey" PRIMARY KEY ("business_id");



ALTER TABLE ONLY "public"."businesses"
    ADD CONSTRAINT "businesses_id_owner_id_key" UNIQUE ("id", "owner_id");



ALTER TABLE ONLY "public"."businesses"
    ADD CONSTRAINT "businesses_owner_id_key" UNIQUE ("owner_id");



ALTER TABLE ONLY "public"."businesses"
    ADD CONSTRAINT "businesses_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."cash_accounts"
    ADD CONSTRAINT "cash_accounts_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."cash_accounts"
    ADD CONSTRAINT "cash_accounts_business_id_name_key" UNIQUE ("business_id", "name");



ALTER TABLE ONLY "public"."cash_accounts"
    ADD CONSTRAINT "cash_accounts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."cash_movements"
    ADD CONSTRAINT "cash_movements_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."cash_movements"
    ADD CONSTRAINT "cash_movements_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."categories"
    ADD CONSTRAINT "categories_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."categories"
    ADD CONSTRAINT "categories_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."customers"
    ADD CONSTRAINT "customers_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."customers"
    ADD CONSTRAINT "customers_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."data_import_batches"
    ADD CONSTRAINT "data_import_batches_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."data_import_batches"
    ADD CONSTRAINT "data_import_batches_business_id_source_key_key" UNIQUE ("business_id", "source_key");



ALTER TABLE ONLY "public"."data_import_batches"
    ADD CONSTRAINT "data_import_batches_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."deliveries"
    ADD CONSTRAINT "deliveries_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."deliveries"
    ADD CONSTRAINT "deliveries_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."expenses"
    ADD CONSTRAINT "expenses_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."expenses"
    ADD CONSTRAINT "expenses_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."inventory_count_items"
    ADD CONSTRAINT "inventory_count_items_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."inventory_count_items"
    ADD CONSTRAINT "inventory_count_items_business_id_inventory_count_id_produc_key" UNIQUE ("business_id", "inventory_count_id", "product_id");



ALTER TABLE ONLY "public"."inventory_count_items"
    ADD CONSTRAINT "inventory_count_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."inventory_counts"
    ADD CONSTRAINT "inventory_counts_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."inventory_counts"
    ADD CONSTRAINT "inventory_counts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."inventory_discrepancies"
    ADD CONSTRAINT "inventory_discrepancies_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."inventory_discrepancies"
    ADD CONSTRAINT "inventory_discrepancies_business_id_source_reference_key" UNIQUE ("business_id", "source_reference");



ALTER TABLE ONLY "public"."inventory_discrepancies"
    ADD CONSTRAINT "inventory_discrepancies_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."product_price_snapshots"
    ADD CONSTRAINT "product_price_snapshots_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."product_price_snapshots"
    ADD CONSTRAINT "product_price_snapshots_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."purchase_items"
    ADD CONSTRAINT "purchase_items_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."purchase_items"
    ADD CONSTRAINT "purchase_items_business_id_purchase_id_product_id_key" UNIQUE ("business_id", "purchase_id", "product_id");



ALTER TABLE ONLY "public"."purchase_items"
    ADD CONSTRAINT "purchase_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."purchases"
    ADD CONSTRAINT "purchases_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."purchases"
    ADD CONSTRAINT "purchases_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."recurring_expense_schedules"
    ADD CONSTRAINT "recurring_expense_schedules_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."recurring_expense_schedules"
    ADD CONSTRAINT "recurring_expense_schedules_business_id_schedule_code_key" UNIQUE ("business_id", "schedule_code");



ALTER TABLE ONLY "public"."recurring_expense_schedules"
    ADD CONSTRAINT "recurring_expense_schedules_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."sale_items"
    ADD CONSTRAINT "sale_items_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."sale_items"
    ADD CONSTRAINT "sale_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."sale_number_counters"
    ADD CONSTRAINT "sale_number_counters_pkey" PRIMARY KEY ("business_id", "period_key");



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_business_id_sale_number_key" UNIQUE ("business_id", "sale_number");



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_business_id_purchase_item_id_key" UNIQUE ("business_id", "purchase_item_id");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."suppliers"
    ADD CONSTRAINT "suppliers_business_id_id_key" UNIQUE ("business_id", "id");



ALTER TABLE ONLY "public"."suppliers"
    ADD CONSTRAINT "suppliers_pkey" PRIMARY KEY ("id");



CREATE UNIQUE INDEX "accounts_receivable_source_ref_uq" ON "public"."accounts_receivable" USING "btree" ("business_id", "source_reference") WHERE ("source_reference" IS NOT NULL);



CREATE UNIQUE INDEX "brands_business_name_unique" ON "public"."brands" USING "btree" ("business_id", "lower"("name"));



CREATE INDEX "cash_movements_business_cash_account_idx" ON "public"."cash_movements" USING "btree" ("business_id", "cash_account_id");



CREATE UNIQUE INDEX "cash_movements_ext_ref_uq" ON "public"."cash_movements" USING "btree" ("business_id", "external_reference") WHERE ("external_reference" IS NOT NULL);



CREATE UNIQUE INDEX "categories_business_name_unique" ON "public"."categories" USING "btree" ("business_id", "lower"("name"));



CREATE UNIQUE INDEX "deliveries_one_per_sale_uq" ON "public"."deliveries" USING "btree" ("business_id", "sale_id");



CREATE UNIQUE INDEX "expenses_source_ref_uq" ON "public"."expenses" USING "btree" ("business_id", "source_reference") WHERE ("source_reference" IS NOT NULL);



CREATE INDEX "inventory_count_items_business_product_idx" ON "public"."inventory_count_items" USING "btree" ("business_id", "product_id");



CREATE UNIQUE INDEX "inventory_counts_one_draft_per_business" ON "public"."inventory_counts" USING "btree" ("business_id") WHERE ("status" = 'draft'::"text");



CREATE INDEX "inventory_discrepancies_business_product_idx" ON "public"."inventory_discrepancies" USING "btree" ("business_id", "product_id");



CREATE INDEX "movements_product_date_idx" ON "public"."stock_movements" USING "btree" ("business_id", "product_id", "created_at");



CREATE INDEX "payments_business_cash_account_idx" ON "public"."payments" USING "btree" ("business_id", "cash_account_id");



CREATE INDEX "payments_business_sale_idx" ON "public"."payments" USING "btree" ("business_id", "sale_id");



CREATE UNIQUE INDEX "product_price_snapshots_source_row_uq" ON "public"."product_price_snapshots" USING "btree" ("business_id", "product_id", "reviewed_on", "source_sheet", "source_row");



CREATE INDEX "products_business_brand_idx" ON "public"."products" USING "btree" ("business_id", "brand_id");



CREATE INDEX "products_business_category_idx" ON "public"."products" USING "btree" ("business_id", "category_id");



CREATE INDEX "products_business_idx" ON "public"."products" USING "btree" ("business_id");



CREATE UNIQUE INDEX "products_business_sku_unique" ON "public"."products" USING "btree" ("business_id", "lower"("sku")) WHERE ("sku" IS NOT NULL);



CREATE INDEX "purchase_items_business_product_idx" ON "public"."purchase_items" USING "btree" ("business_id", "product_id");



CREATE INDEX "purchase_items_purchase_idx" ON "public"."purchase_items" USING "btree" ("business_id", "purchase_id");



CREATE INDEX "purchases_business_supplier_idx" ON "public"."purchases" USING "btree" ("business_id", "supplier_id");



CREATE INDEX "sale_items_business_product_idx" ON "public"."sale_items" USING "btree" ("business_id", "product_id");



CREATE INDEX "sale_items_business_sale_idx" ON "public"."sale_items" USING "btree" ("business_id", "sale_id");



CREATE INDEX "sales_business_customer_idx" ON "public"."sales" USING "btree" ("business_id", "customer_id");



CREATE UNIQUE INDEX "sales_business_source_ref_uq" ON "public"."sales" USING "btree" ("business_id", "source_reference") WHERE ("source_reference" IS NOT NULL);



CREATE INDEX "stock_movements_business_purchase_idx" ON "public"."stock_movements" USING "btree" ("business_id", "purchase_id");



CREATE UNIQUE INDEX "stock_movements_business_source_ref_uq" ON "public"."stock_movements" USING "btree" ("business_id", "source_reference") WHERE ("source_reference" IS NOT NULL);



CREATE OR REPLACE TRIGGER "purchase_items_edit_guard" BEFORE INSERT OR DELETE OR UPDATE ON "public"."purchase_items" FOR EACH ROW EXECUTE FUNCTION "public"."guard_purchase_items"();



CREATE OR REPLACE TRIGGER "purchases_receive_stock" AFTER UPDATE OF "status" ON "public"."purchases" FOR EACH ROW WHEN ((("old"."status" IS DISTINCT FROM "new"."status") AND ("new"."status" = 'received'::"text"))) EXECUTE FUNCTION "public"."receive_purchase_stock"();



CREATE OR REPLACE TRIGGER "purchases_status_guard" BEFORE INSERT OR UPDATE OF "status" ON "public"."purchases" FOR EACH ROW EXECUTE FUNCTION "public"."guard_purchase_status"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."brands" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."businesses" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."categories" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."products" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."purchases" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."suppliers" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



ALTER TABLE ONLY "public"."accounts_receivable"
    ADD CONSTRAINT "accounts_receivable_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."accounts_receivable"
    ADD CONSTRAINT "accounts_receivable_business_id_import_batch_id_fkey" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."brands"
    ADD CONSTRAINT "brands_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."business_settings"
    ADD CONSTRAINT "business_settings_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."businesses"
    ADD CONSTRAINT "businesses_owner_id_fkey" FOREIGN KEY ("owner_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cash_accounts"
    ADD CONSTRAINT "cash_accounts_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cash_movements"
    ADD CONSTRAINT "cash_movements_business_id_cash_account_id_fkey" FOREIGN KEY ("business_id", "cash_account_id") REFERENCES "public"."cash_accounts"("business_id", "id");



ALTER TABLE ONLY "public"."cash_movements"
    ADD CONSTRAINT "cash_movements_business_id_import_batch_id_fkey" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."cash_movements"
    ADD CONSTRAINT "cash_movements_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."categories"
    ADD CONSTRAINT "categories_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."customers"
    ADD CONSTRAINT "customers_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."data_import_batches"
    ADD CONSTRAINT "data_import_batches_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."deliveries"
    ADD CONSTRAINT "deliveries_business_id_sale_id_fkey" FOREIGN KEY ("business_id", "sale_id") REFERENCES "public"."sales"("business_id", "id");



ALTER TABLE ONLY "public"."expenses"
    ADD CONSTRAINT "expenses_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."expenses"
    ADD CONSTRAINT "expenses_business_id_import_batch_id_fkey" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."expenses"
    ADD CONSTRAINT "expenses_business_id_recurring_schedule_id_fkey" FOREIGN KEY ("business_id", "recurring_schedule_id") REFERENCES "public"."recurring_expense_schedules"("business_id", "id");



ALTER TABLE ONLY "public"."inventory_count_items"
    ADD CONSTRAINT "inventory_count_items_business_id_inventory_count_id_fkey" FOREIGN KEY ("business_id", "inventory_count_id") REFERENCES "public"."inventory_counts"("business_id", "id");



ALTER TABLE ONLY "public"."inventory_count_items"
    ADD CONSTRAINT "inventory_count_items_business_id_product_id_fkey" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."inventory_counts"
    ADD CONSTRAINT "inventory_counts_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."inventory_counts"
    ADD CONSTRAINT "inventory_counts_completed_by_fkey" FOREIGN KEY ("completed_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."inventory_counts"
    ADD CONSTRAINT "inventory_counts_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."inventory_discrepancies"
    ADD CONSTRAINT "inventory_discrepancies_business_id_import_batch_id_fkey" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."inventory_discrepancies"
    ADD CONSTRAINT "inventory_discrepancies_business_id_product_id_fkey" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "movements_product_fk" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "movements_purchase_fk" FOREIGN KEY ("business_id", "purchase_id") REFERENCES "public"."purchases"("business_id", "id");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "movements_purchase_item_fk" FOREIGN KEY ("business_id", "purchase_item_id") REFERENCES "public"."purchase_items"("business_id", "id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_business_id_sale_id_fkey" FOREIGN KEY ("business_id", "sale_id") REFERENCES "public"."sales"("business_id", "id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_cash_account_business_fk" FOREIGN KEY ("business_id", "cash_account_id") REFERENCES "public"."cash_accounts"("business_id", "id");



ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_verified_by_fkey" FOREIGN KEY ("verified_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."product_price_snapshots"
    ADD CONSTRAINT "product_price_snapshots_business_id_import_batch_id_fkey" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."product_price_snapshots"
    ADD CONSTRAINT "product_price_snapshots_business_id_product_id_fkey" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_brand_fk" FOREIGN KEY ("business_id", "brand_id") REFERENCES "public"."brands"("business_id", "id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_category_fk" FOREIGN KEY ("business_id", "category_id") REFERENCES "public"."categories"("business_id", "id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_import_batch_fk" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."purchase_items"
    ADD CONSTRAINT "purchase_items_product_fk" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."purchase_items"
    ADD CONSTRAINT "purchase_items_purchase_fk" FOREIGN KEY ("business_id", "purchase_id") REFERENCES "public"."purchases"("business_id", "id");



ALTER TABLE ONLY "public"."purchases"
    ADD CONSTRAINT "purchases_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."purchases"
    ADD CONSTRAINT "purchases_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."purchases"
    ADD CONSTRAINT "purchases_supplier_fk" FOREIGN KEY ("business_id", "supplier_id") REFERENCES "public"."suppliers"("business_id", "id");



ALTER TABLE ONLY "public"."recurring_expense_schedules"
    ADD CONSTRAINT "recurring_expense_schedules_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."sale_items"
    ADD CONSTRAINT "sale_items_business_id_product_id_fkey" FOREIGN KEY ("business_id", "product_id") REFERENCES "public"."products"("business_id", "id");



ALTER TABLE ONLY "public"."sale_items"
    ADD CONSTRAINT "sale_items_business_id_sale_id_fkey" FOREIGN KEY ("business_id", "sale_id") REFERENCES "public"."sales"("business_id", "id");



ALTER TABLE ONLY "public"."sale_number_counters"
    ADD CONSTRAINT "sale_number_counters_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_business_id_customer_id_fkey" FOREIGN KEY ("business_id", "customer_id") REFERENCES "public"."customers"("business_id", "id");



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."sales"
    ADD CONSTRAINT "sales_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "auth"."users"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_import_batch_fk" FOREIGN KEY ("business_id", "import_batch_id") REFERENCES "public"."data_import_batches"("business_id", "id");



ALTER TABLE ONLY "public"."suppliers"
    ADD CONSTRAINT "suppliers_business_id_fkey" FOREIGN KEY ("business_id") REFERENCES "public"."businesses"("id") ON DELETE CASCADE;



ALTER TABLE "public"."accounts_receivable" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "accounts_receivable_select_owner" ON "public"."accounts_receivable" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("accounts_receivable"."business_id") AS "owns_business"));



ALTER TABLE "public"."brands" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "brands_owner_access" ON "public"."brands" TO "authenticated" USING (( SELECT "public"."owns_business"("brands"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("brands"."business_id") AS "owns_business"));



ALTER TABLE "public"."business_settings" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "business_settings_select_owner" ON "public"."business_settings" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("business_settings"."business_id") AS "owns_business"));



ALTER TABLE "public"."businesses" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "businesses_insert_own" ON "public"."businesses" FOR INSERT TO "authenticated" WITH CHECK (("owner_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "businesses_select_own" ON "public"."businesses" FOR SELECT TO "authenticated" USING (("owner_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "businesses_update_own" ON "public"."businesses" FOR UPDATE TO "authenticated" USING (("owner_id" = ( SELECT "auth"."uid"() AS "uid"))) WITH CHECK (("owner_id" = ( SELECT "auth"."uid"() AS "uid")));



ALTER TABLE "public"."cash_accounts" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "cash_accounts_insert_owner" ON "public"."cash_accounts" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("cash_accounts"."business_id") AS "owns_business"));



CREATE POLICY "cash_accounts_select_owner" ON "public"."cash_accounts" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("cash_accounts"."business_id") AS "owns_business"));



CREATE POLICY "cash_accounts_update_owner" ON "public"."cash_accounts" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("cash_accounts"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("cash_accounts"."business_id") AS "owns_business"));



ALTER TABLE "public"."cash_movements" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "cash_movements_select_owner" ON "public"."cash_movements" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("cash_movements"."business_id") AS "owns_business"));



ALTER TABLE "public"."categories" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "categories_owner_access" ON "public"."categories" TO "authenticated" USING (( SELECT "public"."owns_business"("categories"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("categories"."business_id") AS "owns_business"));



ALTER TABLE "public"."customers" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "customers_insert_owner" ON "public"."customers" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("customers"."business_id") AS "owns_business"));



CREATE POLICY "customers_select_owner" ON "public"."customers" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("customers"."business_id") AS "owns_business"));



CREATE POLICY "customers_update_owner" ON "public"."customers" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("customers"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("customers"."business_id") AS "owns_business"));



ALTER TABLE "public"."data_import_batches" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "data_import_batches_select_owner" ON "public"."data_import_batches" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("data_import_batches"."business_id") AS "owns_business"));



ALTER TABLE "public"."deliveries" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "deliveries_insert_owner" ON "public"."deliveries" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("deliveries"."business_id") AS "owns_business"));



CREATE POLICY "deliveries_select_owner" ON "public"."deliveries" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("deliveries"."business_id") AS "owns_business"));



CREATE POLICY "deliveries_update_owner" ON "public"."deliveries" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("deliveries"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("deliveries"."business_id") AS "owns_business"));



ALTER TABLE "public"."expenses" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "expenses_select_owner" ON "public"."expenses" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("expenses"."business_id") AS "owns_business"));



ALTER TABLE "public"."inventory_count_items" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "inventory_count_items_select_owner" ON "public"."inventory_count_items" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("inventory_count_items"."business_id") AS "owns_business"));



CREATE POLICY "inventory_count_items_update_draft" ON "public"."inventory_count_items" FOR UPDATE TO "authenticated" USING ((( SELECT "public"."owns_business"("inventory_count_items"."business_id") AS "owns_business") AND (EXISTS ( SELECT 1
   FROM "public"."inventory_counts" "ic"
  WHERE (("ic"."business_id" = "inventory_count_items"."business_id") AND ("ic"."id" = "inventory_count_items"."inventory_count_id") AND ("ic"."status" = 'draft'::"text")))))) WITH CHECK ((( SELECT "public"."owns_business"("inventory_count_items"."business_id") AS "owns_business") AND (EXISTS ( SELECT 1
   FROM "public"."inventory_counts" "ic"
  WHERE (("ic"."business_id" = "inventory_count_items"."business_id") AND ("ic"."id" = "inventory_count_items"."inventory_count_id") AND ("ic"."status" = 'draft'::"text"))))));



ALTER TABLE "public"."inventory_counts" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "inventory_counts_insert_owner" ON "public"."inventory_counts" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("inventory_counts"."business_id") AS "owns_business"));



CREATE POLICY "inventory_counts_select_owner" ON "public"."inventory_counts" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("inventory_counts"."business_id") AS "owns_business"));



CREATE POLICY "inventory_counts_update_owner" ON "public"."inventory_counts" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("inventory_counts"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("inventory_counts"."business_id") AS "owns_business"));



ALTER TABLE "public"."inventory_discrepancies" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "inventory_discrepancies_select_owner" ON "public"."inventory_discrepancies" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("inventory_discrepancies"."business_id") AS "owns_business"));



CREATE POLICY "inventory_discrepancies_update_owner" ON "public"."inventory_discrepancies" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("inventory_discrepancies"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("inventory_discrepancies"."business_id") AS "owns_business"));



ALTER TABLE "public"."payments" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "payments_select_owner" ON "public"."payments" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("payments"."business_id") AS "owns_business"));



ALTER TABLE "public"."product_price_snapshots" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "product_price_snapshots_select_owner" ON "public"."product_price_snapshots" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("product_price_snapshots"."business_id") AS "owns_business"));



ALTER TABLE "public"."products" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "products_owner_access" ON "public"."products" TO "authenticated" USING (( SELECT "public"."owns_business"("products"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("products"."business_id") AS "owns_business"));



ALTER TABLE "public"."purchase_items" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "purchase_items_owner_access" ON "public"."purchase_items" TO "authenticated" USING (( SELECT "public"."owns_business"("purchase_items"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("purchase_items"."business_id") AS "owns_business"));



ALTER TABLE "public"."purchases" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "purchases_owner_access" ON "public"."purchases" TO "authenticated" USING (( SELECT "public"."owns_business"("purchases"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("purchases"."business_id") AS "owns_business"));



ALTER TABLE "public"."recurring_expense_schedules" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "recurring_expense_schedules_insert_owner" ON "public"."recurring_expense_schedules" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("recurring_expense_schedules"."business_id") AS "owns_business"));



CREATE POLICY "recurring_expense_schedules_select_owner" ON "public"."recurring_expense_schedules" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("recurring_expense_schedules"."business_id") AS "owns_business"));



CREATE POLICY "recurring_expense_schedules_update_owner" ON "public"."recurring_expense_schedules" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("recurring_expense_schedules"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("recurring_expense_schedules"."business_id") AS "owns_business"));



ALTER TABLE "public"."sale_items" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "sale_items_insert_owner" ON "public"."sale_items" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("sale_items"."business_id") AS "owns_business"));



CREATE POLICY "sale_items_select_owner" ON "public"."sale_items" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("sale_items"."business_id") AS "owns_business"));



CREATE POLICY "sale_items_update_owner" ON "public"."sale_items" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("sale_items"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("sale_items"."business_id") AS "owns_business"));



ALTER TABLE "public"."sale_number_counters" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."sales" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "sales_insert_owner" ON "public"."sales" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("sales"."business_id") AS "owns_business"));



CREATE POLICY "sales_select_owner" ON "public"."sales" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("sales"."business_id") AS "owns_business"));



CREATE POLICY "sales_update_owner" ON "public"."sales" FOR UPDATE TO "authenticated" USING (( SELECT "public"."owns_business"("sales"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("sales"."business_id") AS "owns_business"));



ALTER TABLE "public"."stock_movements" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "stock_movements_insert_own" ON "public"."stock_movements" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."owns_business"("stock_movements"."business_id") AS "owns_business"));



CREATE POLICY "stock_movements_select_own" ON "public"."stock_movements" FOR SELECT TO "authenticated" USING (( SELECT "public"."owns_business"("stock_movements"."business_id") AS "owns_business"));



ALTER TABLE "public"."suppliers" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "suppliers_owner_access" ON "public"."suppliers" TO "authenticated" USING (( SELECT "public"."owns_business"("suppliers"."business_id") AS "owns_business")) WITH CHECK (( SELECT "public"."owns_business"("suppliers"."business_id") AS "owns_business"));



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



REVOKE ALL ON FUNCTION "public"."add_purchase_item"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."add_purchase_item"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."add_purchase_item"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."add_sale_item"("p_business_id" "uuid", "p_sale_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_unit_price" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."add_sale_item"("p_business_id" "uuid", "p_sale_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_unit_price" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."add_sale_item"("p_business_id" "uuid", "p_sale_id" "uuid", "p_product_id" "uuid", "p_quantity" integer, "p_unit_price" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancel_expense_record"("p_business_id" "uuid", "p_expense_id" "uuid", "p_reason" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_expense_record"("p_business_id" "uuid", "p_expense_id" "uuid", "p_reason" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_expense_record"("p_business_id" "uuid", "p_expense_id" "uuid", "p_reason" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancel_purchase_draft"("p_business_id" "uuid", "p_purchase_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_purchase_draft"("p_business_id" "uuid", "p_purchase_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_purchase_draft"("p_business_id" "uuid", "p_purchase_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancel_sale_draft"("p_business_id" "uuid", "p_sale_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_sale_draft"("p_business_id" "uuid", "p_sale_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_sale_draft"("p_business_id" "uuid", "p_sale_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."complete_inventory_count"("p_business_id" "uuid", "p_count_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."confirm_expense_payment"("p_business_id" "uuid", "p_expense_id" "uuid", "p_cash_account_id" "uuid", "p_payment_method" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirm_expense_payment"("p_business_id" "uuid", "p_expense_id" "uuid", "p_cash_account_id" "uuid", "p_payment_method" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."confirm_expense_payment"("p_business_id" "uuid", "p_expense_id" "uuid", "p_cash_account_id" "uuid", "p_payment_method" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."confirm_sale_delivery"("p_business_id" "uuid", "p_delivery_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."confirm_sale_payment"("p_business_id" "uuid", "p_payment_id" "uuid", "p_cash_account_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_expense_record"("p_business_id" "uuid", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_expense_date" "date", "p_due_date" "date", "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_expense_record"("p_business_id" "uuid", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_expense_date" "date", "p_due_date" "date", "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_expense_record"("p_business_id" "uuid", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_expense_date" "date", "p_due_date" "date", "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_model_name" "text", "p_color" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_manufacturer_sku" "text", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_condition_status" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_model_name" "text", "p_color" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_manufacturer_sku" "text", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_condition_status" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_product_catalog_item"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_model_name" "text", "p_color" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_manufacturer_sku" "text", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_condition_status" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_product_with_stock"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_initial_stock" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_product_with_stock"("p_business_id" "uuid", "p_name" "text", "p_sku" "text", "p_description" "text", "p_brand_id" "uuid", "p_category_id" "uuid", "p_cost_price" numeric, "p_sale_price" numeric, "p_offer_price" numeric, "p_min_sale_price" numeric, "p_minimum_stock" integer, "p_initial_stock" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_purchase_draft"("p_business_id" "uuid", "p_supplier_id" "uuid", "p_document_number" "text", "p_purchase_date" "date", "p_original_currency_code" "text", "p_exchange_rate" numeric, "p_exchange_rate_date" "date", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_recurring_expense_schedule"("p_business_id" "uuid", "p_schedule_code" "text", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_frequency_months" integer, "p_start_date" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_recurring_expense_schedule"("p_business_id" "uuid", "p_schedule_code" "text", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_frequency_months" integer, "p_start_date" "date") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_recurring_expense_schedule"("p_business_id" "uuid", "p_schedule_code" "text", "p_description" "text", "p_category" "text", "p_amount" numeric, "p_frequency_months" integer, "p_start_date" "date") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_sale_draft"("p_business_id" "uuid", "p_customer_id" "uuid", "p_channel" "text", "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_sale_draft"("p_business_id" "uuid", "p_customer_id" "uuid", "p_channel" "text", "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_sale_draft"("p_business_id" "uuid", "p_customer_id" "uuid", "p_channel" "text", "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_or_archive_product"("p_business_id" "uuid", "p_product_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."generate_due_recurring_expenses"("p_business_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."generate_due_recurring_expenses"("p_business_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."generate_due_recurring_expenses"("p_business_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."guard_purchase_items"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."guard_purchase_status"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."mark_sale_preparing"("p_business_id" "uuid", "p_sale_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."mark_sale_preparing"("p_business_id" "uuid", "p_sale_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."mark_sale_preparing"("p_business_id" "uuid", "p_sale_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."owns_business"("target_business_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."owns_business"("target_business_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."owns_business"("target_business_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."receive_purchase"("p_business_id" "uuid", "p_purchase_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."receive_purchase_stock"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."register_sale_payment"("p_business_id" "uuid", "p_sale_id" "uuid", "p_amount" numeric, "p_payment_method" "text", "p_reference" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."register_sale_payment"("p_business_id" "uuid", "p_sale_id" "uuid", "p_amount" numeric, "p_payment_method" "text", "p_reference" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."register_sale_payment"("p_business_id" "uuid", "p_sale_id" "uuid", "p_amount" numeric, "p_payment_method" "text", "p_reference" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."remove_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."remove_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."remove_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."remove_sale_item"("p_business_id" "uuid", "p_sale_item_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."remove_sale_item"("p_business_id" "uuid", "p_sale_item_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."remove_sale_item"("p_business_id" "uuid", "p_sale_item_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."restore_product_catalog_item"("p_business_id" "uuid", "p_product_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."restore_product_catalog_item"("p_business_id" "uuid", "p_product_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."restore_product_catalog_item"("p_business_id" "uuid", "p_product_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."save_sale_delivery"("p_business_id" "uuid", "p_sale_id" "uuid", "p_recipient_name" "text", "p_recipient_phone" "text", "p_delivery_address" "text", "p_address_reference" "text", "p_delivery_cost" numeric, "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_inventory_count_item"("p_business_id" "uuid", "p_count_id" "uuid", "p_product_id" "uuid", "p_counted_quantity" integer, "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_inventory_count_item"("p_business_id" "uuid", "p_count_id" "uuid", "p_product_id" "uuid", "p_counted_quantity" integer, "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_inventory_count_item"("p_business_id" "uuid", "p_count_id" "uuid", "p_product_id" "uuid", "p_counted_quantity" integer, "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_recurring_expense_schedule_active"("p_business_id" "uuid", "p_schedule_id" "uuid", "p_is_active" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_recurring_expense_schedule_active"("p_business_id" "uuid", "p_schedule_id" "uuid", "p_is_active" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_recurring_expense_schedule_active"("p_business_id" "uuid", "p_schedule_id" "uuid", "p_is_active" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_sale_discount"("p_business_id" "uuid", "p_sale_id" "uuid", "p_discount_amount" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_sale_discount"("p_business_id" "uuid", "p_sale_id" "uuid", "p_discount_amount" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_sale_discount"("p_business_id" "uuid", "p_sale_id" "uuid", "p_discount_amount" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_updated_at"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."start_inventory_count"("p_business_id" "uuid", "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."submit_sale_for_payment"("p_business_id" "uuid", "p_sale_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."submit_sale_for_payment"("p_business_id" "uuid", "p_sale_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."submit_sale_for_payment"("p_business_id" "uuid", "p_sale_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_purchase_draft_costs"("p_business_id" "uuid", "p_purchase_id" "uuid", "p_shipping_cost" numeric, "p_other_costs" numeric, "p_notes" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_purchase_item"("p_business_id" "uuid", "p_purchase_item_id" "uuid", "p_quantity" integer, "p_original_unit_cost" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_sale_delivery_status"("p_business_id" "uuid", "p_delivery_id" "uuid", "p_delivery_status" "text", "p_driver_reference" "text", "p_notes" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_sale_delivery_status"("p_business_id" "uuid", "p_delivery_id" "uuid", "p_delivery_status" "text", "p_driver_reference" "text", "p_notes" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_sale_delivery_status"("p_business_id" "uuid", "p_delivery_id" "uuid", "p_delivery_status" "text", "p_driver_reference" "text", "p_notes" "text") TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."accounts_receivable" TO "authenticated";
GRANT ALL ON TABLE "public"."accounts_receivable" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."brands" TO "authenticated";
GRANT ALL ON TABLE "public"."brands" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."business_settings" TO "authenticated";
GRANT ALL ON TABLE "public"."business_settings" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."businesses" TO "authenticated";
GRANT ALL ON TABLE "public"."businesses" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."cash_accounts" TO "authenticated";
GRANT ALL ON TABLE "public"."cash_accounts" TO "service_role";



GRANT ALL ON TABLE "public"."cash_movements" TO "service_role";
GRANT SELECT ON TABLE "public"."cash_movements" TO "authenticated";



GRANT ALL ON TABLE "public"."cash_account_balances" TO "service_role";
GRANT SELECT ON TABLE "public"."cash_account_balances" TO "authenticated";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."categories" TO "authenticated";
GRANT ALL ON TABLE "public"."categories" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."customers" TO "authenticated";
GRANT ALL ON TABLE "public"."customers" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."data_import_batches" TO "authenticated";
GRANT ALL ON TABLE "public"."data_import_batches" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."deliveries" TO "authenticated";
GRANT ALL ON TABLE "public"."deliveries" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."expenses" TO "authenticated";
GRANT ALL ON TABLE "public"."expenses" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."inventory_count_items" TO "authenticated";
GRANT ALL ON TABLE "public"."inventory_count_items" TO "service_role";



GRANT UPDATE("counted_quantity") ON TABLE "public"."inventory_count_items" TO "authenticated";



GRANT UPDATE("notes") ON TABLE "public"."inventory_count_items" TO "authenticated";



GRANT SELECT,MAINTAIN ON TABLE "public"."inventory_counts" TO "authenticated";
GRANT ALL ON TABLE "public"."inventory_counts" TO "service_role";



GRANT SELECT,MAINTAIN,UPDATE ON TABLE "public"."inventory_discrepancies" TO "authenticated";
GRANT ALL ON TABLE "public"."inventory_discrepancies" TO "service_role";



GRANT ALL ON TABLE "public"."payments" TO "service_role";
GRANT SELECT ON TABLE "public"."payments" TO "authenticated";



GRANT SELECT,MAINTAIN ON TABLE "public"."product_price_snapshots" TO "authenticated";
GRANT ALL ON TABLE "public"."product_price_snapshots" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."products" TO "authenticated";
GRANT ALL ON TABLE "public"."products" TO "service_role";



GRANT ALL ON TABLE "public"."stock_movements" TO "service_role";
GRANT SELECT ON TABLE "public"."stock_movements" TO "authenticated";



GRANT SELECT,INSERT,DELETE,MAINTAIN,UPDATE ON TABLE "public"."product_stock" TO "authenticated";
GRANT ALL ON TABLE "public"."product_stock" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."purchase_items" TO "authenticated";
GRANT ALL ON TABLE "public"."purchase_items" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."purchases" TO "authenticated";
GRANT ALL ON TABLE "public"."purchases" TO "service_role";



GRANT SELECT,INSERT,DELETE,MAINTAIN,UPDATE ON TABLE "public"."purchase_financial_summary" TO "authenticated";
GRANT ALL ON TABLE "public"."purchase_financial_summary" TO "service_role";



GRANT INSERT,DELETE,MAINTAIN,UPDATE ON TABLE "public"."purchase_totals" TO "authenticated";
GRANT ALL ON TABLE "public"."purchase_totals" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."recurring_expense_schedules" TO "authenticated";
GRANT ALL ON TABLE "public"."recurring_expense_schedules" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."sale_items" TO "authenticated";
GRANT ALL ON TABLE "public"."sale_items" TO "service_role";



GRANT ALL ON TABLE "public"."sale_number_counters" TO "service_role";



GRANT SELECT,MAINTAIN ON TABLE "public"."sales" TO "authenticated";
GRANT ALL ON TABLE "public"."sales" TO "service_role";



GRANT SELECT,INSERT,MAINTAIN,UPDATE ON TABLE "public"."suppliers" TO "authenticated";
GRANT ALL ON TABLE "public"."suppliers" TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";
