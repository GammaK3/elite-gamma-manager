# ELITE GAMMA Manager

Aplicación Next.js para la gestión comercial, compras, inventario, ventas y finanzas de ELITE GAMMA. La aplicación usa Supabase Auth y PostgreSQL; la clave pública de Supabase se utiliza en el navegador y los permisos se aplican en PostgreSQL con RLS y funciones RPC.

## Requisitos y configuración local

- Node.js compatible con Next.js 16.
- npm (usa `package-lock.json`).
- Para la base local: Supabase CLI y Docker Desktop.

Instala dependencias con `npm ci` y crea `.env.local` a partir de `.env.example`. Configura `NEXT_PUBLIC_SUPABASE_URL` y una clave `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` pública. La clave `anon` heredada solo se admite por compatibilidad. Nunca uses una clave `service_role` o `secret` en una variable `NEXT_PUBLIC_`.

Comandos de desarrollo y validación:

```bash
npm run dev
npx tsc --noEmit
npm run lint
npm run build
```

En PowerShell, usa `npx.cmd` si la política local bloquea los scripts `npx.ps1`.

## Módulos

- Panel general: indicadores de caja, ventas, existencias y costos FIFO.
- Catálogo: productos, categorías y marcas.
- Inventario: existencias, capas de costo, movimientos y conteos.
- Compras: borradores, proveedores, líneas de productos, gastos de adquisición y recepción.
- Ventas y pedidos: venta, pagos, preparación y entrega.
- Clientes y proveedores.
- Finanzas: cuentas de caja, gastos operativos y cuentas por cobrar.
- Reportes: actividad comercial y costos de ventas calculados por FIFO.
- Configuración del negocio y políticas operativas.

Las páginas interactivas están bajo `src/app`; componentes compartidos están en `src/components`, y las sesiones y tipos de Supabase en `src/lib/supabase`.

## Reglas de inventario y costos

- La recepción de una compra se ejecuta mediante `receive_purchase` dentro de una transacción de PostgreSQL. Valida el negocio y el borrador, calcula los costos aterrizados, bloquea la compra y genera movimientos de entrada.
- El costo de cada producto se convierte desde la moneda original usando el tipo de cambio guardado en la compra.
- Los gastos directamente atribuibles a la compra se registran en PEN y se distribuyen entre las líneas en proporción a su valor original; si el subtotal original es cero, la distribución usa las cantidades. Los costos unitarios se redondean a dos decimales.
- Las compras nuevas guardan los gastos desglosados en `purchase_expenses`. Los campos históricos `shipping_cost_pen` y `other_costs_pen` se conservan y siguen incluidos al recibir borradores antiguos. No registres de nuevo esos mismos importes en `purchase_expenses`.
- La salida de ventas consume capas de inventario en orden FIFO. Los costos ya asignados a ventas no se reescriben automáticamente. Las revisiones de costos pasan por el RPC auditado `review_inventory_cost_layer` y conservan justificación e historial.
- Publicidad, servicios, suscripciones y administración son gastos operativos; no se agregan al costo del inventario. Gastos de entrega y comisiones son costos de venta.
- El respaldo de costo puede quedar pendiente o documentado al registrar una compra. El estado verificado requiere el flujo de revisión con justificación.

## Supabase y seguridad

La aplicación consulta datos con `supabase-js` y la sesión de Auth. Las funciones que reciben un `business_id` deben comprobar la propiedad del negocio en el servidor; las tablas expuestas usan grants mínimos y RLS. `purchase_expenses` permite acceso solo al propietario autenticado y solo mientras la compra asociada permanece en borrador. La recepción bloquea los gastos en la misma transacción.

Las migraciones de `supabase/migrations` son incrementales y dependen de un esquema base que ya existe. `supabase/recovery/remote_public_schema.sql` es una instantánea de recuperación, no una migración inicial. No ejecutes `supabase db reset` sobre una base vacía hasta que se establezca un flujo local reproducible que restaure ese esquema base sin convertirlo en una migración pendiente para el proyecto remoto.

Las pruebas SQL están en `supabase/tests`. Requieren un Supabase local iniciado y un esquema base compatible con las migraciones. No vincules estas pruebas a producción. No se deben aplicar migraciones remotas desde el flujo de desarrollo.

## Validaciones del proyecto

- TypeScript: `npx tsc --noEmit`
- Linter: `npm run lint`
- Build: `npm run build`
- Pruebas SQL: archivos pgTAP de `supabase/tests` (requieren Docker, Supabase CLI y el esquema base local).
