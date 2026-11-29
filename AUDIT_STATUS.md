# Estado de auditorÃ­a â€” Elite Gamma Manager

Fecha de revisiÃ³n: 2026-11-27

Se continuÃ³ sobre el Ã¡rbol existente y se conservaron sus modificaciones. Esta fase no consultÃ³ ni modificÃ³ Supabase remoto, no ejecutÃ³ `db push`, `db reset` ni `migration repair`, y no cambiÃ³ datos ni credenciales.

## Resumen de la fase 2

| Ãrea | Estado | Evidencia |
| --- | --- | --- |
| CompilaciÃ³n TypeScript | **CORREGIDA Y VERIFICADA** | `npx.cmd tsc --noEmit` terminÃ³ con cÃ³digo 0 y sin salida. |
| ESLint | **CORREGIDA Y VERIFICADA** | `npm.cmd run lint` terminÃ³ con cÃ³digo 0, sin errores ni advertencias. |
| Build Next.js | **CORREGIDA Y VERIFICADA** | `npm.cmd run build` terminÃ³ con cÃ³digo 0; generÃ³ las rutas de la aplicaciÃ³n. |
| Diff de migraciÃ³n FIFO | **CORREGIDA SIN PRUEBA COMPLETA** | `git diff --no-index` comparÃ³ el archivo actual con la copia histÃ³rica. Se detallan las diferencias abajo. |
| Historial de migraciones en PostgreSQL local | **BLOQUEADA** | No hay Docker/Podman, servidor PostgreSQL ni puertos locales del stack abiertos; no se pudo consultar `supabase_migrations.schema_migrations`. |
| pgTAP | **BLOQUEADA** | CLI disponible y documenta `supabase test db`; el stack local no estÃ¡ disponible. No se ejecutaron ni se reportan resultados SQL. |
| Baseline reproducible | **PENDIENTE** | El snapshot es un volcado de esquema ya poblado y no estÃ¡ demostrado que sea anterior a todas las migraciones. No se convirtiÃ³ a migraciÃ³n ni se aplicÃ³. |
| Pruebas funcionales de interfaz | **PENDIENTE** | El build comprueba compilaciÃ³n, no clics, guardado, filtros, permisos ni aislamiento en navegador. |

## RevisiÃ³n de la migraciÃ³n FIFO e historial

Comando de comparaciÃ³n ejecutado:

```powershell
git -c safe.directory=C:/Users/daniv/elite-gamma-manager diff --no-index -- supabase/recovery/migration_hold_20261125/20261125192035_fifo_perpetual_inventory.sql supabase/migrations/20261125192035_fifo_perpetual_inventory.sql
```

Resultado: la migraciÃ³n de trabajo difiere de la copia histÃ³rica en estos cambios visibles:

- `add_purchase_item`: rechaza `NULL` y limita `p_cost_status` a `pending_review` o `documented`; la copia histÃ³rica tambiÃ©n admitÃ­a `verified`.
- Se aÃ±ade `REVOKE ALL ON FUNCTION public.receive_purchase_stock() FROM PUBLIC, anon, authenticated`.
- Se aÃ±adiÃ³ una lÃ­nea en blanco antes de una revocaciÃ³n de permisos; no cambia el comportamiento.

La migraciÃ³n FIFO contiene ademÃ¡s cambios previos no incluidos en la copia histÃ³rica de hold. No se restaurÃ³ el archivo histÃ³rico ni se creÃ³ otra migraciÃ³n: la consulta del historial local es imposible en este entorno y no hay evidencia verificable de si el identificador `20261125192035` fue aplicado en alguna base que deba conservarse. Alterar ahora el archivo puede dejar divergente una base ya migrada; crear una migraciÃ³n nueva a ciegas puede duplicar funciones u objetos. La decisiÃ³n queda registrada antes de cualquier modificaciÃ³n de migraciones: **no modificar historial ni archivos SQL hasta poder comprobar el historial de la base local prevista**.

Comprobaciones locales realizadas:

- `npx.cmd supabase --version` con `$env:SUPABASE_TELEMETRY_DISABLED='1'`: `3.4.0`.
- `npx.cmd supabase status`: no pudo inspeccionar el stack; informÃ³ que `docker` no existe y que tampoco encontrÃ³ Podman. No mostrÃ³ estado de base. La CLI pudo mostrar metadatos de configuraciÃ³n de proyecto local; esto no constituye consulta remota y no se usÃ³ como evidencia de migraciones aplicadas.
- `Get-Command docker`, `Get-Command psql,pg_ctl,postgres`: sin ejecutables disponibles.
- `Test-NetConnection 127.0.0.1 -Port 54321/54322/54323`: ningÃºn puerto del stack local disponible.
- `supabase/.temp` solo contiene metadatos/versiones de CLI/servicios, sin un resultado consultable del historial SQL.

## EjecuciÃ³n de pgTAP

`npx.cmd supabase test db --help` respondiÃ³ que el destino predeterminado es local y que `--remote` es opcional. TambiÃ©n se ejecutÃ³ `$env:SUPABASE_TELEMETRY_DISABLED='1'; npx.cmd supabase test db`: la CLI seleccionÃ³ el destino local `127.0.0.1:54322` y terminÃ³ con cÃ³digo 1, `DockerRunError: docker: command not found (podman also not found)`. No se iniciÃ³ ningÃºn contenedor y no se ejecutaron tests. No se ejecutÃ³ `db reset`; no hay respaldo verificado ni plan aprobado para preservar la base local.

Las suites presentes son `supabase/tests/fifo_perpetual_inventory.test.sql` (plan declarado de 65 aserciones) y `supabase/tests/purchase_expenses.test.sql` (15). La revisiÃ³n estÃ¡tica previa contÃ³ las aserciones; esto **no** demuestra que pasen en PostgreSQL. No hay scripts `test` o integraciÃ³n declarados en `package.json`. AÃºn faltan pruebas demostradas de autenticaciÃ³n/HTTP, aislamiento entre negocios y concurrencia real.

Comandos para el propietario en Windows PowerShell, desde la raÃ­z del repositorio, despuÃ©s de instalar e iniciar Docker Desktop:

```powershell
Get-Command docker, psql, pg_ctl -ErrorAction SilentlyContinue
docker version
$env:SUPABASE_TELEMETRY_DISABLED = '1'
npx.cmd supabase --version
npx.cmd supabase status
npx.cmd supabase test db
```

`supabase test db` debe ejecutarse solo cuando exista una base local coherente con las migraciones. **No ejecutar `supabase db reset` para preparar esta prueba**: requiere respaldo verificado y un plan explÃ­cito de conservaciÃ³n. Si la base local registra migraciones, consultar su tabla `supabase_migrations.schema_migrations` localmente antes de decidir el manejo de `20261125192035`; no usar `migration repair` para ocultar diferencias. No pasar `--remote`, `--linked` ni una URL externa.

## Estrategia de base limpia reproducible

El archivo `supabase/recovery/remote_public_schema.sql` es un snapshot/volcado del esquema `public`, no una migraciÃ³n incremental. El anÃ¡lisis estÃ¡tico encontrÃ³ definiciones de tablas, funciones, vistas, triggers, Ã­ndices, polÃ­ticas, restricciones y grants; entre sus objetos figuran `products.cost_status`, la funciÃ³n y trigger antiguos `receive_purchase_stock`, polÃ­ticas RLS y vistas. La migraciÃ³n FIFO crea o modifica parte de esos objetos y la migraciÃ³n de gastos agrega `purchase_expenses`. Por lo tanto, cargar el snapshot y luego reproducir las migraciones actuales puede volver a crear o redefinir objetos; el orden y la compatibilidad del snapshot con cada migraciÃ³n posterior no estÃ¡n establecidos.

Ruta segura propuesta:

1. Mantener intactos snapshot, migraciones y sus identificadores hasta leer el historial de la base local relevante.
2. Construir un baseline **nuevo y versionado**, generado por Supabase CLI desde una base desechable vacÃ­a de PostgreSQL 17 con las extensiones/roles de Supabase requeridos. Ejecutar allÃ­ cada migraciÃ³n original en orden, sin snapshot. Resolver primero cualquier requisito de esquema anterior que falte, usando migraciones nuevas creadas con `npx supabase migration new <nombre>` y SQL idempotente solo cuando la precondiciÃ³n se haya probado; no copiar el snapshot Ã­ntegro a la cadena.
3. Comparar el catÃ¡logo final de esa base con el snapshot mediante export/diff local y revisiÃ³n de objetos duplicados, polÃ­ticas, grants, funciones y dependencias. Solo despuÃ©s documentar una forma reproducible (por ejemplo, baseline de esquema mÃ¡s migraciones posteriores, con un punto de corte claro) y probarla desde cero en una base desechable.
4. Preservar todos los archivos e identificadores histÃ³ricos; para bases existentes, las migraciones posteriores deben aplicar solo deltas que aÃºn no estÃ©n registrados. Nunca sobrescribir el esquema remoto.

No se implementa un baseline todavÃ­a: el snapshot no ha sido aplicado ni validado contra PostgreSQL, no se pudo inspeccionar la base vacÃ­a/historial, y crear un baseline ahora no permitirÃ­a demostrar que no duplica objetos. Esta limitaciÃ³n no se resuelve con `db reset` sobre la base local existente.

## Pruebas funcionales y riesgos abiertos

### Compras â€” **CORREGIDA SIN PRUEBA COMPLETA**

El cÃ³digo existente conecta los gastos de compra con `purchase_expenses`, muestra los gastos histÃ³ricos y los incorpora al costo estimado. La suite SQL comprueba algunos casos, pero no se ejecutÃ³. Quedan sin evidencia de ejecuciÃ³n crear borrador, CRUD completo de gastos, recepciÃ³n, distribuciÃ³n del costo entre productos, duplicados y persistencia de historial.

### FIFO â€” **CORREGIDA SIN PRUEBA COMPLETA**

Hay suite pgTAP con 65 aserciones declaradas y validaciones de `cost_status` agregadas. No se ejecutÃ³ en PostgreSQL. Entradas con costos distintos, consumo de varias capas, stock insuficiente, devoluciones, cancelaciones, redondeos, concurrencia y costo de ventas requieren ejecuciÃ³n real y revisiÃ³n de cobertura de casos.

### Seguridad â€” **PENDIENTE**

El snapshot estÃ¡tico tiene RLS en las tablas identificadas y polÃ­ticas asociadas a negocio; los cambios de permisos de funciones se pueden inspeccionar en SQL, pero no prueban autorizaciÃ³n efectiva. Falta ejecutar casos con propietario, usuario de otro negocio, compras, cambios a gastos/movimientos y permisos de RPC bajo roles reales.

### AutenticaciÃ³n â€” **CORREGIDA SIN PRUEBA COMPLETA**

Callback/confirmaciÃ³n filtran redirecciones al mismo origen y el login ofrece recuperaciÃ³n. `npx.cmd tsc --noEmit`, lint y build pasaron. Sin servidor Supabase local no se probaron login, recuperaciÃ³n, callback, confirmaciÃ³n, expiraciÃ³n de sesiÃ³n ni redirecciones externas en HTTP/navegador.

### Interfaz completa â€” **PENDIENTE**

`npm.cmd run build` generÃ³ las rutas `/clientes`, `/compras`, `/configuracion`, `/finanzas`, `/inventario`, `/login`, `/pedidos`, `/productos`, `/proveedores`, `/reportes` y `/ventas`, ademÃ¡s de rutas de autenticaciÃ³n. Esto es evidencia de compilaciÃ³n, no una prueba funcional. No se iniciÃ³ la app con `.env.local` ni se abriÃ³ navegador para evitar que una prueba accidental usara credenciales o servicios remotos. Falta un entorno local con datos aislados para verificar botones, formularios, filtros, bÃºsqueda, carga/error, permisos y separaciÃ³n por negocio.

## Archivos afectados y riesgos pendientes

En esta fase, `AUDIT_STATUS.md` se actualizÃ³. No se alteraron migraciones, historial SQL, snapshot, datos ni credenciales. Se preserva el resto de los cambios locales preexistentes.

Riesgos principales: estado aplicado/desaplicado de la migraciÃ³n FIFO desconocido; base vacÃ­a no reproducible desde la cadena incremental; tests SQL y de navegador sin ejecutar; cobertura de seguridad/concurrencia incompleta. No presentar las categorÃ­as â€œsin prueba completaâ€, â€œpendienteâ€ o â€œbloqueadaâ€ como verificadas.

## CorrecciÃ³n solicitada de fallos pgTAP (2026-11-27)

Antes de agregar una migraciÃ³n, se registrÃ³ esta decisiÃ³n: el reporte del propietario prueba que la funciÃ³n instalada permite `verified` y deja `NULL` llegar a NOT NULL, pero el historial `supabase_migrations.schema_migrations` no existe y el proceso que cargÃ³ la funciÃ³n no se puede determinar por inspecciÃ³n de archivos. La migraciÃ³n FIFO versionada ya define una sola firma `public.add_purchase_item_with_cost_status(uuid, uuid, uuid, integer, numeric, text)` y valida explÃ­citamente `NULL` y solo permite `pending_review`/`documented`. Para actualizar una base existente sin recrear objetos ni tocar datos, corresponde una migraciÃ³n forward que haga `CREATE OR REPLACE` de esa firma y preserve su permiso existente; no corresponde editar la migraciÃ³n FIFO histÃ³rica, crear sobrecargas ni modificar la funciÃ³n auditada `review_inventory_cost_layer`.

La CLI `db query` sÃ­ alcanzÃ³ el destino local `127.0.0.1:54322`, aunque `status`/`test db` no pueden usar Docker. Una consulta de solo lectura comprobÃ³ que no hay sobrecargas de la RPC objetivo, que existe exactamente `add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)`, y que `supabase_migrations.schema_migrations` no existe. `pg_get_functiondef` mostrÃ³ la causa en la funciÃ³n instalada: permitÃ­a explÃ­citamente los tres estados incluyendo `verified`, y `IF p_cost_status NOT IN (...)` no rechazaba `NULL` porque la expresiÃ³n resulta `NULL` (no `TRUE`) en PL/pgSQL. No se encontrÃ³ evidencia que identifique el proceso original que cargÃ³ ese cuerpo; al no existir historial no se puede atribuir a un archivo o comando concreto.

La funciÃ³n normal de compra definida por el cÃ³digo verifica usuario/propiedad del negocio, cantidad, costo, borrador y producto activo antes de insertar. En el snapshot de esquema, `authenticated` solo tiene `SELECT, MAINTAIN` directo sobre `purchase_items`, no `INSERT`; la ruta normal de alta pasa por la RPC. `review_inventory_cost_layer(uuid,uuid,numeric,text,text)` es el flujo auditado que admite `documented`/`verified`, exige usuario dueÃ±o, capa pendiente, costo vÃ¡lido y justificaciÃ³n, y guarda `reviewed_by`/historial antes de propagar el estado. La funciÃ³n no se modificÃ³ ni debilitÃ³. La lÃ³gica FIFO puede propagar estados ya verificados a costos derivados; no equivale a asignar `verified` directamente en una lÃ­nea de compra.

### Cambios y verificaciÃ³n local

- `npx.cmd supabase migration new enforce_audited_purchase_cost_status` (telemetrÃ­a desactivada) terminÃ³ con cÃ³digo 0 y creÃ³ `supabase/migrations/20261127175107_enforce_audited_purchase_cost_status.sql` siguiendo el CLI. Es un `CREATE OR REPLACE` de la firma existente; no crea tablas ni altera filas. Mantiene `SECURITY DEFINER`, `search_path` vacÃ­o, autorizaciÃ³n y validaciones previas, y permite solamente `pending_review`/`documented`. Rechaza explÃ­citamente `NULL` y `verified` con `P0001`/mensaje esperado. La migraciÃ³n conserva ACL de `authenticated` y niega ejecuciÃ³n a `PUBLIC`/`anon`.
- Intentar aplicar el archivo completo mediante `supabase db query --file` terminÃ³ con `cannot insert multiple commands into a prepared statement`; no ejecutÃ³ el archivo. DespuÃ©s se aplicÃ³ solo la sentencia `CREATE OR REPLACE FUNCTION` del mismo archivo, con `supabase db query --file` a un archivo temporal de una sentencia, al destino local predeterminado. Resultado: `CREATE FUNCTION`, cÃ³digo 0. No se ejecutaron sus sentencias de ACL porque `CREATE OR REPLACE` conserva ACL; se comprobÃ³ luego que `authenticated` puede ejecutar, `anon` no, y el flujo de revisiÃ³n auditada sigue existiendo.
- La consulta inicial revelÃ³ ademÃ¡s una conversiÃ³n de acentos al enviar el SQL del archivo temporal desde PowerShell/CLI. La migraciÃ³n quedÃ³ con mensajes ASCII y `pg_catalog.chr(...)` para preservar exactamente los acentos sin depender de la pÃ¡gina de cÃ³digos del cliente; los mensajes esperados en pgTAP usan literales Unicode SQL `U&`.
- Una consulta posterior de solo lectura confirmÃ³ en el catÃ¡logo local: firma Ãºnica correcta, guard explÃ­cito de `NULL`, estados permitidos, permiso `authenticated`, denegaciÃ³n efectiva a `anon`, funciÃ³n auditada intacta y tabla de historial todavÃ­a ausente. No se marcÃ³ ninguna migraciÃ³n como aplicada; no se ejecutÃ³ `migration up`, `migration repair`, `db reset` ni `db push`.
- No fue posible determinar de quÃ© herramienta/archivo provino la definiciÃ³n anterior. La nueva migraciÃ³n queda versionada, pero la base local continÃºa sin historial de migraciones. Antes de adoptar esta cadena en otra base, verificar si el archivo fue aplicado y seguir tratando la base existente como estado no rastreado.

### Correcciones de pruebas

- `supabase/tests/fifo_perpetual_inventory.test.sql`: plan actualizado de 65 a 69 y conteo estÃ¡tico confirma 69 aserciones. Se conserva la cobertura de `NULL` y `verified` directo, se aÃ±ade estado invÃ¡lido y pruebas de Ã©xito para `pending_review` y `documented`; la ruta auditada verifica ahora una capa como `verified` y comprueba actor/justificaciÃ³n en el registro. El test autoriza al propietario del negocio de fixture. No se ha alterado ni deshabilitado la implementaciÃ³n de revisiÃ³n.
- `supabase/tests/purchase_expenses.test.sql`: el test de â€œun movimiento por lÃ­neaâ€ sumaba `unit_cost` (NUMERIC) y lo comparaba con entero `2`, ademÃ¡s de medir una suma en vez de contar movimientos. Se corrigiÃ³ a `count(*)::integer` frente a `2::integer`. Las comparaciones monetarias restantes mantienen sus valores esperados como NUMERIC (`::numeric`); plan y conteo estÃ¡tico siguen en 15.
- No se tocaron archivos `.bak` ni backups histÃ³ricos.

Se ejecutÃ³ una sonda temporal en un Ãºnico bloque `DO` local para probar los estados rechazados/permitidos y la revisiÃ³n autorizada como `verified`. TerminÃ³ con `DO`, cÃ³digo 0; el bloque revierte sus fixtures intencionalmente y una consulta posterior confirmÃ³ que no quedÃ³ el negocio de prueba. Esta verificaciÃ³n de comportamiento no es pgTAP y no valida toda la suite.

### EjecuciÃ³n y pendientes

- `npx.cmd supabase db query --read-only` al destino local confirmÃ³ la definiciÃ³n antes y despuÃ©s; tras la actualizaciÃ³n el catÃ¡logo refleja los guards. Esto verifica instalaciÃ³n SQL, pero no sustituye la ejecuciÃ³n funcional de pgTAP.
- `.\node_modules\.bin\supabase.cmd test db` se intentÃ³ antes y despuÃ©s de actualizar la funciÃ³n. En ambas ocasiones el comando eligiÃ³ destino local, pero saliÃ³ con cÃ³digo 1: `DockerRunError: docker: command not found (podman also not found)`. Las aserciones pgTAP **no se ejecutaron**. `docker`, `podman`, `psql`, `pg_ctl` no estÃ¡n disponibles en PATH de esta sesiÃ³n.
- Para desbloquearlo en Windows, iniciar Docker Desktop en el mismo entorno y comprobar `docker version`; luego ejecutar desde la raÃ­z: `.\node_modules\.bin\supabase.cmd test db`. No usar `db reset`; no se requiere `migration repair`. La migraciÃ³n ya fue aplicada localmente como SQL sin registrar historial. Si se ejecuta desde otra instalaciÃ³n/base, inspeccionar primero esa base local y aplicar el archivo de una sola migraciÃ³n contra ella antes de correr pgTAP.
- Tras las correcciones SQL, `npx.cmd tsc --noEmit`, `npm.cmd run lint` y `npm.cmd run build` finalizaron con cÃ³digo 0. No se reporta ningÃºn Ã©xito de pgTAP.
- Estado de estas correcciones: **CORREGIDA SIN PRUEBA COMPLETA** hasta que pgTAP se ejecute con Docker disponible. Los fallos adicionales, si aparecen, siguen pendientes de investigaciÃ³n.

## Incidencia posterior: FIFO test 11 y clave UNIQUE (2026-11-27)

RevisiÃ³n del tramo inicial de `supabase/tests/fifo_perpetual_inventory.test.sql`:

- El test 11 llamaba a `add_purchase_item_with_cost_status` dentro de un CTE y, en la misma sentencia SQL, consultaba `purchase_items` para leer el resultado. La RPC sÃ­ insertaba la lÃ­nea y devolvÃ­a su UUID, pero el `SELECT` exterior no veÃ­a esa escritura hecha durante la misma sentencia y la subconsulta terminaba en cero filas (`NULL`).
- El test siguiente de `documented` reutilizaba negocio `a0000000-0000-4000-8000-000000000002`, compra `...0102` y producto `...0003`. La primera llamada habÃ­a insertado esa combinaciÃ³n Ãºnica; la segunda llamada causaba el error de duplicidad. El fixture manual posterior usa compra `...0101` y productos `...0003`/`...0004`, por lo que no era el origen de esta colisiÃ³n.

CorrecciÃ³n en el archivo de tests:

- La llamada para `pending_review` se ejecuta como sentencia independiente y guarda el UUID devuelto mediante `set_config('test.pending_purchase_item_id', ...)`. La aserciÃ³n posterior consulta por ese ID, comprueba que el ID de fila coincide y que existe con `cost_status = 'pending_review'`. AsÃ­ la verificaciÃ³n ocurre en una sentencia con un snapshot posterior a la inserciÃ³n.
- La llamada vÃ¡lida para `documented` usa el producto `a0000000-0000-4000-8000-000000000004`, que es Ãºnico para la compra `...0102`. Las lÃ­neas manuales posteriores permanecen bajo compra `...0101`. No se borraron filas ni se modificÃ³ la restricciÃ³n UNIQUE o la RPC.
- Se conservan los rechazos de `verified`, `NULL` y estado invÃ¡lido; el plan permanece en 69 y el conteo estÃ¡tico de aserciones es 69.

ValidaciÃ³n de esta revisiÃ³n:

- El propietario informÃ³ que su ejecuciÃ³n anterior obtuvo `purchase_expenses.test.sql: PASS`, FIFO pasÃ³ los casos 8/9 y se detuvo en test 11 con `NULL`, seguido por UNIQUE. Esto se registra como resultado reportado por el propietario, no como ejecuciÃ³n de esta sesiÃ³n.
- Se volviÃ³ a ejecutar `.\node_modules\.bin\supabase.cmd test db` desde esta sesiÃ³n. La CLI seleccionÃ³ el destino local y saliÃ³ antes de ejecutar pgTAP con `DockerRunError` porque no se encuentra Docker ni Podman. Se comprobÃ³ que tampoco hay ejecutable Docker/Podman en sus rutas habituales ni servicio/proceso Docker activo. Por ello no se afirma aquÃ­ 69/69 ni 84/84.
- `npx.cmd tsc --noEmit`, `npm.cmd run lint` y `npm.cmd run build` se ejecutaron despuÃ©s del cambio; todos terminaron con cÃ³digo 0. El conteo estÃ¡tico de pgTAP es FIFO 69 y gastos 15.
- ClasificaciÃ³n: correcciÃ³n del snapshot y de la combinaciÃ³n duplicada **CORREGIDA SIN PRUEBA COMPLETA**; resultado integral pgTAP **BLOQUEADO** por falta del ejecutor Docker en esta sesiÃ³n. En el entorno Windows donde Docker ya funciona, volver a correr exactamente `.\node_modules\.bin\supabase.cmd test db` para confirmar las 69 FIFO y 15 de gastos.

## Incidencia posterior: FIFO test 62 â€” propagaciÃ³n de capas verificadas (2026-11-27)

### InvestigaciÃ³n y reproducciÃ³n local

Se leyÃ³ completa `supabase/tests/fifo_perpetual_inventory.test.sql` y se siguiÃ³ el escenario:

- Capa FIFO inicial: negocio `a...002`, producto `a...006`, movimiento apertura `a...014`, 3 unidades con `pending_review` y costo sin confirmar.
- Primera venta `a...701`, lÃ­nea `a...711`: consume 1 unidad de la capa original; despuÃ©s se devuelve esa unidad y se crea una capa derivada con `origin_sale_layer_id` que apunta a la capa original.
- Segunda venta `a...702`, lÃ­nea `a...712`: consume 2 unidades restantes de la capa original y 1 de la capa derivada. Antes de revisar, hay tres filas de asignaciÃ³n (cantidades 1, 2 y 1), todas `pending_review` y sin costo confirmado.
- El test revisa la capa original con `review_inventory_cost_layer(..., 40, 'verified', ...)`. La funciÃ³n actualiza asignaciones de la capa revisada, propaga el costo/estado por las capas derivadas y reÃºne las lÃ­neas afectadas para recalcular sus snapshots. `inventory_fifo_sale_costs` calcula los COGS desde esas asignaciones.

Se reprodujo este flujo en la base local mediante una sonda `DO` temporal con fixtures propios. La consulta previa registrÃ³ tres asignaciones `pending_review` (lÃ­nea 1: 1 unidad de la capa original; lÃ­nea 2: 2 unidades de la original y 1 derivada). La consulta posterior mostrÃ³ las mismas tres relaciones y cantidades con `cost_status='verified'` y `unit_cost_pen=40.0000`. Las comprobaciones locales tambiÃ©n confirmaron snapshots de 40 para ambas lÃ­neas y COGS de 40/120 para las ventas primera/segunda. La sonda terminÃ³ con una excepciÃ³n deliberada para provocar rollback; una consulta posterior confirmÃ³ cero filas de sus fixtures. No quedaron datos de prueba.

La implementaciÃ³n funciona, actualiza ambas ventas y sus asignaciones de forma sÃ­ncrona en la misma transacciÃ³n. No hay cola ni trigger diferido en este flujo. La consulta del test 62 era la causa del `have: 0`: despuÃ©s de migrar la revisiÃ³n auditada del escenario a `verified`, la aserciÃ³n aÃºn filtraba `a.cost_status = 'documented'`. El cÃ³digo de revisiÃ³n propaga exactamente `v_layer.cost_status`, que en este caso es `verified`; por eso no habÃ­a filas `documented` que contar. La expectativa de 3 filas era correcta.

### CorrecciÃ³n y estado

- CambiÃ© Ãºnicamente el filtro de la aserciÃ³n test 62 de `documented` a `verified`, conservando el conteo esperado de 3 y la condiciÃ³n de costo 40. No cambiÃ© funciones, triggers, vistas, reglas contables, restricciones ni migraciones.
- El conteo estÃ¡tico sigue siendo FIFO 69 y gastos 15. No se aÃ±adieron ni quitaron aserciones.
- `supabase test db` se intentÃ³ nuevamente con el comando solicitado. Esta sesiÃ³n se detiene antes de ejecutar pgTAP con `DockerRunError: docker: command not found (podman also not found)`. Por tanto no se puede reportar 69/69 ni el total 84/84 aquÃ­. El resultado anterior comunicado por el propietario de 68/69 y 15/15 no se presenta como resultado de esta ejecuciÃ³n.
- `npx.cmd tsc --noEmit`, `npm.cmd run lint` y `npm.cmd run build` finalizaron con cÃ³digo 0 despuÃ©s de la correcciÃ³n.
- ClasificaciÃ³n: causa de test 62 **CORREGIDA Y VERIFICADA** por reproducciÃ³n SQL local, incluyendo antes/despuÃ©s y rollback; suite pgTAP completa **BLOQUEADA** en esta sesiÃ³n por Docker ausente. No se creÃ³ migraciÃ³n porque no hubo cambio de implementaciÃ³n.

## Fase 3: reconstrucciÃ³n Supabase (2026-11-27)

### AuditorÃ­a de archivos y esquema

- CLI: `supabase --version` devuelve `3.4.0`. El archivo de configuraciÃ³n real es `supabase/config.jsonc`; no existe `supabase/config.toml`. En la configuraciÃ³n actual, `db.major_version=17`, migraciones habilitadas, `schema_paths=[]`, seeds deshabilitados y `sql_paths=[]`. No se encontraron archivos seed.
- Hay ocho migraciones activas con extensiÃ³n `.sql`: siete archivos preexistentes y `20261127175107_enforce_audited_purchase_cost_status.sql` agregado en la fase anterior. Los archivos `.bak` y copias sin extensiÃ³n `.sql` no se incluyen en el orden activo. En `migration_hold_20261125` se preservan las cinco primeras migraciones, incluida la copia histÃ³rica FIFO. No se modificaron esas copias.
- El snapshot `supabase/recovery/remote_public_schema.sql` es DDL de esquema, sin `INSERT` ni `COPY`: 25 tablas, 4 vistas pÃºblicas, 38 funciones, 9 triggers, 43 polÃ­ticas RLS y 25 tablas con RLS habilitado. Contiene las funciones y tablas base, vistas `cash_account_balances`, `product_stock`, `purchase_financial_summary`, `purchase_totals`, y el trigger/funciÃ³n anteriores de recepciÃ³n de compras.
- Consultas de solo lectura al catÃ¡logo del destino local mostraron PostgreSQL 17.12, 29 tablas pÃºblicas, 9 vistas, 44 funciones de aplicaciÃ³n (sin funciones propiedad de extensiones), 99 Ã­ndices, 11 triggers, 50 polÃ­ticas y RLS habilitado en las 29 tablas. TambiÃ©n hay 204 constraints pÃºblicas. `pg_all_foreign_keys` y `tap_funky` son vistas propiedad de la extensiÃ³n pgTAP y no objetos de negocio.
- La diferencia de tablas entre snapshot y catÃ¡logo es exactamente cuatro: `inventory_cost_layers`, `inventory_cost_allocations`, `inventory_cost_layer_reviews` y `purchase_expenses`. Las tres vistas FIFO tambiÃ©n estÃ¡n fuera del snapshot y aparecen en FIFO. Las seis funciones de aplicaciÃ³n netas adicionales, dos triggers y siete polÃ­ticas corresponden a FIFO y gastos; la Ãºltima migraciÃ³n modifica la RPC normal ya creada por FIFO. Los objetos base restantes aparecen en el snapshot.
- Los trece Ã­ndices de la primera migraciÃ³n ya estÃ¡n definidos en el snapshot con las mismas tablas/columnas; esa migraciÃ³n usa `CREATE INDEX IF NOT EXISTS`, asÃ­ que una reconstrucciÃ³n propuesta no los duplicarÃ­a. `cash_account_balances` tambiÃ©n aparece en el snapshot y su migraciÃ³n es `CREATE OR REPLACE VIEW`. Las revocaciones tempranas dependen de la vista `purchase_totals` y la funciÃ³n `create_product_with_stock`, que sÃ­ existen en el snapshot.
- Dependencias del orden: las primeras cuatro migraciones dependen de las tablas, vistas o RPC del esquema base; FIFO altera `purchase_items`/`sale_items`, crea sus tres tablas FIFO, vistas, trigger y RPC, y reemplaza la funciÃ³n conectada al trigger de recepciÃ³n; `create_purchase_expenses` requiere `purchases` y `owns_business`; `include_purchase_expenses_in_receipt` requiere la tabla de gastos y reemplaza `receive_purchase`; la Ãºltima migraciÃ³n reemplaza la RPC que creÃ³ FIFO. El snapshot no contiene la columna `purchase_items.cost_status`, las tres tablas FIFO ni `purchase_expenses`, por lo que no repite esas adiciones. Las migraciones posteriores redefinen objetos existentes mediante `CREATE OR REPLACE` o permisos.
- El historial local `supabase_migrations.schema_migrations` sigue ausente. El catÃ¡logo confirma el estado instalado, pero no permite reconstruir cuÃ¡ndo ni mediante quÃ© herramienta se cargaron todos los objetos ni separar cada cambio manual anterior.

### Estrategia y compatibilidad

El candidato mÃ¡s conservador para una base **nueva** es cargar el snapshot de recuperaciÃ³n como esquema base y luego aplicar, en orden, las ocho migraciones activas. Esta ruta conserva los identificadores histÃ³ricos y no inventa versiones aplicadas. No se promueve aÃºn como reconstrucciÃ³n funcional: requiere ejecutar el snapshot contra PostgreSQL limpio y comprobar que las migraciones, grants, constraints, polÃ­ticas y pgTAP terminan correctamente.

Alternativas evaluadas:

- Rebasear todos los cambios dentro de una migraciÃ³n baseline inicial y archivar las antiguas: serÃ­a mÃ¡s compatible con `supabase db reset` estÃ¡ndar para instalaciones nuevas, pero cambia los identificadores activos. Sin historial fiable de instalaciones existentes no se puede definir una transiciÃ³n de producciÃ³n sin arriesgar que el baseline se intente aplicar a un esquema ya presente.
- Conservar migraciones antiguas solo como archivo y crear nuevas migraciones desde el baseline: mantiene una secuencia limpia para instalaciones nuevas, pero tiene el mismo problema de corte para bases existentes y pierde compatibilidad automÃ¡tica con sus IDs antiguos.
- Mantener snapshot como bootstrap separado y ejecutar las migraciones existentes con CLI: preserva IDs y es la propuesta temporal de menor riesgo. Para producciÃ³n existente, el bootstrap no se ejecuta; cada base debe usar su historial real. La compatibilidad remota queda pendiente y no se ha consultado ni modificado remoto.

### ImplementaciÃ³n preparada y bloqueo de validaciÃ³n

- AÃ±adÃ­ `scripts/validate-supabase-rebuild.ps1`. Crea un proyecto Supabase en `%TEMP%` con project ID y puertos propios; inicia esa instancia aislada; carga el snapshot con `psql` dentro del contenedor Postgres nuevo; copia solo migraciones `*.sql` y tests `*.test.sql`; aplica migraciones con `supabase migration up --include-all`; comprueba tablas, vistas, RLS, polÃ­ticas, triggers, Ã­ndices, constraints, funciones e historial esperado; finalmente ejecuta pgTAP. No invoca `db reset`, `db push`, `migration repair`, `docker rm` ni eliminaciÃ³n de volÃºmenes. Deja la instancia temporal en pie para inspecciÃ³n.
- La comprobaciÃ³n sintÃ¡ctica estÃ¡tica de PowerShell terminÃ³ con `PowerShell parse: OK`. La ejecuciÃ³n del script con polÃ­tica limitada a ese proceso se detuvo en su preflight: `Docker CLI is required`; no creÃ³ el proyecto temporal ni tocÃ³ la base actual.
- TambiÃ©n intentÃ© `supabase db dump --schema public --file <archivo temporal>` para obtener un dump independiente del catÃ¡logo local. El CLI terminÃ³ antes de escribirlo con `DockerRunError: docker: command not found (podman also not found)`. Las consultas de solo lectura del catÃ¡logo sÃ­ funcionaron. No hay Docker, Podman, `psql`, `pg_dump` ni `pg_restore` disponibles en PATH.
- El usuario reportÃ³ previamente 84/84 pgTAP y TypeScript/ESLint/build correctos contra el esquema local existente. Eso no valida un esquema reconstruido. No afirmo que el baseline candidato ni sus migraciones hayan pasado desde una base vacÃ­a.
- En este workspace, Git muestra `supabase/`, `AUDIT_STATUS.md` y el nuevo script como archivos no rastreados (`??`). No los marquÃ© en el Ã­ndice ni hice commit; por ello aÃºn no se puede afirmar que el bootstrap candidato estÃ© versionado en Git.

### ClasificaciÃ³n de fase 3

- Inventario de archivos, dependencias y catÃ¡logo local: **CORREGIDO Y VERIFICADO** mediante lectura estÃ¡tica y consultas locales de solo lectura.
- PreparaciÃ³n del validador de reconstrucciÃ³n aislada: **CORREGIDO SIN VALIDACIÃ“N COMPLETA**; el script pasa anÃ¡lisis sintÃ¡ctico pero requiere Docker.
- Baseline candidato (snapshot + ocho migraciones): **PENDIENTE** hasta aplicarlo desde cero en un entorno aislado.
- ReconstrucciÃ³n limpia, catÃ¡logo final y 84 pruebas sobre esa reconstrucciÃ³n: **BLOQUEADO** por ausencia de Docker/Podman/cliente PostgreSQL en este entorno.
- Compatibilidad con instalaciones existentes/producciÃ³n: **PENDIENTE**; no hay historial local fiable ni se inspeccionÃ³ remoto.

Para ejecutar cuando Docker Desktop funcione en Windows, desde la raÃ­z del repositorio:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\validate-supabase-rebuild.ps1
```

## Ajustes finales del validador (2026-11-27)

El baseline no cambió: snapshot de recuperación más migraciones posteriores 5–8. No ejecuté `validate-supabase-rebuild.ps1` ni inicié contenedores, a petición del propietario.

### Cambios y comprobaciones estáticas

- **Puertos — CORREGIDO Y VERIFICADO ESTÁTICAMENTE.** La lectura del config fuente incorpora los puertos explícitos y defaults de SMTP, POP3 y vector (54325, 54326 y 54328 cuando no aparecen configurados). `currentPorts` y `tempPorts` contienen los once servicios. El generador actualiza los once campos; el validador exige once puertos únicos, disjuntos de los originales y de la misma asignación elegida, prueba disponibilidad al asignarlos y vuelve a comprobar inmediatamente antes de `supabase start`. El informe enumera los once.
- **Aislamiento — CORREGIDO SIN EJECUCIÓN DEL STACK.** Se conserva el project ID corto aleatorio, su comparación exacta con el ID original, la validación CLI antes de `start`, las etiquetas Compose exactas y la verificación de imagen/etiquetas del contenedor antes de copiar el snapshot. No hay limpieza automática ni borrado de volúmenes.
- **Permisos — CORREGIDO Y VERIFICADO ESTÁTICAMENTE.** Las concesiones requeridas y denegaciones para `purchase_expenses` y las tablas FIFO usan llamadas independientes a `has_table_privilege` conectadas con `AND`. No quedan listas de privilegios en una sola llamada.
- **Inventario — CORREGIDO SIN VALIDACIÓN DE CATÁLOGO.** La manifest de columnas incluye tipo SQL/UDT, nulabilidad, presencia y marcador de default, identity y generación. Las políticas se comparan por tabla y nombre, rol, comando, presencia de `USING`/`WITH CHECK` y predicados de negocio requeridos. Las claves foráneas de negocio comprueban esquema, tabla, columnas de origen y destino en orden. Los triggers derivados de SQL comparan tabla, función, momento, eventos y alcance por fila/statement mediante `tgtype`.
- **Límite del inventario.** Constraints e índices generales aún se derivan por nombre, con verificaciones de tipo/definición para subconjuntos críticos; las vistas y funciones sensibles usan firmas, seguridad y fragmentos significativos, no un hash completo de todas sus definiciones. Por eso el informe no considera este inventario una comparación completa de todas las definiciones: esa cobertura queda **PENDIENTE** antes de afirmar equivalencia íntegra del esquema. Las diferencias de formato del deparser PostgreSQL requieren un comparador estructural probado, no igualdad ingenua de cadenas.
- **Migraciones — CORREGIDO Y VERIFICADO ESTÁTICAMENTE.** El scanner aborta ante `DROP TABLE/COLUMN/FUNCTION/POLICY/TRIGGER/INDEX`, `RENAME` o `ALTER TABLE` fuera de la lista explícita de operaciones soportadas. La revisión de las ocho migraciones actuales no encontró operaciones DROP ni RENAME; los ALTER existentes son la columna FIFO, constraints, cambio de nulabilidad de `sale_items.unit_cost_snapshot` y habilitación RLS. Una operación no representable detiene el validador.
- **Dependencias — CORREGIDO Y VERIFICADO ESTÁTICAMENTE.** Antes de crear el directorio temporal comprueba Node, `node_modules/json5`, Supabase CLI, Docker, lectura de la configuración fuente y la interpretación JSON5/validez de project ID y puertos. Docker sigue siendo requisito; la validación de dependencias no inicia servicios.

### Evidencia ejecutada

- `PowerShell Parser::ParseFile scripts/validate-supabase-rebuild.ps1`: **OK** después de los cambios.
- Parseo de `supabase/config.jsonc` con Node y JSON5 más generación temporal con `project_id=a1b2c3d4` y puertos `56999–57009`: **OK**, once valores distintos.
- `supabase config validate --workdir .\.static-config-check-last`: **válido**, `complete=true`, `unknown_values=7`, `errors=[]`, `warnings=[]`. La configuración temporal se eliminó después de comprobarla. La CLI no ejecutó `start` ni accedió a base alguna.
- Búsqueda de llamadas `has_table_privilege` con listas combinadas: **sin coincidencias**.
- Escaneo estático de las migraciones actuales para DROP/RENAME: **sin coincidencias**. El scanner rechaza ALTER TABLE no contemplados.
- No se ejecutaron Docker, la reconstrucción, pgTAP, `db reset`, `db push`, `migration repair` ni operaciones remotas.

### Clasificación

- Puertos, project ID/config temporal y guardas previas al inicio: **CORREGIDO Y VERIFICADO ESTÁTICAMENTE**; aislamiento real del stack: **PENDIENTE** hasta ejecutar la prueba aislada.
- Semántica de permisos y mejoras estructurales descritas: **CORREGIDO SIN PRUEBA COMPLETA**; no se ejecutó SQL contra un catálogo reconstruido.
- Validación exhaustiva de definiciones de todos los constraints, índices, triggers, funciones y vistas: **PENDIENTE**.
- Reconstrucción limpia y 84/84 pgTAP en instancia desechable: **PENDIENTE**. No se afirma que el baseline haya sido ejecutado exitosamente.

## Depuración de cálculo de puertos (2026-11-27)

- **Causa:** en PowerShell, la lista `$candidate - 1, $candidate, $candidate + 1, ...` dentro de `@(...)` se analiza con precedencia que termina aplicando `-` a un `System.Object[]`. Reproduje el mismo `op_Subtraction` con un `$candidate` escalar. El mensaje de `Write-Error $_` indicaba la línea del `catch`, no necesariamente la operación original.
- **Corrección:** cada cálculo de puerto ahora está parentizado como expresión escalar (`($candidate - 1)`, `($candidate + 1)`, etc.). No cambié la estrategia de puertos, el baseline ni migraciones.
- **Diagnóstico del catch:** ahora imprime `Exception.ToString()`, `InvocationInfo.PositionMessage`, línea y columna del error original, `ScriptStackTrace` y, cuando ya existen, `ProjectId` y `TempRoot`. Después conserva las instrucciones para detener solo el stack temporal.
- **Verificación:** `PowerShell Parser::ParseFile`: **OK**. Smoke check de cálculo con 57000 produjo once enteros: `56999, 57000, 57001, 57002, 57003, 57004, 57005, 57006, 57007, 57008, 57009`.
- **Estado:** causa aritmética **CORREGIDA Y VERIFICADA AISLADAMENTE**; reconstrucción **PENDIENTE**, el validador completo no se ejecutó y ningún contenedor o volumen fue eliminado o alterado.

## Identificación del contenedor PostgreSQL (2026-11-27)

- Reemplacé el filtro inexistente `com.docker.compose.service=db` por filtros sobre `com.supabase.cli.project` y `com.supabase.cli.workdir`.
- La selección exige exactamente el nombre `supabase_db_<projectId>`, etiquetas `com.supabase.cli.project` y `com.supabase.cli.workdir` idénticas al proyecto y directorio temporal actuales, etiqueta `com.docker.compose.project` idéntica y una imagen PostgreSQL. Se mantiene el rechazo explícito de `elite-gamma-manager`.
- Si la cantidad de contenedores válidos no es uno, el error enumera nombres, IDs y etiquetas de candidatos.
- Verificación estática: `PowerShell Parser::ParseFile`: **OK**; búsqueda confirma que no queda dependencia de `com.docker.compose.service`/`service=db`.
- El validador no se ejecutó. No se inspeccionaron ni modificaron contenedores o volúmenes.

## Parser estructural de columnas y DEFAULT (2026-11-27)

- **Causa:** `Convert-SqlColumnDeclaration` reconocía únicamente nombres de función sin comillas en `DEFAULT`; por eso rechazó la forma válida `"gen_random_uuid"()`. Además, el patrón de tipo obligaba a que hubiese atributos después del tipo y no aceptaba declaraciones válidas sin atributos.
- **Corrección:** el parser reconoce funciones calificadas/entrecomilladas y compara el marcador de función contra `information_schema.columns.column_default` tras normalizar espacios y comillas de identificadores. La validación continúa comprobando `data_type`, `udt_name`, modificadores explícitos (longitud, precisión/escala y precisión temporal), nulabilidad, presencia y marcador de DEFAULT, identity y generación. Literales, casts y paréntesis quedan conservados/validados por marcadores; una expresión que no pueda representar provoca error explícito.
- **Corrección adicional de extracción:** en DDL de migraciones las columnas se extraen al nivel de indentación de columna; líneas internas de CHECK multilínea ya no se interpretan como declaraciones de columna.
- **Verificación estática:** pruebas aisladas de funciones entrecomilladas y calificadas, literal simple/escapado, literal con cast, número entre paréntesis y tipo sin atributos: **7/7 PASS**. Se analizaron **343 declaraciones de columna** del snapshot y las migraciones: **0 fallos**. `PowerShell Parser::ParseFile`: **OK**.
- **Limitación:** no se ejecutó la reconstrucción ni se consultó el catálogo PostgreSQL temporal en esta etapa. La comparación final de DEFAULT depende del formato que `information_schema`/PostgreSQL deparen; se probó el normalizador en forma estática, pero esta corrección todavía requiere la futura ejecución aislada para validar el resultado catalogado.
- **Estado:** parser de columnas **CORREGIDO Y VERIFICADO ESTÁTICAMENTE**; reconstrucción y validación estructural integral **PENDIENTES**. No se modificaron migraciones, snapshot, datos ni Supabase remoto.

## Compatibilidad PowerShell 5.1 al serializar columnas (2026-11-27)

- **Causa:** cuatro operandos de `$columnValues` usaban una sentencia `if` dentro de paréntesis de una expresión de concatenación. Windows PowerShell 5.1 lo trataba como invocación de comando `if` y lanzaba `CommandNotFoundException`.
- **Corrección:** calculé `$nullableSql`, `$generatedSql`, `$defaultMarkersSql` y `$generationExpressionSql` con asignaciones `= if (...) { ... } else { ... }` antes de construir la fila SQL. Se conservan las mismas condiciones, campos y verificaciones.
- **Revisión adicional:** la búsqueda global de construcciones `(if (...))` no encontró otras. Las consultas SQL dinámicas restantes se construyen con variables, concatenación y subexpresiones PowerShell compatibles; no se encontraron expresiones equivalentes de sentencia `if` anidada.
- **Verificación:** `Parser::ParseFile` en Windows PowerShell **5.1.26100.9818**: **OK**. Prueba aislada de serialización de una columna `uuid DEFAULT "gen_random_uuid"() NOT NULL`: generó una fila SQL válida con nulabilidad, identity, generación y marcador DEFAULT correctos.
- **Estado:** serialización de columnas **CORREGIDA Y VERIFICADA ESTÁTICAMENTE**; validador completo y reconstrucción estructural **PENDIENTES**, no ejecutados en esta sesión.

## Archivo SQL para inventario estructural (2026-11-27)

- El inventario completo ya no se pasa como un argumento de proceso. Se escribe sin recortes ni división en `<TempRoot>\structure-inventory.sql` con `File.WriteAllText` y `UTF8Encoding($false)` (UTF-8 sin BOM).
- Antes de invocar la CLI se confirma que el `project_id` temporal no sea `elite-gamma-manager`, que exista el directorio aislado, que la ruta completa del SQL quede dentro de `TempRoot`, que el contenido escrito coincida exactamente y que no haya BOM. La consulta debe comenzar con `WITH`, contener una sola sentencia terminada en `;` y no contener sentencias de escritura/DDL detectables.
- La llamada conserva `db query --read-only`, pasa el archivo con `--file` y conserva `--workdir $script:TempRoot`, captura combinada de salida y comprobación de `$LASTEXITCODE`. No agrega `--remote`, `--linked` ni URL de base. La documentación oficial de CLI describe `-f, --file <string>` como ruta a un archivo SQL, `--read-only` como transacción de solo lectura y destino local por defecto.
- Comprobaciones estáticas: parser de Windows PowerShell 5.1.26100.9818: **OK**; consulta detectada como un único `WITH` con un solo terminador y sin sentencias de escritura/DDL: **OK**; smoke check de `WriteAllText` conservó contenido UTF-8 y confirmó ausencia de BOM: **OK**.
- El validador completo no se ejecutó. La reconstrucción estructural y pgTAP sobre la instancia aislada continúan **PENDIENTES**.

## Captura separada de streams de `supabase db query` (2026-11-27)

- El propietario reporta que la instancia `c84204d4` importó el snapshot y aplicó las cuatro migraciones; no repetí ese flujo.
- El texto `Target: local stack (127.0.0.1:57539)` llegó por stderr y fue convertido en `RemoteException` por Windows PowerShell 5.1 bajo `$ErrorActionPreference = 'Stop'` y la redirección combinada `2>&1`. Ese mensaje identifica el destino local; por sí solo no confirma un error SQL ni revela el resultado real de PostgreSQL.
- Añadí `Invoke-ExternalCommandCapture`: durante la invocación establece `Continue`, redirige stderr a un archivo separado, captura stdout por separado y guarda `$LASTEXITCODE` inmediatamente. Un `finally` restaura siempre `$ErrorActionPreference`. Con código cero, la validación procesa exclusivamente stdout y muestra stderr como diagnóstico. Con código distinto de cero, el error contiene el código y ambos streams completos.
- Se mantienen `db query --read-only --file <archivo> --workdir $script:TempRoot`; no se añaden opciones remotas.
- Verificación en Windows PowerShell 5.1.26100.9818: `Parser::ParseFile`: **OK**; prueba auxiliar con un `.cmd` que emite ambos streams: **2/2 PASS** (código 7 capturado junto a stdout/stderr; código 0 capturado junto a stdout/stderr; preferencia restaurada en ambos casos).
- **Confirmado:** el manejador anterior mezclaba stderr con stdout y, bajo `Stop`, podía ocultar el estado real detrás de `RemoteException`. **Pendiente:** ejecutar nuevamente la consulta estructural en la instancia aislada para conocer su resultado SQL y continuar la validación. No ejecuté el validador completo ni modifiqué migraciones, snapshot, datos o Supabase remoto.

## Tipos de `information_schema.cardinal_number` en inventario (2026-11-27)

- **Comparación que causaba el error:** `c.character_maximum_length IS DISTINCT FROM e.character_maximum_length`. En `information_schema.columns`, `character_maximum_length` tiene tipo `information_schema.cardinal_number` (dominio entero). La columna homónima de `expected_columns` solo recibía `NULL` para todas las filas (el esquema no declara longitudes varchar), y PostgreSQL infería `text` para esa columna de `VALUES`; por eso intentaba resolver `cardinal_number = text`. `datetime_precision` tenía el mismo riesgo al ser completamente NULL. `ordinal_position` no se consulta ni se serializa en este inventario.
- **Corrección:** `ConvertTo-SqlIntegerLiteral` emite valores como `32::integer` o `NULL::integer`, fijando el tipo de las cuatro columnas de modificadores (`character_maximum_length`, `numeric_precision`, `numeric_scale`, `datetime_precision`) en el CTE. A la izquierda, cada metadato `cardinal_number` se convierte explícitamente a `integer` antes de `IS DISTINCT FROM`. No se aplicaron casts a columnas de texto/booleanas.
- Revisé las otras comparaciones con `information_schema.columns`: nombres, tipos, UDT, nulabilidad, identity y generation comparan texto con texto; indicadores derivados de presencia comparan boolean con boolean; los cuatro modificadores numéricos comparan integer con integer. No se encontraron ordinales serializados como texto.
- **Verificación estática:** parser Windows PowerShell 5.1.26100.9818: **OK**; casos auxiliares `NULL::integer`, longitud 32, numeric precision/scale 14/4 y precisión timestamp 3: **5/5 PASS**; cuatro comparaciones de modificadores comprobadas con cast explícito; `ordinal_position` ausente.
- **Pendiente:** volver a ejecutar la consulta estructural en el proyecto aislado para comprobar la resolución real del operador en PostgreSQL. No ejecuté el validador completo ni toqué migraciones, snapshot, datos o Supabase remoto.

## Transacción explícita para la migración FIFO (2026-11-27)

- La migración completa `20261125192035_fifo_perpetual_inventory.sql` contiene `LOCK TABLE public.stock_movements IN SHARE ROW EXCLUSIVE MODE` como primera sentencia ejecutable. No contiene límites `BEGIN`/`COMMIT` previos ni comandos no transaccionales detectados (`CREATE/DROP INDEX CONCURRENTLY`, `VACUUM`, `ALTER SYSTEM`, `CREATE DATABASE`, `REINDEX CONCURRENTLY`, entre otros).
- Añadí `BEGIN;` inmediatamente antes del `LOCK TABLE` y `COMMIT;` al final, tras todas las DDL, funciones, permisos y triggers. El bloqueo se conserva sin cambios y ahora cubre la migración atómicamente.
- Revisé las ocho migraciones activas: ninguna otra usa `LOCK TABLE` ni contiene sentencias incompatibles con una transacción explícita dentro de la búsqueda estática.
- Comprobaciones: validación estática de límites transaccionales y comandos no transaccionales: **OK**; parser PowerShell del validador: **OK**.
- Clasificación: corrección **CORREGIDA SIN PRUEBA DE EJECUCIÓN**. La reconstrucción completa no se ejecutó, no se hizo reset/push/repair, no se alteró el snapshot y no se contactó Supabase remoto.

La polÃ­tica se limita al proceso hijo. El script no borra ni resetea esa instancia temporal y conserva su ruta para inspeccionarla si hay errores. No ejecutar el bootstrap contra la base local actual.

### ActualizaciÃ³n de validaciÃ³n final (2026-11-27)

Ejecuciones de esta sesiÃ³n, sobre la base local existente salvo donde se indica:

- ` .\node_modules\.bin\supabase.cmd test db` (sin espacio inicial al ejecutar): **cÃ³digo 0**. Destino informado por CLI: `local stack (127.0.0.1:54322)`. `fifo_perpetual_inventory.test.sql`: PASS; `purchase_expenses.test.sql`: PASS; `Files=2, Tests=84`; `Result: PASS`.
- `npx.cmd tsc --noEmit`: **cÃ³digo 0**, sin errores.
- `npm.cmd run lint`: **cÃ³digo 0**, ESLint sin errores.
- `npm.cmd run build`: **cÃ³digo 0**, compilaciÃ³n y generaciÃ³n de 19 pÃ¡ginas estÃ¡ticas completadas.
- El validador aislado `scripts/validate-supabase-rebuild.ps1`, ejecutado previamente con `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...`, se detuvo en preflight con `Docker CLI is required`, antes de crear la instancia temporal. No hay evidencia de aplicaciÃ³n de migraciones sobre una base vacÃ­a.

ClasificaciÃ³n actualizada:

- Suites pgTAP en la base local existente: **CORREGIDO Y VERIFICADO** (84/84 en la ejecuciÃ³n de esta sesiÃ³n).
- TypeScript, ESLint y build: **CORREGIDO Y VERIFICADO** (cÃ³digos 0).
- ReconstrucciÃ³n aislada desde cero y pgTAP sobre ella: **BLOQUEADO** por falta de Docker; el candidato snapshot + ocho migraciones sigue **PENDIENTE** hasta validarlo.
- No se realizaron operaciones en Supabase remoto, `db push`, `db reset`, `migration repair`, ni operaciones de borrado.


## Endurecimiento del validador y corte del baseline (2026-11-27)

Esta sección corrige y reemplaza la estrategia descrita anteriormente en esta auditoría. El validador **no fue ejecutado**, según la instrucción del propietario. No se afirma una reconstrucción funcional.

### Correspondencia entre snapshot y migraciones

| Migración | Cambio principal | Evidencia en `remote_public_schema.sql` | Decisión para una base temporal limpia |
|---|---|---|---|
| `20261125141600` | 13 índices de relaciones | Los 13 nombres y sus pares tabla/columnas aparecen en el snapshot. | Incluida en el baseline; no se ejecuta de nuevo. |
| `20261125141718` | Revoca `SELECT` de `purchase_totals` para clientes | El ACL del snapshot concede a `authenticated` solo `INSERT, DELETE, MAINTAIN, UPDATE`; no concede `SELECT` a `authenticated`, `anon` ni `PUBLIC`. | Efecto representado; no se ejecuta de nuevo. |
| `20261125141738` | Restringe `create_product_with_stock` | El snapshot contiene `REVOKE ALL` para `PUBLIC` y concede la función a `service_role`; no concede `EXECUTE` a `authenticated`. | Efecto representado; no se ejecuta de nuevo. |
| `20261125144721` | Reemplaza `cash_account_balances` con `security_invoker` y permisos limitados | El snapshot contiene esa vista con `security_invoker=true`, lectura para `authenticated` y acceso completo para `service_role`. | Efecto representado; no se ejecuta de nuevo. |
| `20261125192035` | FIFO: columnas de costos, capas, asignaciones, revisiones, vistas, RPC y trigger | El snapshot no contiene `cost_status`, las tres tablas FIFO ni las vistas FIFO. | Posterior: se aplica desde el archivo activo. |
| `20261126003000` | `purchase_expenses`, políticas, trigger y guard | El snapshot no contiene la tabla, políticas, trigger ni función. | Posterior: se aplica desde el archivo activo. |
| `20261126004000` | Reemplaza `receive_purchase` para distribuir gastos | El snapshot no contiene `purchase_expenses`; la función depende de esa tabla. | Posterior: se aplica después de la migración de gastos. |
| `20261127175107` | Impide `verified` directo y rechaza estado nulo en RPC de compra | El snapshot no contiene esa RPC. FIFO crea la función inicial; esta migración fija la regla final. | Posterior: se aplica al final. |

Las primeras cuatro copias de `migration_hold_20261125` coinciden por SHA-256 con sus archivos activos. La copia histórica FIFO **no** coincide: el archivo activo agrega el rechazo explícito de `NULL`/`verified` en la RPC y revocaciones `EXECUTE` para las funciones FIFO de trigger. La migración 8 vuelve a definir la RPC de compra con la regla final. No se modificó ninguna copia histórica ni migración en esta fase.

El baseline propuesto y codificado para la instancia temporal es, por tanto, el snapshot sin modificar más únicamente las migraciones `20261125192035`, `20261126003000`, `20261126004000` y `20261127175107`, aplicadas con `supabase migration up` normal. Las migraciones 1–4 se conservan como historial del repositorio, pero no se ejecutan sobre el snapshot ni se insertan en `schema_migrations`. No se usa `--include-all`.

### Cambios directos de PostgreSQL y límite de evidencia

El catálogo local consultado anteriormente tiene 29 tablas públicas, 7 vistas de aplicación, 44 funciones de aplicación, 99 índices, 11 triggers, 50 políticas y 204 restricciones; los nombres de objetos adicionales del snapshot y las migraciones explican ese inventario. El historial `supabase_migrations.schema_migrations` sigue ausente, así que no permite fechar ni atribuir las escrituras manuales. La corrección directa conocida de `add_purchase_item_with_cost_status` está representada por la migración 8; las modificaciones FIFO/permisos de la versión activa están representadas en la migración 5. **No hay evidencia suficiente para afirmar que no exista alguna diferencia de definición o ACL aplicada directamente al PostgreSQL local**: eso requiere comparar las definiciones completas del catálogo local con el resultado aislado. No consulté Supabase remoto.

### Cambios del validador

- Genera un `project_id` de 8 dígitos hexadecimales y exige que la configuración temporal retenga exactamente ese valor y sea distinta de `elite-gamma-manager`.
- Transforma solo propiedades de puerto identificadas en `config.jsonc`; valida ocho puertos distintos, libres en la comprobación y disjuntos de los puertos configurados del proyecto actual. Repite la comprobación antes de iniciar.
- Ejecuta antes de `supabase start` `supabase config validate --workdir <directorio-temporal>`. La ayuda local de CLI 3.4.0 confirma que este comando es local, valida sintaxis/claves/valores, no inicia servicios ni contacta la API de Supabase.
- Identifica PostgreSQL usando las etiquetas exactas `com.docker.compose.project=<project_id temporal>` y `com.docker.compose.service=db`; vuelve a comprobar las etiquetas e imagen con `docker inspect` antes de copiar el snapshot. Cero o más de un contenedor candidato provoca aborto.
- Prueba solapamiento de objetos post-baseline antes de cargar el snapshot; comprueba integridad SHA-256 de la copia. Copia solo migraciones 5–8 y comprueba sus hashes; no ejecuta `--include-all`.
- La comprobación de catálogo deriva de los SQL versionados las tablas y columnas esperadas y los nombres de restricciones, índices, vistas, funciones, triggers y políticas. Comprueba además PK, FKs y tablas destino seleccionadas, definición de vistas críticas, firmas/arity de funciones, cuerpo y `search_path` de funciones críticas, tabla/función/tiempo de triggers, expresiones de políticas críticas, RLS y permisos de las RPC/tablas/vistas sensibles. Las cantidades se informan, pero no bastan para aprobar la estructura.
- Ante un error conserva directorio y stack temporal, imprime `project_id` y ruta y da `supabase stop --workdir <directorio-temporal>`, que apunta exclusivamente a ese proyecto y no elimina volúmenes. No tiene limpieza automática, `docker system prune`, parada del proyecto actual, `db reset`, `db push` ni `migration repair`.

### Estado de validación

- Mapeo estático de snapshot/migraciones y copias históricas: **CORREGIDO Y VERIFICADO** mediante inspección de SQL y comparación SHA-256 de archivos.
- Diseño y parser PowerShell del validador: **CORREGIDO SIN VALIDACIÓN COMPLETA**. `Parser::ParseFile` terminó con `PowerShell parse: OK`; el validador no se ejecutó.
- Reconstrucción en instancia temporal, catálogo completo y 84 pgTAP: **PENDIENTE**. Debe ejecutarse después de revisar este cambio; hasta entonces no se afirma que el snapshot más migraciones arranque correctamente ni que pase pgTAP.
- Identificación exhaustiva de cualquier diferencia manual en la base local actual: **PENDIENTE**; requiere extraer/comparar sus definiciones completas. No se modificó esa base en esta fase.

Comando para una futura validación aprobada, desde la raíz del repositorio:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\validate-supabase-rebuild.ps1
```


## Validación final de la instancia temporal `cca4209d` (2026-11-27)

El propietario reportó que el snapshot y las cuatro migraciones quedaron aplicados. No detuve, reinicié ni reconstruí esa instancia.

### Resultados de esta ejecución

- **Generación del inventario: PASS.** Extraje y ejecuté únicamente el bloque de construcción de `$structureQuery` de la versión actual del validador, con las funciones auxiliares actuales y los archivos versionados del snapshot y las migraciones 5–8. No ejecuté el cuerpo del validador ni llamadas de inicio/parada de Supabase. Regeneré `C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d\supabase\structure-inventory.sql`: 114,068 bytes, UTF-8 sin BOM, una sentencia `WITH`, SHA-256 `E0EFB319476C97993A6C85122632A8EFF0F45B002C48DD0587D507083D8148BA`. Incluye los casts `integer` corregidos.
- **Identidad/configuración local: PASS.** El config temporal parseado con JSON5 indica `project_id=cca4209d`, DB port `56149` y `remotes=[]`. La CLI resolvió el destino como `local stack (127.0.0.1:56149)`; no se usó `--remote`, `--linked` ni URL.
- **Consulta estructural: FAIL DE EJECUCIÓN / VEREDICTO ESTRUCTURAL NO EVALUADO.** `supabase db query --read-only --file <SQL regenerado> --workdir <TempRoot>` devolvió exit code 1 y JSON `DbConnectError`: `ECONNREFUSED 127.0.0.1:56149`. stdout conserva el error completo y stderr contiene el diagnóstico `Target: local stack (127.0.0.1:56149)`. PostgreSQL no aceptó la conexión; por tanto la consulta SQL no llegó a evaluar operadores ni produjo informe `structure_ok`. No se confirma ni se descarta ninguna discrepancia estructural.
- **pgTAP FIFO y Purchase expenses: FAIL DE EJECUCIÓN / 0 TESTS EJECUTADOS.** `supabase test db --workdir <TempRoot>` devolvió exit code 1 con el mismo `DbConnectError` al puerto 56149. El comando terminó antes de ejecutar los archivos de prueba. No hay conteos PASS/FAIL internos de pgTAP porque no se ejecutó ningún caso.
- **Entorno:** la CLI reportó `ECONNREFUSED`; además, el ejecutable Docker no está disponible en el PATH de esta sesión. No intenté iniciar, detener ni reiniciar el stack, siguiendo la instrucción del propietario.

### Estado final

- Construcción y escritura del SQL actual: **PASS**.
- Consulta PostgreSQL estructural: **FAIL por conectividad; resultado estructural pendiente**.
- Suite FIFO: **FAIL de ejecución por conectividad; 0 casos ejecutados**.
- Suite Purchase expenses: **FAIL de ejecución por conectividad; 0 casos ejecutados**.
- Discrepancias estructurales encontradas: **no evaluables**; no se obtuvo respuesta SQL.
- Limitación para completar la auditoría: el PostgreSQL de `cca4209d` debe estar escuchando en `127.0.0.1:56149` para ejecutar la consulta regenerada y pgTAP. No realicé operaciones sobre el stack, migraciones, snapshot, datos ni Supabase remoto.
## Cierre de validación funcional en `cca4209d` (27-11-2026)

Esta sección sustituye los estados de conectividad pendientes registrados en el intento anterior de `cca4209d`. Se trabajó contra el stack que ya estaba levantado en `127.0.0.1:56149`; no se inició, detuvo ni reconstruyó. No hubo consultas ni modificaciones remotas.

### Corrección del manifiesto de funciones

- **CORREGIDA Y VERIFICADA:** `scripts/validate-supabase-rebuild.ps1` conserva el arreglo que devuelve `ConvertFrom-Json` e itera cada argumento individual. Antes, Windows PowerShell 5.1 podía enumerar el JSON por el pipeline como un único elemento y concatenar nombres y tipos en una identidad inválida como `uuid p_purchase_id uuid ...`.
- La identidad esperada ahora contiene únicamente esquema, nombre y tipos (`public.add_purchase_item(uuid,uuid,uuid,integer,numeric)`). Los nombres de parámetros quedan en una CTE separada y se cotejan por posición con `pg_proc.proargnames`. Los argumentos OUT no forman parte de la identidad; IN, INOUT y VARIADIC sí. Las funciones inesperadas se presentan con `pg_get_function_identity_arguments(oid)`; no se pasa `pg_get_function_arguments()` a `to_regprocedure`.
- Parser PowerShell: **PASS** con `System.Management.Automation.Language.Parser::ParseFile`. Pruebas auxiliares de declaración de argumentos: **5/5 PASS** (array, typmod numérico, modo OUT, tipo mult palabra y tipo compuesto calificado).
- Consulta read-only directa de `to_regprocedure('public.add_purchase_item(uuid,uuid,uuid,integer,numeric)')`: **PASS**, `resolves=true`. PostgreSQL devolvió `p_business_id uuid, p_purchase_id uuid, p_product_id uuid, p_quantity integer, p_original_unit_cost numeric` mediante `pg_get_function_identity_arguments`.

### Inventario estructural

- **EJECUCIÓN SQL: PASS**, exit code 0, mediante `supabase db query --read-only --file ... --workdir C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d`.
- Archivo generado: `C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d\structure-inventory.sql`; 130,163 bytes; SHA-256 `25333CEE510E2BD471E0D50BBEC85B00161E7A6CF5CB3F73C713CA44683D7378`. El inventario reportó 29 tablas, 350 columnas, 50 políticas y las 4 migraciones posteriores.
- Firmas esperadas, aridades y nombres de parámetros: **PASS**, sin diferencias. Columnas, restricciones, índices, triggers, vistas, RLS y políticas: **PASS** en sus listas de discrepancias. La verificación de columnas de `purchase_expenses` se completó con sus 7 columnas. Se corrigió el fragmento esperado para `inventory_fifo_return_cogs` (`origin_sale_item_id`) con base en la definición versionada de la vista, y la comparación de columnas generadas normaliza espacios en la expresión usando un literal regex tipado.
- **VEREDICTO ESTRUCTURAL GLOBAL: FAIL**, por una diferencia de ACL concreta: `cash_balance_view_anon_denied=false`. El `relacl` efectivo de `public.cash_account_balances` concede privilegios a `anon` (`arwdDxtm` en la salida de PostgreSQL), mientras el manifiesto exige denegar SELECT a `anon`; el snapshot concede SELECT a `authenticated` y ALL a `service_role`. No revoqué permisos durante una validación read-only. Este ACL requiere corrección/decisión del propietario antes de declarar la estructura conforme.

### pgTAP

Comando ejecutado dos veces contra el mismo `--workdir`, última ejecución exit code 0:

```powershell
.\node_modules\.bin\supabase.cmd test db 'supabase/tests/fifo_perpetual_inventory.test.sql' 'supabase/tests/purchase_expenses.test.sql' --workdir 'C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d'
```

Resultado final: **PASS**, `Files=2, Tests=84`, FIFO y Purchase expenses informaron `ok`; `Result: PASS`.

### Estado de auditoría

- Firma de `add_purchase_item`, separación de identidades/nombres y ejecución del inventario: **CORREGIDO Y VERIFICADO**.
- FIFO: **CORREGIDO Y VERIFICADO**, 69 casos incluidos en 84/84.
- Purchase expenses: **CORREGIDO Y VERIFICADO**, 15 casos incluidos en 84/84.
- ACL de `anon` sobre `cash_account_balances`: **PENDIENTE**; es la única discrepancia que mantiene `structure_ok=false`.
- No se cambiaron migraciones, snapshot, datos de negocio ni Supabase remoto. No se ejecutó `start`, `stop`, `db reset`, `db push`, `migration repair` ni reconstrucción.
## Reejecución final solicitada (2026-11-28)

Esta reejecución reemplaza los resultados de generación y consulta del 27-11-2026. El stack temporal ya estaba disponible en `127.0.0.1:56149`; comprobé TCP y lo usé mediante `--workdir`. No ejecuté `start`, `stop`, reconstrucción, reset, `db push`, `migration repair` ni comandos remotos.

### Identidad de funciones

- `scripts/validate-supabase-rebuild.ps1` construye la identidad desde el snapshot/migraciones como `esquema.nombre(tipos...)`; nombres y posiciones se conservan en `expected_function_parameters` y se comparan aparte con `pg_proc.proargnames`.
- Para objetos del catálogo el inventario usa `pg_get_function_identity_arguments(p.oid)`. No entrega `pg_get_function_arguments()` a `to_regprocedure`.
- La prueba read-only directa de `to_regprocedure('public.add_purchase_item(uuid,uuid,uuid,integer,numeric)')` terminó exit code 0 y devolvió `resolves=true`; la identidad del catálogo fue `p_business_id uuid, p_purchase_id uuid, p_product_id uuid, p_quantity integer, p_original_unit_cost numeric`.
- El parser de PowerShell terminó **PASS**. El query mostró cero firmas, aridades o nombres de parámetros discrepantes.

### Inventario estructural

- Regeneré `C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d\structure-inventory.sql` ejecutando solo el bloque de generación actual del validador sobre el snapshot y las migraciones versionadas, sin ejecutar el cuerpo que crea o inicia stacks. El archivo tiene 130,166 bytes, UTF-8 sin BOM, SHA-256 `83C173475A4F5E358515344E2A76FA30668F62E68933172F777036B8C7D2F1CF`.
- Comando: `supabase db query --read-only --file <TempRoot>\structure-inventory.sql --workdir <TempRoot>`. **Exit code 0**; la CLI indicó `Target: local stack (127.0.0.1:56149)`.
- Resultado de comparaciones: **29 tablas, 350 columnas, 50 políticas, 4 migraciones**. Sin diferencias en columnas, constraints, PK/FK, índices, vistas/definiciones, funciones/identidades/nombres/aridades, triggers, RLS ni políticas.
- **Veredicto estructural global: FAIL** únicamente por `grants.cash_balance_view_anon_denied=false`. El catálogo del view `public.cash_account_balances` contiene ACL con permisos para `anon` (`arwdDxtm`). No modifiqué ese ACL.

### pgTAP

Comando final contra el mismo `--workdir`:

```powershell
.\node_modules\.bin\supabase.cmd test db 'supabase/tests/fifo_perpetual_inventory.test.sql' 'supabase/tests/purchase_expenses.test.sql' --workdir 'C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d'
```

**Exit code 0 — PASS.** FIFO y Purchase expenses informaron `ok`; `Files=2, Tests=84, Result: PASS`.

### Estado

- Firmas de función y comparación separada de nombres: **CORREGIDA Y VERIFICADA**.
- SQL del inventario y su ejecución local: **CORREGIDOS Y VERIFICADOS**; veredicto global de estructura **PENDIENTE** por el ACL anónimo indicado.
- FIFO: **CORREGIDA Y VERIFICADA**, incluida en 84/84.
- Purchase expenses: **CORREGIDA Y VERIFICADA**, incluida en 84/84.
- Permiso `anon` sobre `cash_account_balances`: **PENDIENTE** de decisión y corrección segura; no se cambió esquema durante esta solicitud.
## Inspección ACL enfocada: `public.cash_account_balances` (2026-11-28)

**Conclusión: B. ACL incorrecto según la migración versionada; la corrección es necesaria.** No ejecuté la corrección SQL, conforme a la instrucción de solo lectura.

### Evidencia PostgreSQL

Consulta ejecutada con `supabase db query --read-only --file cash-account-balances-acl-20261128.sql --workdir C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d`; exit code **0**, destino informado por CLI: `local stack (127.0.0.1:56149)`. Resultado guardado en `C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d\cash-account-balances-acl-20261128.stdout.txt`.

- Objeto: `public.cash_account_balances`, relkind `v` (view), propietario `postgres`, `security_invoker=true`.
- `relacl`: `{postgres=arwdDxtm/postgres,anon=arwdDxtm/postgres,authenticated=arwdDxtm/postgres,service_role=arwdDxtm/postgres}`.
- `anon` tiene efectivos **SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES y TRIGGER**; las siete comprobaciones `has_table_privilege` devolvieron `true`.
- `aclexplode` mostró entradas directas para `anon`, `authenticated`, `postgres` y `service_role`, concedidas por `postgres`; cada entrada de esos roles contiene los privilegios del ACL indicado. No apareció entrada de `PUBLIC`.
- La expansión de membresías de `anon` solo devolvió el propio rol (`depth=0`); no se observó pertenencia a otros roles relevantes.
- RLS: `relrowsecurity=false`, `relforcerowsecurity=false`. Es un view, y `pg_policies` no devolvió políticas para este objeto.

### Contraste versionado

- `supabase/migrations/20261125144721_add_rls_safe_cash_account_balances_view.sql` define el view como `security_invoker=true`, ejecuta `REVOKE ALL ON TABLE public.cash_account_balances FROM PUBLIC, anon, authenticated` y después concede `SELECT` únicamente a `authenticated, service_role`.
- `supabase/recovery/remote_public_schema.sql` vuelve a definir el view y, en su sección de ACL, contiene `GRANT ALL` a `service_role` y `GRANT SELECT` a `authenticated`; no contiene para este view el `REVOKE` a `PUBLIC`/`anon` de la migración.
- Las migraciones activas posteriores inspeccionadas no añaden una concesión a `anon` para este view.

### Hechos y límite de procedencia

Está comprobado que el ACL efectivo contradice el `REVOKE` explícito de la migración y el modelo de permisos que valida el comparador. También está comprobado que el snapshot no representa esa revocación de forma explícita. El catálogo actual permite ver el ACL y el otorgante, pero no prueba cuándo ni por qué se añadió la entrada a `anon`; no consulté `pg_default_acl` ni atribuyo el origen a defaults, restauración o escritura manual.

Estado: discrepancia **PENDIENTE de corregir en el artefacto/proceso de baseline correspondiente y validar localmente**. No ejecuté `GRANT`, `REVOKE`, DDL, resets ni operaciones remotas; no cambié snapshot ni migraciones.
## Revalidación ACL de `cash_account_balances` (2026-11-28)

Se aplicaron en el stack local existente `cca4209d` únicamente las dos sentencias ACL de `20261125144721_add_rls_safe_cash_account_balances_view.sql`, cada una como consulta separada con `--workdir C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d`:

```sql
REVOKE ALL ON TABLE public.cash_account_balances FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.cash_account_balances TO authenticated, service_role;
```

Ambos comandos terminaron exit code 0 y la CLI informó `local stack (127.0.0.1:56149)`. No se alteraron definición del view ni datos.

### ACL después de aplicar la migración

Una consulta read-only sobre el objeto devolvió exit code 0:

- `anon`: sin ACL directo y sin permisos efectivos de SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES o TRIGGER.
- `PUBLIC`: sin entrada en `aclexplode`.
- `authenticated`: solo SELECT directo y efectivo.
- `service_role`: **no cumple “solo SELECT”**. Su ACL efectivo conserva `arwdDxtm` (ALL, incluido MAINTAIN) y la comprobación del comparador `cash_balance_view_service_role_select_only` es `false`.

La causa comprobable de esta diferencia está en las instrucciones versionadas: la línea `REVOKE` de la migración omite `service_role`; la siguiente `GRANT SELECT` es aditiva. Además, `remote_public_schema.sql` contiene `GRANT ALL ON TABLE public.cash_account_balances TO service_role` y `GRANT SELECT ... TO authenticated`, pero no contiene el `REVOKE` a `PUBLIC`, `anon` y `authenticated`. No se atribuye históricamente el ACL de `anon` a un default u otra fuente; PostgreSQL no conserva aquí esa procedencia y no se consultó `pg_default_acl`.

### Comparación completa y pgTAP

- Inventario generado desde el bloque actual de `scripts/validate-supabase-rebuild.ps1`: `C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d\structure-inventory.sql`, 133,620 bytes, SHA-256 `08A2DB618B5D785D3665D25B29A4F6AA331C4E39357BADAE7C7286FF010398DA`.
- `supabase db query --read-only --file ... --workdir ...`: **exit code 0**. 29 tablas, 350 columnas, 50 políticas y 4 migraciones. Todas las listas de discrepancias estructurales están vacías; firmas, aridades, nombres de argumentos, columnas, constraints, PK/FK, índices, vistas, triggers, RLS y políticas pasan. El veredicto agregado es **FAIL únicamente** por `cash_balance_view_service_role_select_only=false`.
- `supabase test db 'supabase/tests/fifo_perpetual_inventory.test.sql' 'supabase/tests/purchase_expenses.test.sql' --workdir ...`: **exit code 0, Files=2, Tests=84, Result: PASS**.
- `System.Management.Automation.Language.Parser::ParseFile` sobre el validador: **PASS**.

### Reconstrucción limpia

Añadí al proceso aislado de `scripts/validate-supabase-rebuild.ps1`, después de aplicar las cuatro migraciones posteriores y mediante el contenedor temporal ya identificado, la repetición de las dos sentencias exactas de la migración. Esto evita que el snapshot deje permisos de `anon`/`PUBLIC` sin revocar y no cambia el snapshot original. La sintaxis PowerShell pasa; no ejecuté el reconstruidor ni inicié otro stack.

**Estado de cierre: PENDIENTE.** `anon`, `PUBLIC` y `authenticated` ya coinciden con el estado pedido. La instrucción vigente de aplicar exclusivamente el ACL de la migración no puede dejar `service_role` solo con SELECT porque no revoca sus permisos previos y el snapshot le concede ALL. Para que el comparador completo pase, el ACL versionado/proceso requiere una instrucción adicional `REVOKE ALL ... FROM service_role` antes del `GRANT SELECT`; no la ejecuté ni la añadí porque no forma parte de las instrucciones ACL exactas autorizadas para esta aplicación.
## Cierre versionado del ACL de `cash_account_balances` (2026-11-28)

Esta seccion sustituye el estado PENDIENTE del addendum anterior: la migracion 20261128203415 ya fue aplicada y la validacion final pasa.

### Revisión de uso

Inspeccioné los usos en `src`: la vista se consulta desde `src/app/page.tsx` y `src/app/finanzas/page.tsx` mediante `.select(...)`. No encontré cliente ni credencial `service_role` en el código de aplicación; la búsqueda de `service_role` en `src/app`, `src/lib` y `src/components` solo encontró un mensaje de validación que prohíbe usar esa clave pública. No hay uso de escritura de `service_role` sobre esta vista.

Antes de la migración, PostgreSQL confirmó que `service_role` no tenía membresías de otros roles (solo profundidad 0), así que no había herencia de rol que pudiera conservar permisos en esta vista tras revocar su ACL directo.

### Migración y prueba

- Creé `supabase/migrations/20261128203415_restrict_cash_account_balances_service_role.sql` mediante `supabase migration new restrict_cash_account_balances_service_role`; la ayuda CLI indica `Local only`. No se editaron migraciones históricas.
- La nueva migración revoca todos los privilegios de `service_role` sobre `public.cash_account_balances` y concede SELECT. SHA-256: `11696FA832EF8EF2F76785402410C632CF3BC0E6B20465783F546A5282760949`.
- Añadí `supabase/tests/cash_account_balances_acl.test.sql` con 26 aserciones: SELECT y denegación de los otros seis privilegios para `service_role`; ACL directo exactamente SELECT; sin membresías heredadas; conserva controles para `anon`, `PUBLIC` y `authenticated`. SHA-256: `1BD0A3E06F46676B2A171612FE0298A2EEAAD74E25AA851F9C9514A5366EF96A`.
- Actualicé `scripts/validate-supabase-rebuild.ps1`: incluye la migración `20261128203415`, espera cinco migraciones post-baseline y verifica 110 pruebas pgTAP. `Parser::ParseFile`: **PASS**.

### Ejecución local existente

Copié exclusivamente la nueva migración y el nuevo test al proyecto temporal `cca4209d`, verificando SHA-256. El historial anterior tenía exactamente las versiones `20261125192035`, `20261126003000`, `20261126004000`, `20261127175107`.

Comando aplicado: `supabase migration up --workdir C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d` (sin `--include-all`). **Exit code 0**. La CLI informó como única migración aplicada `20261128203415_restrict_cash_account_balances_service_role.sql`, destino `local stack (127.0.0.1:56149)`.

- ACL e inventario completo: `supabase db query --read-only --file <TempRoot>\structure-inventory.sql --workdir <TempRoot>`, **exit code 0**, `structure_ok=true`. Totales: 29 tablas, 350 columnas, 50 políticas, 5 migraciones post-baseline. Todas las listas de discrepancias vacías; todos los checks de permisos en true (`anon` denegado, `PUBLIC` denegado, `authenticated` solo SELECT, `service_role` solo SELECT).
- SQL del inventario: 133,620 bytes; SHA-256 `B840A22A12FFAE2FDFDB3DD05374CAE7C639BA10CD941B1253F979ACF7F3A759`.
- pgTAP: `supabase test db --workdir C:\Users\daniv\AppData\Local\Temp\elite-gamma-rebuild-cca4209d`, **exit code 0; Files=3, Tests=110, Result: PASS**. Pasaron FIFO, Purchase expenses y la nueva suite de ACL.

### Estado final

ACL de `public.cash_account_balances`: **CORREGIDO Y VERIFICADO**. Comparación estructural: **PASS**. pgTAP: **PASS, 110/110**. La corrección queda versionada en la migración nueva y cubierta por el importador de reconstrucción y pruebas. No se reconstruyó el stack; no se modificaron el snapshot, datos de negocio, la base original ni Supabase remoto.
## Diagnóstico del error Dashboard FIFO en la base local habitual (2026-11-28)

**Resultado: CORREGIDO SIN PRUEBA COMPLETA del Dashboard; PENDIENTE validar la conexión del frontend al stack local.** No se aplicó migración ni se modificaron datos.

### Evidencia local

- `supabase migration list --local --workdir .` — **exit code 0**, destino `127.0.0.1:54322`; enumera como aplicadas localmente las nueve versiones activas: `20261125141600`, `20261125141718`, `20261125141738`, `20261125144721`, `20261125192035`, `20261126003000`, `20261126004000`, `20261127175107`, `20261128203415`.
- `supabase/migrations/20261125192035_fifo_perpetual_inventory.sql` — crea `public.inventory_fifo_product_balances` mediante `CREATE OR REPLACE VIEW`; es una vista (`relkind = v`), no tabla ni vista materializada. Concede SELECT a `authenticated`.
- `supabase db query --read-only --file <diagnóstico> --workdir .` — **exit code 0** en la base habitual. `to_regclass` resolvió la vista; `has_table_privilege('authenticated', ..., 'SELECT') = true`, INSERT para authenticated = false y SELECT para anon = false. La definición coincide con la vista de la migración.
- `supabase db query --workdir . "NOTIFY pgrst, 'reload schema';"` — **exit code 0**, respuesta `NOTIFY`, destino local `127.0.0.1:54322`. Se pidió recargar la caché de esquema local de PostgREST.
- Consulta read-only de agregados sobre la vista — **exit code 0**; la vista ejecuta y devuelve cero filas de productos, stock, capas y valorización. Esta base local no contiene fixtures de inventario con los que validar un importe FIFO no nulo.
- Puerto PostgreSQL `54322` y API local `54321`: escuchando. La CLI no pudo inspeccionar la salud de contenedores (`docker` y `podman` no están disponibles en PATH); `psql` tampoco está instalado.

### Causa y limitación

La vista no falta en la base local y su migración ya está registrada, así que no corresponde ejecutar migraciones. El error inicial es compatible con caché de esquema PostgREST desactualizada; se envió la recarga local, pero no se pudo probar una petición autenticada del Dashboard contra esa API.

La comprobación de configuración mostró que `.env.local` apunta a un host Supabase externo (`APP_TARGET=NON_LOCAL`). Por la restricción de no contactar Supabase remoto, no se envió ninguna solicitud a ese host. Por lo tanto, la captura del Dashboard no queda atribuida al stack local y el recorrido completo del navegador permanece pendiente. Para validar localmente, el propietario debe configurar el frontend para usar `http://127.0.0.1:54321` y la publishable key/anon key local correspondiente, reiniciar Next.js y abrir el Dashboard; no se cambió `.env.local` ni se alteraron credenciales.

### Archivos afectados

- `AUDIT_STATUS.md` — añadido este resultado diagnóstico.

No se modificaron migraciones, el Dashboard, el snapshot, las credenciales, datos, Supabase remoto ni la base local mediante DDL/DML. No se ejecutó `db reset`, `db push` ni migration repair.

## Fases 2–7: comparación LOCAL vs WEB (2026-11-28)

Alcance: consultas de solo lectura sobre la base local habitual y Supabase WEB. No se cambiaron datos, migraciones, variables de entorno, revisiones FIFO ni usuarios. No se repitió la prueba FIFO aislada.

### Resultado comparativo

| Área | LOCAL | WEB | Resultado |
|---|---|---|---|
| Estructura de aplicación | 432 columnas, 204 constraints, 44 funciones, 99 índices, 7 vistas, 11 triggers de aplicación, 29 estados RLS y 50 políticas | Mismos conteos; fingerprints estructurales idénticos por categoría | **PASS** para objetos de aplicación. Se excluyeron objetos propiedad de extensiones y triggers internos de FK. El inventario de esta fase no vuelve a certificar ACL; véase la sección de ACL anterior. |
| Historial de migraciones | CLI reportó las 9 versiones del repositorio; una consulta SQL directa no encontró `supabase_migrations.schema_migrations` | CLI reportó las mismas 9 versiones | **PENDIENTE**: la evidencia SQL local contradice la salida de la CLI. No se inventó ni reparó historial. No afirmar que el ledger local está alineado hasta resolver esa discrepancia de forma no destructiva. |
| Datos comerciales | 28 tablas comparadas por cantidad y fingerprint de contenido | Las mismas 28 cantidades y fingerprints; coinciden | **PASS** para las tablas comparadas. No se reimportaron datos. La tabla de auditoría FIFO tiene 4 eventos en ambos lados y coincide su contenido lógico (fingerprint `e48627286aa1cd33022a8b2816913065`); sus IDs/fechas generados no se usaron como criterio de igualdad. |
| Auth | 1 usuario, UUID propietario `00ad8560-5fc7-4509-a278-a26e401dbc00`, 1 identidad | Mismo usuario/UUID e identidad; fingerprint de identidad `cb25391ffa044bb0e722f3236da88c27` | **PASS**. No se consultaron ni copiaron sesiones o refresh tokens. |
| Costos de catálogo | 4 productos Redragon tienen los importes indicados y `cost_status=pending_review` | Los mismos importes y estados | **CORREGIDO SIN PRUEBA COMPLETA / PENDIENTE** para documentar a nivel de producto. El código actual solo crea productos y no expone una edición de `products.cost_status`; la revisión FIFO existente modifica capas, no el estado de catálogo. No se alteró ningún producto ni Logitech. |
| FIFO | Fase 1 confirmada previamente: cuatro capas/revisiones alineadas; 0 pendientes y 0 desconocidas en WEB | Igual según resultado confirmado | **PASS heredado**: prueba aislada 71/71, no repetida en esta fase. No hubo movimientos ni revisiones nuevos. |

### Costos Redragon leídos

- Shiva negro `14335b47-6583-459c-80ca-5262dd8afdc1`: S/ 106.47.
- Kumara negro + keycaps `25587718-a361-44c3-becf-749dc85d9b1b`: S/ 136.89.
- Kumara blanco + keycaps `6bdc73b1-df0d-4062-aa9c-e28691b078d1`: S/ 136.89.
- Combo Kumara + Griffin `4a6c21fc-1527-495a-a6ec-0346215f8a72`: S/ 190.13.

Los importes coinciden en LOCAL y WEB. El estado pendiente indica que no se documentaron en el catálogo. La fuente indicada por el propietario es el Excel; no se afirma que existan facturas. No hay un flujo de aplicación existente para registrar esa evidencia en los productos. Se requiere implementar o autorizar un flujo de documentación de costo de catálogo antes de cambiar esos estados; no se sustituyó por la revisión de capas FIFO.

### Evidencia y limitaciones

- Estructura: fingerprints normalizados iguales por cada categoría indicada; objetos de extensiones excluidos para comparar el esquema propio de la aplicación.
- Datos: 28 tablas de negocio con comparación de conteo y fingerprint por contenido; coincidencia completa. Cuatro eventos de revisión comparados por sus campos lógicos, sin exigir igualdad de IDs/fechas generados independientemente.
- Auth: comparación de conteos, UUID esperado e identidad. No se probaron credenciales en esta fase porque el inicio de sesión local ya estaba confirmado.
- Migraciones: salida de CLI 9/9 coincidente, pero la consulta directa a la tabla local de historial informó que no existe. Es una limitación real pendiente; no se ejecutó `migration repair`.
- FIFO: se conserva el resultado aprobado 71/71 de la fase anterior como evidencia previa, no como prueba ejecutada en esta fase.

**Cierre de fases:** datos comerciales, estructura de aplicación y Auth comparados y coincidentes. La sincronización total no se declara cerrada mientras siga pendiente la discrepancia del ledger local y la documentación de `products.cost_status` mediante un flujo legítimo de catálogo.


## Continuación de sincronización y documentación de costos de catálogo (2026-11-28)

### Historial de migraciones

- Antes de reconciliar, el stack local habitual respondió en `127.0.0.1:54322` y `to_regclass('supabase_migrations.schema_migrations')` devolvió NULL.
- Verifiqué con consultas read-only los efectos identificadores de las nueve versiones existentes: índices de la versión 20261125141600; ACL/función legacy y vista de las versiones 20261125141718 y 20261125141738; vista de caja; objetos/columnas FIFO; gastos de compra y su trigger; función de recepción de gastos; validación de estado de compra; ACL de service_role. Los nueve marcadores dieron true.
- Comando local-only ejecutado: `supabase migration repair --status applied 20261125141600 20261125141718 20261125141738 20261125144721 20261125192035 20261126003000 20261126004000 20261127175107 20261128203415 --workdir .`. Exit code 0. No se cambió esquema ni se reparó WEB.
- Verificación posterior: `supabase_migrations.schema_migrations` existe y tiene 9 versiones; `supabase migration list --workdir .` muestra nueve aplicadas en el target local habitual y la versión nueva 20261129005952 pendiente.

Salida de `supabase migration list --workdir .` (target local; el campo `local` es la lista de archivos y `remote` representa el historial del target actual, que aquí es la DB local):

```text
Target: local stack (127.0.0.1:54322)
Skipping migration 20261125192035_fifo_perpetual_inventory.sql.20261125_180947.bak... (file name must match pattern "<timestamp>_name.sql")
{"migrations":[{"local":"20261125141600","remote":"20261125141600","time":"2026-11-25 14:16:00"},{"local":"20261125141718","remote":"20261125141718","time":"2026-11-25 14:17:18"},{"local":"20261125141738","remote":"20261125141738","time":"2026-11-25 14:17:38"},{"local":"20261125144721","remote":"20261125144721","time":"2026-11-25 14:47:21"},{"local":"20261125192035","remote":"20261125192035","time":"2026-11-25 19:20:35"},{"local":"20261126003000","remote":"20261126003000","time":"2026-11-26 00:30:00"},{"local":"20261126004000","remote":"20261126004000","time":"2026-11-26 00:40:00"},{"local":"20261127175107","remote":"20261127175107","time":"2026-11-27 17:51:07"},{"local":"20261128203415","remote":"20261128203415","time":"2026-11-28 20:34:15"},{"local":"20261129005952","remote":"","time":"2026-11-29 00:59:52"}],"message":"Migrations listed","target":{"kind":"local","host":"127.0.0.1","port":54322}}
```

`supabase migration list --remote --workdir .` no pudo autenticarse, exit code 1:

```text
Target: project (xgrqouublypuzelntndx) · production
{"target":{"kind":"linked","project_ref":"xgrqouublypuzelntndx","environment":"production"},"_tag":"Error","error":{"code":"AccessTokenRequiredError","message":"Access token not provided. Supply an access token by running `supabase login` or setting the SUPABASE_ACCESS_TOKEN environment variable."}}
```

La lectura por Supabase MCP, que sí es de solo lectura, enumera en WEB estas nueve versiones: 20261125141600, 20261125141718, 20261125141738, 20261125144721, 20261125192035, 20261126003000, 20261126004000, 20261127175107 y 20261128203415.

### Tabla pública omitida previamente

La tabla 29 era `public.inventory_cost_layer_reviews`. Lecturas read-only en LOCAL y WEB: 4 filas en cada lado; fingerprint lógico idéntico `df0135a73196f681780358c5b6b810aa`, calculado con negocio, capa, revisor, importes/estados anterior y nuevo, y justificación. La comparación no exige igualdad de IDs/fechas generados de forma independiente. No se copió ninguna fila.

### Flujo documentado de costo de catálogo

- Migración creada por `supabase migration new document_product_catalog_cost`: `20261129005952_document_product_catalog_cost.sql`.
- Añade `product_cost_reviews` con monto previo/nuevo, estado previo/nuevo, usuario, fecha, fuente de evidencia y justificación. RLS permite lectura al propietario; las escrituras directas a la auditoría están revocadas.
- RPC `review_product_catalog_cost(uuid, uuid, text, text)`: verifica `auth.uid()` y `owns_business`, bloquea el producto, permite únicamente `pending_review → documented`, registra auditoría y conserva el monto. Nunca asigna `verified`.
- Trigger `products_guard_cost_review` impide cambios directos al importe o estado. El RPC usa una marca transaccional ligada al ID de auditoría.
- Interfaz en `src/app/productos/page.tsx` añade formulario, fuente y justificación, e historial visible. Texto explícito: documentado no equivale a verificado ni afirma factura. Si la tabla aún no existe, el catálogo sigue disponible y la interfaz indica que la migración está pendiente; no habilita el botón de revisión.
- Tipos en `src/lib/supabase/database.ts`; pgTAP nuevo en `supabase/tests/product_cost_reviews.test.sql` con 25 aserciones; el validador reconoce la migración, tabla, FK, función, trigger, privilegios y 135 pruebas totales.

### Validación

- El stack aislado existente `cca4209d` (127.0.0.1:56149) estaba vacío de negocios, productos, usuarios y revisiones antes de esta prueba; no se reinició ni reconstruyó.
- `supabase migration up` aplicó allí la primera versión del nuevo archivo, exit code 0. Al endurecer después la protección del costo, instalé las definiciones finales del trigger y RPC extraídas de la migración en sentencias individuales; cada comando terminó correctamente. La migración completa no se volvió a ejecutar porque esa versión ya figuraba aplicada en el stack temporal.
- La copia temporal de la migración y del test fue actualizada y los SHA-256 coincidieron con los archivos fuente. El stack temporal ahora conserva únicamente los fixtures sintéticos de validación (1 usuario, 1 negocio, 2 productos y 2 eventos de revisión); no se eliminaron.
- Prueba SQL aislada con rol `authenticated` y claims de propietario: **PASS** para guardar documented con auditoría y monto idéntico; **PASS** para RLS que oculta el evento a otro negocio; **PASS** al rechazar al otro negocio, una revisión duplicada, cambiar directamente el estado a verified y cambiar directamente el importe. Lectura final confirmó status documented, importes 106.47/136.89 sin cambios y eventos con usuario/fecha/fuente/justificación.
- `supabase test db 'supabase/tests/product_cost_reviews.test.sql' --workdir <cca4209d>`: **BLOQUEADO**, exit code 1 porque el ejecutable del CLI requiere Docker/Podman para pgTAP y ninguno está disponible. La prueba pgTAP está añadida; no afirmo que haya pasado.
- `npx.cmd tsc --noEmit`: PASS. `npm.cmd run lint`: PASS. `npm.cmd run build`: PASS. Parser de PowerShell: PASS; plan pgTAP y aserciones: 25/25.
- `supabase db dump --schema auth,public` para el stack local falló con `DockerRunError: docker: command not found (podman also not found)`. **No se creó un respaldo**.
- La migración nueva sigue pendiente en el stack local habitual y WEB. No se aplicó a ninguno. Los cuatro costos Redragon permanecen sin cambios y `pending_review`; no se alteró Logitech. No se cambiaron costos FIFO ni datos comerciales existentes, ni se tocaron las cuatro revisiones o usuarios reales. Los fixtures creados existen solo en el stack aislado descrito arriba.

### Estado / bloqueo para cierre

Código y migración: **CORREGIDOS SIN PRUEBA PGtAP COMPLETA**; la validación SQL directa en el stack temporal pasó. La suite pgTAP de 25 aserciones: **PENDIENTE** por falta de Docker/Podman. Aplicación a LOCAL y WEB, respaldo previo y documentación autenticada de los cuatro productos: **BLOQUEADOS** hasta que el entorno Windows permita crear respaldos y el CLI esté autenticado. El CLI remoto requiere `supabase login`; no se solicitó ni expuso token o contraseña. No se modificó WEB ni la base local habitual con la nueva migración.

## Continuación: respaldo y despliegue de product cost reviews (2026-11-28)

**Resultado de esta sesión: BLOQUEADO antes de cualquier cambio de esquema o datos.** Se respetaron el orden respaldo → pruebas → LOCAL → dry-run WEB → WEB → revisiones autenticadas. Ningún paso de escritura se ejecutó porque no se pudieron cumplir sus prerequisitos de seguridad.

### Comprobaciones ejecutadas

- `docker info --format '{{.ServerVersion}}'`: **FAIL**, PowerShell no encuentra el comando `docker`. No se encontró `docker.exe` en las rutas estándar de Docker Desktop comprobadas ni servicio `com.docker.service` visible.
- `supabase status --workdir .`: **FAIL**, `DockerRunError: docker: command not found (podman also not found)`.
- Puertos consultados con `Get-NetTCPConnection`: `54321`, `54322` y `56149` sin listener. El stack local habitual y el temporal `cca4209d` no están disponibles en esta sesión.
- `supabase migration list --remote --workdir .`: **FAIL**, CLI v3.4.0 apunta al proyecto esperado, pero responde `AccessTokenRequiredError`; en el proceso actual no hay `SUPABASE_ACCESS_TOKEN` ni token de CLI disponible. No se mostró ni solicitó ningún secreto.
- `supabase test db 'supabase/tests/product_cost_reviews.test.sql' --workdir .`: **FAIL antes de ejecutar pruebas**, `DockerRunError` por Docker/Podman no disponible. No hubo resultado pgTAP ni número de aserciones ejecutadas (0 ejecutadas).
- `supabase db push --help`: confirmó que `--dry-run` existe; no se invocó contra WEB porque la suite y el despliegue LOCAL no pudieron completarse, no hay respaldo validado y el CLI no tiene acceso remoto en esta sesión.
- El archivo de migración existe (`supabase/migrations/20261129005952_document_product_catalog_cost.sql`, 5,676 bytes) y el archivo de prueba existe (`supabase/tests/product_cost_reviews.test.sql`, 8,752 bytes). Su existencia no equivale a validación ni aplicación.
- `Get-Command pg_dump,psql,docker,podman`: no encontró ejecutables disponibles.

### Respaldos

No se generaron archivos de respaldo: sin Docker/`pg_dump` no se puede respaldar LOCAL y sin sesión CLI autenticada ni conexión de dump validada no se puede respaldar WEB. Por tanto, no hay archivos que afirmar como creados/no vacíos. No se creó ningún archivo vacío como sustituto del respaldo.

### Estado de cambios

- Migración `20261129005952_document_product_catalog_cost.sql`: **PENDIENTE** en LOCAL habitual y WEB; no se ejecutó `migration up`, `db push` ni SQL DDL.
- Prueba pgTAP de 25 aserciones: **BLOQUEADA**, 0 ejecutadas en esta sesión.
- Los cuatro costos Redragon y su estado de catálogo no se modificaron; Logitech, FIFO, historial FIFO y datos comerciales tampoco se tocaron.
- No se hicieron revisiones de producto por MCP/service_role ni por SQL; la escritura exige al usuario propietario autenticado tras validar la migración.
- La comparación anterior de 28 tablas y la validación de tabla 29 (`inventory_cost_layer_reviews`, cuatro filas alineadas) permanecen como evidencia previa; no se reimportó ni alteró ninguna tabla.

### Para reanudar sin repetir fases aprobadas

En la misma sesión de Windows desde la que se ejecutará la CLI: confirmar `docker info`, `supabase status`, `supabase migration list --remote --workdir .` y que `54322` responde; después crear y verificar los dumps completos de LOCAL y WEB fuera del repositorio. Con esos respaldos válidos se puede ejecutar únicamente la suite nueva en el stack local de pruebas, aplicar la migración pendiente a LOCAL, validar allí, ejecutar `supabase db push --dry-run --remote --workdir .`, inspeccionar el SQL y solo entonces aplicar a WEB. La documentación de producto deberá hacerse mediante `review_product_catalog_cost` con sesión autenticada del propietario y verificarse en ambos entornos.
## Registro de costos de catálogo Redragon (2026-11-28)

**Estado: BLOQUEADO por autenticación del propietario en LOCAL.** Se cumplió el orden de operación y no se ejecutó ninguna RPC de revisión.

- Migración `20261129005952_document_product_catalog_cost.sql`: ya aplicada y verificada en LOCAL y WEB en la fase anterior; no se repitió.
- Respaldos: existentes y verificados en `C:\Users\daniv\AppData\Local\Temp\elite-gamma-manager-db-backups-5444f166efbc48aa98c75b4f1ff453b3`; no se repitieron.
- Firma inspeccionada: `review_product_catalog_cost(p_business_id uuid, p_product_id uuid, p_evidence_source text, p_justification text) RETURNS uuid`; el estado `documented` se fija dentro de la RPC. El formulario usa esa RPC y guarda fuente/justificación en `product_cost_reviews`.
- Alternativa Node efímera creada fuera del repositorio con `@supabase/supabase-js`, claves públicas independientes para LOCAL/WEB, autenticación con `signInWithPassword`, prevalidación de ambos entornos y verificación por producto. La autenticación local falló (`LOCAL_OWNER_AUTH_FAILED`); el script se detuvo antes de autenticarse en WEB, precargar productos o ejecutar RPCs.
- Reporte parcial sin credenciales: `C:\Users\daniv\AppData\Local\Temp\egm-product-cost-review-67ac1f9c6a9248d79cae6738eda06f3d\result.json` (0 revisiones locales, 0 web). Los archivos `.mjs` y `.ps1` temporales fueron eliminados.
- Comprobación final read-only en ambos entornos: los cuatro UUID siguen con costos S/ 106.47, S/ 136.89, S/ 136.89 y S/ 190.13; todos permanecen `pending_review`; `product_cost_reviews` tiene 0 filas para esos productos. Sin cambios a precios, FIFO ni inventario.

Para reanudar se necesita una autenticación válida del propietario en LOCAL. Esta ejecución se detiene aquí, conforme a la instrucción de no continuar cuando falle la autenticación; no se reintentaron credenciales y no hay revisiones que puedan duplicarse.
## Cierre de documentación de costos de catálogo Redragon (2026-11-28)

**Estado: CORREGIDA Y VERIFICADA en LOCAL y WEB.** No se repitieron migraciones ni pruebas pgTAP/FIFO ya aprobadas.

### Identidad y autenticación

- Consultas read-only a `auth.users` confirmaron que el propietario existe en ambos entornos con el mismo UUID `00ad8560-5fc7-4509-a278-a26e401dbc00` y es `businesses.owner_id` del negocio `1d5d81ea-fabc-4eea-b739-91c081c3cec6`.
- Se usó el correo exacto de Auth LOCAL. La contraseña se solicitó en una ventana PowerShell mediante `Read-Host -AsSecureString`; una autenticación `signInWithPassword` local tuvo éxito. La misma contraseña autenticó el cliente WEB antes de realizar escrituras.
- Clientes independientes `@supabase/supabase-js` utilizaron las claves públicas de `.env.development.local` y `.env.local`; no se usó `service_role`. Contraseñas y claves no se escribieron en archivos ni se imprimieron.

### Operaciones autenticadas

- RPC ejecutada: `review_product_catalog_cost(p_business_id, p_product_id, p_evidence_source, p_justification)`. El estado `documented` lo fija la función SQL; no se pasó ni asignó `verified`.
- Orden cumplido: LOCAL (4 operaciones, cada una verificada) y después WEB (4 operaciones, cada una verificada). Antes de cada RPC se comprobó `pending_review`, importe esperado y ausencia de historial previo. No se duplicaron eventos.
- Costos conservados: Shiva negro S/ 106.47; Kumara negro + keycaps S/ 136.89; Kumara blanco + keycaps S/ 136.89; Combo Kumara + Griffin S/ 190.13.
- Fuente registrada: `Control_Empresa_Gerson(4).xlsx — hoja Inventario`.
- Justificación idéntica en ambos entornos: “Costo histórico tomado de Control_Empresa_Gerson(4).xlsx, hoja Inventario. Se utiliza como costo interno documentado de apertura. No se dispone de la factura original y no se afirma verificación documental de la compra.”

### Verificación final

- Consulta estructural read-only mediante `supabase db query --read-only --file <final-readonly-verification.sql>`: exit code 0 en LOCAL y WEB.
- Ambos lados: 4 productos, 4 historiales, un evento por producto; todos documentados; costos anterior/nuevo iguales al importe esperado; transición `pending_review → documented`; la fuente, justificación y UUID del revisor coinciden. UUIDs de productos y negocio coinciden.
- Los importes de catálogo no cambiaron. No se modificaron precios de venta, FIFO, inventario ni otras tablas comerciales.
- Reporte de ejecución sin credenciales conservado en `%TEMP%\egm-catalog-review-ebaaf69979124e64a53bef91cd61d5f7\result.json`. Scripts Node/PowerShell y SQL temporal eliminados; la ventana PowerShell de esta operación fue cerrada.

Archivos versionados modificados en esta fase: `AUDIT_STATUS.md` únicamente.

## Gráfica de ventas del dashboard (2026-11-28)

**Estado: CORREGIDA SIN VALIDACIÓN VISUAL COMPLETA.**

- Se añadió `src/components/sales-overview-chart.tsx` con SVG responsivo, períodos de mes actual/7/30/90 días/año, tooltip accesible, PEN, tema claro/oscuro, estado vacío y respeto a `prefers-reduced-motion`.
- `src/lib/sales-overview.ts` centraliza los rangos, inclusión de estados y agregación diaria. `src/app/page.tsx` obtiene una serie paginada desde Supabase con el cliente autenticado/RLS y reutiliza esos datos para el KPI “Ventas registradas este mes” y la gráfica mensual. Cambiar período consulta solo ventas; no recarga los demás módulos.
- Regla heredada del KPI: usa `sale_date` e importe `total_amount`; excluye `draft` y `cancelled`, sin filtrar por cobros confirmados. No genera ventas ficticias.
- Comprobación auxiliar aislada ejecutada con Node 26: mes vacío con 30 días en cero y total S/ 0.00; borradores/canceladas excluidas; KPI/gráfica de control iguales en S/ 243.36 para dos ventas; rango de 7 días correcto. No se insertaron ni modificaron datos comerciales.
- `npx.cmd tsc --noEmit`: PASS. `npm.cmd run lint`: PASS. `npm.cmd run build`: PASS.
- No se ejecutó una prueba de navegador con sesión Supabase ni una medición real de viewport móvil en esta fase; el layout responsive se verificó estáticamente y la coincidencia mensual se validó con la utilidad compartida y datos de control, no con el dataset operativo.
