# Hoja de ruta · El Ojo del Amo

**Estado:** aprobada por el dueño el 2026-10-09 («COMIENZA»). **2026-10-12: el dueño pidió terminar todas las fases de todos los módulos y revisar al final; eso incluye el «ahora sí» de Gerencia, RRHH y activos (G01–G15). Ese día quedaron hechos R38 (respaldo nocturno) y DR22 (tarifa de envío por distancia).** Bloque 1: H01 y H02 publicados el 2026-10-09 (commit `89ea375`, informe en `docs/24-seo.md`); H03 hecho, con el aviso de términos al entrar que pidió el dueño; arreglo del RUC (D23). Bloque 2: H04 hecho (Sentry y el SMTP propio esperan las cuentas del dueño, DR8 y DR25); H05 hecho (D24); H05b hecho; H06 hecho (Next 16.3.8, D25). **Gerencia, RRHH y activos (R18–R33) integrados el 2026-10-09 como fases G01–G15** (bloques 3b, 6, 11b y 11c), a partir de las investigaciones de `docs/25`; nada de eso se programa hasta que el dueño diga «ahora sí». **Auditoría profunda nº 2** (`docs/26`, 2026-10-09): 132 hallazgos verificados, repartidos en un **bloque 2c** nuevo (H06b–H06e, ~7 sesiones, antes del bloque 3) y en las fases donde ya estaban; nueve reglas nuevas en `docs/00` (versión 1.6). **H06b y H06c en producción** (2026-10-10, `main` `21d7dc5`, con el permiso del dueño): migraciones `20261010090000`, `20261010160000` y `20261010150000` aplicadas con respaldo previo; DR41 respondida (llega `cf-connecting-ip`). **Bloque 2c completo y en producción** (2026-10-10, `main` `c020582`): H06d (404 propia y del panel, DR38; fallo ≠ vacío; entradas validadas; tokens de estado; `no-console`) y H06e (los 24 hallazgos `docs-vs-codigo`, `AGENTS.md` = `CLAUDE.md`, T9 ✅). **Bloque 3 a la mitad, también en producción:** H07 (Configuración con Negocio, Pagos y Datos; migración `20261010190000`; DR10, DR11 y DR12 con la recomendación; la política v1.1 pasa a H14) y H08 (pg_cron, `run_scheduled_retention`, `retention_runs`, estado en Configuración → Datos; migración `20261010200000` con respaldo previo; DR13 = pg_cron). **H09 en producción** (2026-10-10, PR #11, `main` `d6adc8a`, migración `20261010210000` aplicada): registro de la app en Configuración → Seguridad, pantalla del código en el panel e `is_admin()` que exige `aal2` detrás del interruptor `admin_mfa_required` (apagado hasta que el dueño registre su app); DR14 = sí. **H10 en producción** (2026-10-10, PR #12, `main` `681e7e0`, sin migración): siete idiomas (`es`, `en`, `fr`, `it`, `de`, `pt`, `zh`), motor Opus-MT en el navegador del admin (Web Worker, CSP propia del panel, runtime ONNX desde `/ort/`) y en scripts de Node (`i18n:add`, `i18n:sync`, `i18n:carta`), marcadores protegidos, todo lo automático en `messages/pendientes/` y aviso en las páginas legales; **el japonés queda fuera** hasta que exista un modelo abierto usable (M2M100, mBART, `opus-mt-en-jap` y una conversión de Tatoeba se probaron y degeneran). Bloque 4 empezado: **H11a en producción** (2026-10-10, PR #14, `main` `1ac558a`, migración `20261010230000` aplicada con respaldo: `orders.created_by`, pedidos del admin sin `customer_id`, `log_order_delete` sin nombre, historial corregido, conteos de Datos personales); **H11 completa y en producción** (PR #15, `main` `b2fea47`, migración `20261011000000` aplicada: RPC `mkt_*`, `/admin/marketing` con Resumen, Platos y Días y horas, filtros en la URL, CSV, sugerencia de preparación parametrizada en Configuración → Operación). **Arreglos de H10 en producción** (2026-10-10, PR #16 `main` `7ca03ed` y PR #17 `main` `66e8787`, sin migración): «Traducir lo pendiente» funciona, verificado con navegador contra producción (worker clásico, CSP del panel en el script del worker también en la carpeta `immutable` de Vercel, variante `asyncify` del runtime ONNX), nada queda en español en `messages/pendientes/` y `rutas-panel.spec.ts` abre toda página del panel y de la web; R36 anotado. **R37 hecho** (2026-10-11, PR #18, `main` `7928a6e`): semilla de demostración reproducible (`lib/demo/`, `npm run demo:sembrar` / `demo:borrar`), probada en el Supabase local y sembrada en producción con el permiso del dueño (desde el 23-oct lo cumple B5, `npm run demo:operacion`; el 28-oct, con F-18, se retiró ese sembrador y la exención de su marca en la base). **H12 en producción** (2026-10-11, PR #19, `main` `24ac571`, migración `20261011020000` aplicada): Marketing → Explorador con `mkt_explore` (lista blanca, `USING`, 500 filas), `mkt_saved_queries` + `mkt_save_query`, tabla, gráfico y CSV; migración `20261011020000`. **Bloque 5 empezado: H13a en producción** (2026-10-11, PR #20, `main` `be4fbf5`, sin migración): OrderFlow, CheckoutSheet e ItemPicker en piezas de menos de 300 líneas, hooks compartidos y Supabase solo en `lib/services/orders.ts`; pedido real de prueba en producción y borrado. **H13b en producción** (2026-10-11, PR #21, `main` `875a249`, sin migración): el modal del panel usa los mismos hooks y tarjetas que la web; pedidos reales de prueba desde la web y el panel, borrados. Sigue H14. **H14 (parte técnica) en producción** (2026-10-11, PR #22, `main` `759c6f1`, migración `20261011040000` aplicada después del deploy): interruptores por módulo, bucket de comprobantes privado, borradores de EIPD (`docs/31`) y política v2 (`docs/32`); lo legal espera al dueño (DR16, DR19, DR20, DR23, revisión LOPDP). **H15a en producción** (2026-10-11, PR #23, `main` `238e74b`, migraciones `20261011060000` y `20261011060100` aplicadas con respaldo): PostGIS, las 65 parroquias del DMQ desde OpenStreetMap, `order_delivery`, `create_order` con ubicación opcional detrás de `module_mapa` (apagado) y borrado de coordenadas a los 90 días; cobertura = todo el DMQ hasta que el dueño diga otra cosa. **H15b en producción** (2026-10-11, PR #24, `main` `dd0682a`, sin migración): mapa del checkout y del panel con MapLibre + OpenFreeMap, en diferido, CSP en las dos políticas, e2e con GPS simulado y sin mosaicos; borrador de la política v1.1 en `docs/33`. Se enciende cuando el dueño publique la v1.1 y lo pruebe con su celular.

> **Ajustes del dueño del 2026-10-09, posteriores a la propuesta** (mandan sobre el resto del texto):
> 1. **Firma electrónica desde el panel.** El RUC, la razón social, la firma `.p12` y su clave se cargan en Configuración → Facturación. La firma y la clave se guardan cifradas en Supabase Vault, nadie las vuelve a ver (el panel solo muestra «firma cargada, vence el …») y solo el firmador con `service_role` las lee (regla 11, H25 y H26). Además salen de la base dentro de los respaldos (R38), cifradas con age, salvo en las carpetas de antes de publicar que quedaron en claro en la laptop hasta el 28-oct (F-234): las puede leer quien tenga la llave privada de age o abra esas carpetas (F-185, `docs/08`).
> 2. **Imágenes de platos e ingredientes (R17).** Al crear o editar un plato o un ingrediente se puede cargar su imagen: fase nueva **H05b**.
> 3. **Modelos 3D.** Los hace el dueño con herramientas de GPT; el sistema define el formato que deben cumplir (H29 y DR29).
> 4. **Revisión legal.** La hace Claude con una lista de control contra la LOPDP y su reglamento, y el dueño aprueba cada versión. Donde este texto dice «persona experta» o «revisión LOPDP», se entiende esa revisión. No sustituye la asesoría de un abogado, que se recomienda antes de vender la plataforma (H39c).
> 5. **Contador.** La investigación ya está hecha en `docs/22-facturacion-electronica.md`, con un plan y las preguntas que solo el contador puede confirmar.
> 6. **Gerencia, RRHH, nómina y activos (R18–R33).** Pedidos recogidos en `docs/25-gerencia-rrhh-activos.md`, con sus decisiones y la investigación verificada. Entraron a esta hoja con numeración propia **G01–G15** para no mover las H: el bloque **3b** (bitácora y login único, sucursales, permisos, cuentas del personal y caja) va justo después del bloque 3 y antes de Marketing, del lote LOPDP y del SRI, porque cambia quién hace qué con los pedidos y de qué sucursal es cada venta; **G06** (clientes) va al final del bloque 6; **RRHH y nómina** son el bloque **11b** y **activos fijos** el **11c**, módulos vendibles. Como el dueño decidió vender el sistema, el multi-tenant (bloque 11) deja de ser condicional (DR31).

> Versión del 2026-10-09. Junta dos borradores: uno ordenado por dependencias y riesgo, y otro por valor visible y tesis. Reemplaza el orden de las Fases 5–7 de `docs/12`. Sus tareas están repartidas aquí, y `docs/12` remite a este documento. Una **sesión** es una jornada de trabajo con Claude de 3 a 4 horas.

## 1. Resumen en 6 líneas

1. Cubre los 17 pedidos nuevos (R1–R17) y los 6 pendientes (P1–P6) en 47 fases numeradas **H01–H40** (cinco de ellas partidas con letras para que ninguna pase de 3 sesiones: H13, H15, H31, H37 y H39), agrupadas en 12 bloques, más un paso aparte de cambio de dominio. Los pedidos de Gerencia, RRHH y activos (R18–R33, `docs/25`) suman 16 fases **G01–G15** en tres bloques nuevos (3b, 11b y 11c) y una fase en el bloque 6. La auditoría 2 (`docs/26`) agrega el bloque **2c** (H06b–H06e) entre el 2 y el 3. Cada bloque termina con una prueba del dueño (P6) en producción, salvo el bloque 11 (en local) y el 12 (ensayo de la demo en local).
2. La numeración es nueva y no sigue con "Fase 5, 6, 7…", porque `docs/12` ya usa esos números para otras cosas y `docs/16` usa A–F. Las tareas de las Fases 5–7 de `docs/12` quedan repartidas, sin duplicarse, sobre todo en H04, H08, H13, H31–H33 y H40 (detalle en la sección 5).
3. Primero va lo visible y sin riesgo: SEO, globo de idioma y modo oscuro. Después, la red de pruebas y los cimientos (compras del hogar, Next, Configuración, pg_cron, MFA y traducción gratuita). Luego, Marketing con los datos que ya existen.
4. Todo lo que junta datos personales nuevos se despliega apagado. El mapa y los envíos se encienden al cerrar su fase con la política v1.1 (H07), porque su base legal es cumplir el pedido, y así los datos por sector empiezan antes. Los clientes frecuentes esperan a la v2 (H18), que solo pide su consentimiento opcional; la v3 llega con la factura (H27). El análisis (clientes, sectores, mapa coloreado) va después, cuando ya hay datos.
5. Siguen la IA semanal (por el reloj de 8 semanas de evaluación de la tesis), la facturación del SRI, la personalización y el 3D (piloto en H29; H30 opcional), y la calidad final (nonces y accesibilidad). Finanzas avanzadas y multi-tenant quedan condicionales, salvo que el tutor mantenga los objetivos de `docs/18` y `docs/19` (DR1).
6. Tamaño aproximado (XS = media sesión, S = 1, M = 2 y L = 3): unas 66,5 sesiones para lo que pidió el dueño en R1–R17 (bloques 1 a 6, 8 y 9, con H30), unas 85,5 para el camino de la tesis (bloques 1 a 10 y H40, sin H30) y unas 110,5 con todo, incluidos los módulos del bloque 11. **Gerencia (G01–G06) suma 15 sesiones** al camino de la tesis (unas 100,5); **RRHH, nómina y activos (G07–G15b) suman 25** como módulos vendibles fuera de ese camino, salvo que el tutor los pida; todo junto, unas 150,5. Suben respecto del borrador anterior (58, 77 y 93) porque cada fase se redondea a XS, S, M o L y porque se sumaron tareas: v1.1, consentimiento por finalidad, SRI completo, `delete_purchase` y fases partidas.

## 2. Reglas que aplican a todas las fases

1. **La seguridad vive en Postgres.** Precio, stock, estados, permisos, zona, tarifa, consentimientos, interruptores de módulos y numeración del SRI se deciden en SQL. React solo muestra.
2. **Tablas y funciones.** Toda tabla nueva nace con RLS y policies explícitas. Toda función `SECURITY DEFINER` fija `search_path`, valida antes de castear y hace `revoke … from public, anon`. Además:
   - **RPC de admin:** `grant` a `authenticated`, con `is_admin()` dentro de la función.
   - **Función interna** (jobs, funciones auxiliares): también `revoke … from authenticated`.
   - **Función de servicio** (SRI): `grant` solo a `service_role`.
   - **Excepción, funciones que evalúan las policies, los DEFAULT o los CHECK** (`is_admin`, `current_tenant_id` e `is_translations`): conservan EXECUTE para anon y authenticated, como documenta `20261009170000_fase4_privilegios_de_funciones.sql`. Las de G03 (`has_permission`, `permission_branches` y `my_permissions`) lo conservan solo para authenticated, porque solo las evalúan policies `to authenticated`. Son STABLE o IMMUTABLE, no tienen efectos y solo devuelven un booleano o un id. Si se les quitara el grant, anon recibiría «permission denied» en las tablas de lectura pública (por ejemplo `menu_item_models`, H29).
   - `verify:schema` comprueba que anon y authenticated no pueden ejecutar lo interno.
   - **Vistas:** toda vista nueva lleva `WITH (security_invoker = true)`, para que respete la RLS de quien consulta.
   - **Vistas materializadas:** no admiten RLS. Se hace `revoke select … from anon, authenticated` y se leen solo con una RPC de admin.
   - `verify:schema` comprueba, para cada vista nueva, que anon y un cliente no obtienen nada (0 filas o error de permiso).
   - **Auth Hook (H38):** se versiona en `supabase/config.toml`, con `grant execute` solo a `supabase_auth_admin`. Activarlo en producción es un paso manual, documentado en `docs/08` y hecho con permiso.
3. **Migraciones.**
   - Archivo nuevo `supabase/migrations/YYYYMMDDHHMMSS_que_cambia.sql`, idempotente y no destructivo: primero se agrega, y lo que se quita va en una fase posterior.
   - Nunca se aplican a mano en el dashboard.
   - `docs/02` se actualiza en el mismo commit y los tipos se regeneran. La CI lo verifica desde H01.
4. **Orden seguro para tocar producción (lista fija).** Toda fase cuyo «Toca producción» dice «(orden seguro, regla 4)» sigue estos pasos, en este orden:
   1. La migración pasa en la CI (`verify:schema` contra el Supabase local).
   2. Permiso explícito del dueño, en esa misma conversación.
   3. Respaldo cifrado si toca pedidos, dinero o inventario: guardado fuera del repo y borrado al terminar.
   4. Aplicar. Las migraciones que solo agregan (expand: tablas, columnas o funciones nuevas) pueden ir antes del deploy. Las de endurecimiento (quitar permisos, cerrar policies, contract) van después del deploy, como ya hace el proyecto.
   5. Regenerar los tipos.
   6. `docs/02` y `supabase/README.md` actualizados en el mismo commit.
   7. Prueba del dueño.
   8. Borrar los datos de prueba.
   9. Plan de rollback, escrito antes de aplicar: qué migración lo revierte o qué interruptor se apaga.
   - Mientras tanto, el código nuevo tiene que funcionar con el esquema viejo, o ir detrás de un interruptor apagado (H14).
5. **Contrato de las RPC:** devuelven `{ok:false, error, message}`. El cliente revisa `error` **y** `result.ok`, y muestra el `message` del servidor sin reescribirlo.
6. **Textos.**
   - Ningún texto fijo en la web pública. Van a `messages/es.json` (la fuente) y a los demás idiomas, que genera el script de H10.
   - `npm run i18n:check` corre en la CI.
   - El panel sigue en español, salvo lo que se decida en DR4 (pantallas nuevas con claves `admin.*`).
7. **Código.**
   - Componentes de 300 líneas como máximo, sin `any`, sin números mágicos (se usan constantes o Configuración) y sin duplicar reglas de negocio.
   - `lib/supabase/server.ts` nunca se importa desde un `"use client"`.
   - **Regla del boy scout:** si a un archivo se le agrega una función, primero se parte y sus llamadas a Supabase pasan a `lib/services/*`. Un cambio de una línea no obliga a partirlo, pero el archivo sigue en la lista de excepciones de `max-lines`, que solo puede achicarse.
   - La tabla «Archivos de más de 300 líneas», al final de esta sección, dice qué fase parte cada archivo.
   - Los archivos generados (`lib/database.types.ts`) se excluyen con `ignores` en `eslint.config.mjs`; no cuentan como excepción.
8. **Datos personales (LOPDP).**
   - Se guarda lo mínimo y con una finalidad clara.
   - Cada finalidad nueva exige su texto, la versión de la política que le toca, cubrirla en `export_my_data`, `delete_my_account` y `anonymize_old_orders` (con una prueba en `verify:schema` por cada columna o tabla nueva) y fijar un plazo de conservación.
   - **Versiones de la política.** Cada una sube `PRIVACY_VERSION` y usa el flujo de reaceptación que ya existe (el aviso de la sección «Cambios en esta política» de `legal.privacy`, en `messages/es.json`):
     - **v1.1, en H07:** nombra a los destinatarios nuevos que solo prestan un servicio: Sentry (si DR8 = sí), el proveedor de correo de DR25, OpenFreeMap y Photon (mosaicos y buscador del mapa), los motorizados (reciben la dirección de entrega) y la región, si DR10 la cambia. Se publica después de la revisión LOPDP que ya está pendiente (P4).
     - **Excepción temporal, entre H04 y la v1.1:** Sentry corre sin datos personales (`sendDefaultPii: false`, `beforeSend` y sin guardar la IP), y el SMTP de DR25 queda configurado pero apagado: Supabase Auth sigue enviando con su correo por defecto y el SMTP propio se activa al publicar la v1.1. La otra salida es que la persona experta de P4 confirme por escrito que el texto actual ya cubre al proveedor de correo como encargado.
     - **v2, en H18:** solo el consentimiento opcional, aparte y sin marcar, del programa de clientes frecuentes.
     - **v3, en H27:** la facturación electrónica. Hoy los términos dicen que la web solo recoge los datos de factura (la sección «Factura» de `legal.terms`, en `messages/es.json`).
   - **Plazos por finalidad** (se fijan en H14 y cada fase aplica el suyo): coordenadas, 90 días y después solo el sector; perfil de cliente frecuente, 24 meses (DR23) y después se desvincula o se agrega; motorizados, según DR20; XML y RIDE del SRI, 7 años.
   - **Cédula de facturación:** solo sirve para facturar. Las vistas y RPC de marketing nunca exponen `billing_*`, y la cédula del programa de clientes frecuentes se guarda aparte y nunca se cruza con `billing_id` (H11, H12, H16 y H38).
   - Umbral k ≥ 3 en todo lo que se agrega por persona o por zona.
   - `allergy_notes` nunca se usa fuera de su propio pedido.
   - Jamás aparecen datos reales en documentos, commits ni capturas: se usan datos sembrados.
9. **Verificación.** Antes de dar algo por terminado: `npm run check` y `npm run build`. `verify:schema` y las e2e corren en la CI contra el Supabase local; en local, solo con permiso.
10. **Producción.** No se prueba contra producción sin permiso explícito en esa misma conversación. Los datos de prueba se borran. Se avisa antes de cada deploy.
    - **Los previews de Vercel apuntan a la base de producción** (hay un solo proyecto de Supabase). Probar en un preview es probar en producción: hace falta permiso explícito en esa conversación y borrar los datos de prueba. Lo que no tenga ese permiso se prueba contra el Supabase local.
11. **Secretos.**
    - Solo viven en `.env.local`, en Vercel o en los secretos de Supabase.
    - El `.p12` y su contraseña nunca van al repo, al chat, a una tabla en claro ni a Storage. El dueño los carga en Configuración → Facturación y se guardan cifrados en Supabase Vault: el panel solo muestra «firma cargada, vence el …» y en la app solo el firmador con `service_role` los lee (los pide a la base para cada factura que firma, con `signing_certificate_for`). Además salen de la base dentro de los respaldos, cifrados con age como todos los secretos de Vault (R38, F-185), salvo en las carpetas de antes de publicar que quedaron en claro en la laptop hasta el 28-oct (F-234, `docs/08`). Los puede leer quien tenga la clave `service_role`, la URL de la base, la llave privada de age o una de esas carpetas: si una de ellas se expone, se dan por expuestos (`docs/30` §8.2).
    - Lo que se expone, se rota.
12. **IA.**
    - Sin IA de pago para traducir ni para consultas.
    - La única IA de pago es el lote semanal de `docs/16` (unos 0,75 USD por semana), con tope semanal y tope por llamada.
    - La traducción (`lib/translate/`) es otra pieza y nunca usa `lib/ai/`.
13. **Preparado para varios negocios.**
    - La configuración se lee con una sola función, sin `id = 1` repartido por el código.
    - Las RPC sacan la identidad de `auth.uid()` o del JWT, nunca de un parámetro.
    - Si DR12 = sí (recomendado), desde H07 toda tabla **nueva** nace con `tenant_id default current_tenant_id()`, y sus policies ya incluyen `tenant_id = current_tenant_id()`. Cuando H37 haga que `current_tenant_id()` lea el claim del JWT, esas tablas quedan aisladas solas, y H37 solo migra las tablas viejas.
14. **CSP en un solo lugar.** Desde H06 se arma en `lib/csp.ts`, que `next.config.ts` importa, separada por tipo de ruta. Cada dominio, WASM o worker nuevo se documenta y lleva una e2e de cabeceras.
    - Los workers que nacen de un Blob (traducción, MapLibre, Draco) necesitan `worker-src 'self' blob:`: en el panel desde H10, en la web pública desde H15 y para el 3D en H29.
    - Cuando un archivo va a cambiar antes de la fase, el código se cita por su símbolo (`updateSession`, `NextResponse.next`) y no por número de línea.
15. **Git.**
    - Una rama por fase (`fase/hNN-nombre`) y un PR por fase. Con esto se cumple G6.
    - Conventional Commits en español, con el porqué y el trailer `Co-Authored-By`.
    - Commit y push solo con autorización del autor.
16. **Documentación continua.** Al cerrar cada fase se actualiza:
    - `docs/10` (estado);
    - `docs/09`, si hay una decisión nueva;
    - `docs/00`, si cambia una regla;
    - `CHANGELOG.md`, con una entrada;
    - la matriz requisito → código → prueba, con una fila.
17. **Prueba del dueño (P6).** Al cerrar cada bloque, el dueño recibe una lista corta para probar en producción, en su celular y en su PC. Las excepciones son el bloque 11 (en local, con datos sembrados) y el 12 (ensayo de la demo en local).
18. **Tamaños.** XS = media sesión (solo para pasos muy chicos, como H18 y el cambio de dominio), S = 1 sesión, M = 2 y L = 3. Una fase que se estime en más de 3 sesiones se parte, con letras (H13a, H13b…) para que los números no cambien. Cuando el texto nombra una fase sin letra (por ejemplo «H13»), se refiere a todas sus partes. Las fases de Gerencia, RRHH y activos usan la serie **G01–G15** (`docs/25`), con las mismas reglas.
19. **«Crear nueva opción» (R30).** Toda lista de opción múltiple que sea un catálogo del negocio (roles, cargos, categorías de activos, tipos de documento, niveles del árbol de sucursales) nace con el componente `SelectWithCreate` (G03) y una tabla por negocio. Lo que fija la ley (tipos de contrato, regiones, clases fiscales) **no** se amplía desde el panel.
20. **Bitácora (G01).** Toda acción sensible (permisos, contraseñas, exportaciones, fichas de clientes, datos de salud, dinero) deja una fila en `audit_log` por la función interna `log_audit`. La tabla solo admite inserciones, para nadie hay UPDATE ni DELETE, y guarda identificadores, nunca contenidos sensibles.
21. **Contacto del desarrollador (R32).** Vive solo como secreto del servidor (Vercel, Supabase o el runner del vigilante). Ninguna pantalla lo muestra ni lo edita y nunca va al repositorio, a la documentación ni a los commits (regla de no publicar datos personales).

**Archivos de más de 300 líneas → fase que lo parte** (regla 7)

| Archivo | Líneas hoy | Fase que lo parte |
|---|---|---|
| `components/admin/PurchaseForm.tsx` | 339 | H05 |
| `components/public/OrderFlow.tsx` | 970 | H13a |
| `components/public/CheckoutSheet.tsx` | 805 | H13a |
| `components/public/ItemPicker.tsx` | 334 | H13a |
| `components/admin/NewOrderModal.tsx` | 628 | H13b |
| `app/(public)/registro/page.tsx` | 334 | H16 |
| `components/admin/OrderCard.tsx` | 559 | H17 |
| `components/public/OrderTracker.tsx` | 418 | H17 si lo toca; si no, H31b |
| `components/admin/MenuItemForm.tsx` | 576 | H28, porque ahí cambian las variantes. En H10 el botón «Traducir» es un componente aparte que se monta sin hacer crecer el formulario |
| `app/admin/(panel)/finanzas/page.tsx` | 641 | H31a |
| `lib/finance.ts` | 615 | H31a |
| `components/admin/finance/RangeBreakdownModal.tsx` | 474 | H31a |
| `components/admin/finance/DayDetailModal.tsx` | 450 | H31a |
| `components/admin/ProductionPanel.tsx` | 477 | H31b |
| `components/admin/InventoryRow.tsx` | 326 | H31b |
| `lib/menu-catalog.ts` | 412 | H31b |
| `lib/database.types.ts` | 467 | No se parte: es generado y se excluye con `ignores` en `eslint.config.mjs` |

**`eslint-disable` que se quitan:** `CheckoutSheet.tsx:144,159` y `OrderFlow.tsx:89,104` en H13a; `OrderNotifications.tsx:147` en H31b. Al terminar H31b, `grep -rn "eslint-disable" components app` no devuelve nada.

## 3. Mapa de dependencias

Una flecha llena es una dependencia obligatoria. Una punteada significa que conviene hacerla después.

```mermaid
flowchart TD
  subgraph B1["1 · Lo que se ve primero"]
    H01["H01 Puesta a punto"]
    H02["H02 SEO"]
    H03["H03 Globo, tema y listas"]
    DOM(["Cambio de dominio, si DR2"])
  end
  subgraph B2["2 · Red de seguridad"]
    H04["H04 Red de pruebas y robustez"]
    H05["H05 Compras del hogar"]
    H05b["H05b Imágenes de platos e ingredientes"]
    H06["H06 Actualizar Next y CSP central"]
  end
  subgraph B2c["2c · Correcciones de la auditoría 2"]
    H06b["H06b Script seguro, límites y espejo SQL"]
    H06c["H06c Pruebas que faltaban"]
    H06d["H06d Rutas, errores y pantallas"]
    H06e["H06e Documentación veraz"]
  end
  subgraph B3["3 · Configuración, cuentas y traducción"]
    H07["H07 Configuración y política v1.1"]
    H08["H08 pg_cron"]
    H09["H09 MFA"]
    H10["H10 Traducción gratuita"]
  end
  subgraph B3b["3b · Gerencia básica"]
    G01["G01 Bitácora y login único"]
    G02["G02 Sucursales y cajas"]
    G03["G03 Roles y permisos"]
    G04["G04 Cuentas del personal"]
    G05["G05 Turnos de caja"]
  end
  subgraph B4["4 · Marketing con datos existentes"]
    H11["H11 Marketing I"]
    H12["H12 Explorador"]
  end
  subgraph B5["5 · Lote LOPDP"]
    H13a["H13a Pedido público en piezas"]
    H13b["H13b Pedido del panel"]
    H14["H14 Textos, consentimiento e interruptores"]
    H15a["H15a Ubicación en la base"]
    H15b(["H15b Mapa encendido con v1.1"])
    H16["H16 Clientes frecuentes"]
    H17(["H17 Envíos encendidos con v1.1"])
    H18(["H18 Lanzamiento v2"])
  end
  subgraph B6["6 · Marketing completo"]
    H19["H19 Marketing II clientes"]
    H20["H20 Marketing III sectores"]
    G06["G06 Clientes y requerimientos de autoridad"]
  end
  subgraph B7["7 · IA semanal"]
    H21["H21 IA-B datos"]
    H22["H22 IA-C lote semanal"]
    H23["H23 IA-D panel y cron"]
    H24["H24 IA-E fuentes oficiales"]
    EV(["IA-F 4 a 8 semanas reales"])
  end
  subgraph B8["8 · Facturación SRI"]
    H25["H25 SRI-1 emisor y numeración"]
    H26["H26 SRI-2 firma y envío"]
    H27["H27 SRI-3 RIDE y producción"]
  end
  subgraph B9["9 · Personalización y 3D"]
    H28["H28 Personalización 2D"]
    H29["H29 Visor 3D piloto"]
    H30["H30 Modelos y editor, opcional"]
  end
  subgraph B10["10 · Calidad"]
    H31a["H31a Finanzas en piezas"]
    H31b["H31b Resto del panel"]
    H32["H32 CSP con nonces"]
    H33["H33 Accesibilidad y rendimiento"]
  end
  subgraph B11["11 · Condicionales"]
    H34["H34 Finanzas 1"]
    H35["H35 Finanzas 2"]
    H36["H36 Finanzas 3"]
    H37a["H37a Multi-tenant expand"]
    H37b["H37b Multi-tenant RLS"]
    H38["H38 Multi-tenant cuentas y roles"]
    H39a["H39a Web por negocio"]
    H39b["H39b SRI por negocio"]
    H39c["H39c Legal y comercial"]
  end
  subgraph B11b["11b · RRHH y nómina"]
    G07["G07 Parámetros legales y consola"]
    G08["G08 Vigilante normativo"]
    G09["G09 Ficha del empleado"]
    G10["G10 Documentos del empleado"]
    G11["G11 Horarios y novedades"]
    G12["G12 Nómina mensual"]
    G13["G13 Liquidaciones y utilidades"]
    G14["G14 Declaraciones"]
  end
  subgraph B11c["11c · Activos fijos"]
    G15a["G15a Registro y depreciación"]
    G15b["G15b Bajas y reportes"]
  end
  H40["H40 Tesis"]

  H02 --> H03
  H02 --> DOM
  H01 --> H04
  H04 --> H05
  H04 --> H05b
  H05b -.-> H28
  H04 --> H06
  H04 --> H07
  H02 -.-> H07
  H07 --> H08
  H04 --> H09
  H07 --> H09
  H03 --> H10
  H07 --> H10
  H06 -.-> H10
  H04 --> H11
  H11 --> H12
  H04 --> H13a
  H06 -.-> H13a
  H13a --> H13b
  H07 --> H14
  H13b --> H14
  H14 --> H15a
  H08 --> H15a
  H15a --> H15b
  H13b --> H15b
  H06 -.-> H15b
  H11 --> H16
  H14 --> H16
  H14 --> H17
  H15b --> H17
  H16 --> H18
  H18 --> H19
  H12 --> H19
  H15b --> H20
  H17 --> H20
  H12 --> H20
  H19 --> H20
  H08 --> H20
  H07 --> H21
  H11 --> H21
  H21 --> H22
  H22 --> H23
  H08 --> H23
  H23 --> EV
  H21 --> H24
  H07 --> H25
  H14 --> H25
  H09 -.-> H25
  H25 --> H26
  H08 --> H26
  H26 --> H27
  DOM -.-> H27
  H13b --> H28
  H10 -.-> H28
  H28 --> H29
  H29 --> H30
  H05 --> H31a
  H31a --> H31b
  H17 --> H31b
  H28 -.-> H31b
  H06 --> H32
  H10 --> H32
  H15b --> H32
  H31b -.-> H32
  H04 --> H33
  H31b -.-> H33
  H20 -.-> H33
  H05 --> H34
  H28 --> H34
  H34 --> H35
  H25 --> H35
  H17 --> H35
  H08 --> H35
  H35 --> H36
  H07 --> H37a
  H37a --> H37b
  H37b --> H38
  H38 --> H39a
  H14 --> H39a
  DOM -.-> H39a
  H38 --> H39b
  H27 --> H39b
  H39a --> H39c
  H39b --> H39c
  EV --> H40
  H27 --> H40
  H29 --> H40
  H33 --> H40
  H30 -.-> H40
  H36 -.-> H40
  H39c -.-> H40
  H06 --> H06b
  H06b --> H06c
  H06c --> H06d
  H06c -.-> H07
  H06d -.-> H13a
  H04 --> G01
  H07 --> G02
  G02 --> G03
  H09 --> G03
  G03 --> G04
  G04 --> G05
  G03 -.-> H13b
  G02 -.-> H11
  G02 --> H25
  G03 --> G06
  H19 --> G06
  G01 --> G07
  G03 --> G07
  G07 --> G08
  G04 --> G09
  G07 --> G09
  H14 --> G09
  G09 --> G10
  G09 --> G11
  G07 --> G12
  G11 --> G12
  G12 --> G13
  G10 --> G13
  G13 --> G14
  H25 --> G14
  G02 --> G15a
  G07 --> G15a
  G15a --> G15b
  G10 -.-> G15b
```

**Caminos y relojes**

- **Camino crítico de los datos:** H01 → H04 → H13a → H13b → H14 → H15a → H15b, con H07 (v1.1) entrando en H14 y H08 (pg_cron) en H15a.
  - Los pedidos viejos no tienen coordenadas, y sus direcciones se borran a los 90 días.
  - Cada semana que pasa antes de H15b es una semana sin datos por sector. Por eso el mapa y los envíos se encienden con la v1.1 y ya no esperan a los clientes frecuentes (H18).
- **Camino de los clientes frecuentes:** H14 → H16 → H18 (v2, con su propia revisión LOPDP) → H19 → H20.
  - Sus datos solo cuentan desde que cada cliente da su consentimiento: no hay perfilamiento hacia atrás.
  - Si la revisión de la v2 se demora, se atrasan H19 y H20 (que cierra la prueba completa de R10), pero no el mapa ni los envíos.
- **Camino crítico de la tesis:** H04 → H11 → H21 (más H07) → H22 → H23 (más H08) → 8 semanas reales (Fase F) → H40.
  - H23 debe estar en producción al menos 8 semanas antes de la defensa, más el tiempo de H40.
  - Si al ritmo real no alcanza, el bloque 7 sube justo después de H12, porque no depende del lote LOPDP.
- **Camino de Gerencia (`docs/25`):** H04 → G01; H07 → G02 → G03 (con H09) → G04 → G05. Conviene cerrarlo antes de H13b (quién crea y cobra pedidos desde el panel), de H11 (ventas por sucursal) y de H25 (el establecimiento del SRI cuelga de la sucursal). RRHH (G07–G14) y activos (G15) van al final como módulos vendibles y pueden subir si el dueño los pide, porque solo dependen de G01–G04, H14 y, para las declaraciones, H25.
- **SEO:** Google tarda semanas en reflejar los cambios. Por eso H02 va primero. Si hay dominio propio (DR2), el cambio de dominio va justo después del bloque 1, como paso aparte.
- **Camino de la tesis:** bloques 1 a 10 más H40, sin H30, que es opcional (unas 85,5 sesiones).
  - El bloque 11 queda como trabajo futuro, con su diseño ya documentado en `docs/13` y `docs/17`, salvo que DR1 o DR31 digan otra cosa.
  - Ojo: `docs/18` y `docs/19`, ya presentados al tutor, incluyen el multi-tenant y las finanzas avanzadas entre los objetivos. Si el tutor los mantiene, el camino de la tesis suma el bloque 11 (unas 22 sesiones más, unas 107,5 en total) y hay que volver a ordenar.
  - Las tablas nuevas nacen desde H07 con `tenant_id` y policies por negocio (regla 13), así que adelantar o atrasar H37 no obliga a rehacerlas.
- **Demo ante el jurado:** con datos sembrados en el Supabase local, nunca en producción.

## 4. Las fases

### Bloque 1 · Lo que se ve primero (sin migraciones, ~5 sesiones)

*H02 y H03 se desarrollan por separado, pero se despliegan juntas.*

*Prueba del dueño (P6):*
- Abrir `/sitemap.xml` y `/robots.txt` en el navegador y enviar el sitemap en Search Console.
- Usar el globo y el tema, en la web y en el panel.
- Abrir las listas desplegables en modo oscuro.
- Hacer las pruebas manuales que quedaron pendientes de la F2: compra → inventario, receta → stock y comprobante rechazado.

#### H01 · Puesta a punto (P3)

- **Qué es:** dejar al día la CI, las protecciones contra secretos y los documentos antes de construir encima.
- **Qué se hace:**
  - En la CI:
    - Subir las actions a v5 o a la última versión estable.
    - Fijar una versión exacta de la CLI de Supabase (hoy `version: latest`).
    - Versionar `supabase/config.toml` y quitar el `supabase init --force` de la CI, que hoy lo rehace en cada corrida. Sin esto no se pueden probar las Edge Functions (H26), el Auth Hook (H38) ni los ajustes de Auth. pg_cron y PostGIS no dependen de este archivo: vienen en la imagen de Postgres de Supabase y se activan con `create extension` en la migración, así que H08 y H15a solo confirman que la imagen local los trae.
    - Agregar `permissions: contents: read`, `timeout-minutes` y `npm audit`.
    - Agregar un paso que regenere los tipos contra el Supabase local y falle si `lib/database.types.ts` quedó desactualizado.
  - Agregar `*.p12` y `*.pfx` a `.gitignore`, y que el escáner los bloquee.
  - Corregir las incoherencias de la documentación.
  - Guardar esta hoja como `docs/21`, enlazada desde `docs/README.md` y `docs/10`.
  - Empezar `CHANGELOG.md` y el esqueleto de la matriz requisito → código → prueba (`docs/23-matriz-de-trazabilidad.md`).
- **Cómo (mini):**
  - En `.github/workflows/ci.yml`:
    - checkout en `:18,48`, setup-node en `:19,49`, upload-artifact en `:90`, setup-cli en `:54-56` y el `supabase init --force` en `:59`.
    - `supabase/config.toml` se genera una vez con la CLI fijada, se revisa y se sube; el paso `supabase start -x …` (`:60`) sigue excluyendo `edge-runtime` y `mailpit` hasta H26 y H27.
    - Leer las notas de versión antes de subir: las v5 corren sobre Node 24 (confirmarlo).
    - `npm audit --audit-level=high`, con una excepción fechada para postcss hasta H06.
  - `scripts/escanear-secretos.mjs` bloquea los archivos `.p12` y `.pfx` y la variable `P12_PASSWORD`.
  - Documentos que se corrigen:
    - `docs/10`: `:16`, `:119-124`, `:163` y `:185-190`.
    - `docs/20`: `:5-6` y `:102`.
    - `docs/16`: `:3` y `:350`.
    - `docs/12`: `:1` y `:4`, más una nota que remite a `docs/21`.
    - `docs/08`: `:146`.
  - En `docs/00`:
    - Estados de C9, C10, S5, B8, B9, B10 y G4.
    - Las cifras actuales: 49 `.from()` en 24 archivos, y 14 archivos `.tsx` más 2 de `lib/` por encima de 300 líneas.
    - Una nota de que las reglas de `docs/12:279-289` entran después, cada una en su fase: F1 en H03, T7 en H04 y F2 en H33.
    - La mención de los tipos generados en C4.
- **Depende de:** nada.
- **Toca producción:** no. Solo CI y documentos.
- **Aporta el dueño:**
  - En el dashboard de Supabase: contraseña mínima de 10 caracteres. «Confirm email» se decide en DR21.
  - `docs/10` dice que el proyecto anterior de Supabase se eliminó: confirmar que sigue eliminado y, si existiera, rotar su `sb_secret_`.
  - Responder DR1.
  - Empezar los trámites lentos (sección 7).
- **Terminado cuando:**
  - La CI está en verde en un PR, con la CLI fijada y usando el `supabase/config.toml` del repo.
  - El pre-commit rechaza un `.p12` de prueba.
  - Buscar «pendiente de aplicar» o «Aún no desplegado» no devuelve textos obsoletos.
  - `npm run check` y `npm run build` pasan.
- **Tamaño:** S · 1 sesión.
- **Riesgos:**
  - `npm audit` puede romper la CI por avisos de terceros. Se mitiga con el nivel high y excepciones fechadas.
  - Una versión mayor de las actions cambia la versión de Node con la que corren.

#### H02 · SEO completo (R1)

- **Qué es:** que Google encuentre e indexe bien la web pública, siguiendo el prompt del dueño y con el informe de 7 partes. Hoy `/sitemap.xml` y `/robots.txt` responden 404 en HTML porque esos archivos no existen; además, el matcher del middleware también corre sobre esas rutas (se corrige en H06).
- **Qué se hace:**
  - **Diagnóstico escrito.** Ya está hecho, en solo lectura, el 2026-10-09. Hechos verificados:
    - no existen `app/sitemap.ts`, `app/robots.ts` ni `public/sitemap.xml` (en `public/` solo está `hero-cordero.webp`), así que las dos rutas dan 404; el matcher del middleware también corre sobre ellas;
    - `metadataBase` apunta a `https://elojodelamo.com` (`app/layout.tsx`), mientras que producción es `ojo-del-amo.vercel.app`;
    - `/pedido/[id]` (los datos de un pedido, accesibles con su UUID) no declara noindex;
    - el `h1` del Hero nace con opacidad 0, lo que afecta al LCP y a la lectura sin JavaScript;
    - ninguna página define su propio canonical, Open Graph ni Twitter: solo existe la metadata del layout;
    - las señales de idioma están mezcladas: el servidor cambia de idioma por `Accept-Language` en la misma URL;
    - las rutas ya están clasificadas en públicas, transaccionales y privadas.
  - **`sitemap.xml`:** responde 200, en XML, con URLs absolutas y canónicas.
    - Entran `/`, `/menu`, `/privacidad` y `/terminos`.
    - `/pedido` se decide en el diagnóstico: entra al sitemap solo si su HTML sin JavaScript muestra contenido propio; si no, queda indexable pero fuera del sitemap.
    - Quedan fuera `/pedido/[id]`, la cuenta, la autenticación y `/admin`.
    - `lastmod` solo cuando la fecha es real.
  - **`robots.txt`:** permite lo público y referencia el sitemap. No lleva `Disallow` para `/admin` (ver sección 8).
  - **Metadatos:**
    - títulos únicos con template y descriptions de 160 caracteres como máximo;
    - canonical en cada página (`/pedido` sin parámetros);
    - Open Graph completo, Twitter con `summary_large_image` y `og:locale` en el idioma servido;
    - `apple-icon` e imagen para compartir de 1200×630.
  - **noindex:**
    - `/pedido/[id]` (con noindex y nofollow), `/mis-pedidos`, `/login`, `/registro`, `/recuperar-contrasena` y `/actualizar-contrasena`;
    - `/admin/*`, con la cabecera `X-Robots-Tag`.
  - **Idioma:** el servidor decide «cookie y, si no hay, español» y envía la cabecera `Content-Language`. Google y las herramientas siempre reciben `lang="es"` en la misma URL. El multilenguaje sigue funcionando con la cookie, y la sugerencia de idioma pasa al navegador en H03. Sin `hreflang` ni `alternates` por idioma mientras todo se sirva en la misma URL; se agregan solo si DR3 abre `/en`.
  - JSON-LD `Restaurant` solo con datos verificados.
  - Se crea `app/not-found.tsx` (hoy no existe), con sus textos en `messages`.
  - Informe de 7 partes.
- **Cómo (mini):**
  - **URL del sitio:** `lib/site.ts` (módulo puro) define `SITE_URL`, que sale de `NEXT_PUBLIC_SITE_URL`; si falta, de `VERCEL_PROJECT_PRODUCTION_URL`; y si falta, `https://ojo-del-amo.vercel.app`. También define `SITEMAP_ROUTES`.
  - `metadataBase` (`app/layout.tsx:24`) pasa a usar `SITE_URL` antes de emitir cualquier canonical.
  - **Archivos nuevos:** `app/sitemap.ts` y `app/robots.ts`. El `lastmod` de `/menu` sale de `max(menu_items.updated_at)`, solo leyendo; si la consulta falla, se omite.
  - **Open Graph:** `lib/seo.ts` define un `baseOpenGraph` que cada página extiende, porque el `openGraph` de una página reemplaza completo al del padre. El canonical va en cada página, nunca en la raíz.
  - **Páginas de autenticación:** como son de cliente, cada una recibe un `layout.tsx` de servidor que solo pone la metadata.
  - **Panel:** la cabecera de `/admin/*` se pone en `next.config.ts`, sin tocar archivos del panel.
  - **Idioma:** `i18n/request.ts:17-20` deja de leer `Accept-Language`. Se ajustan `tests/unit/i18n.test.ts:24-27` y `smoke.spec.ts:28`.
  - **JSON-LD:** `components/seo/RestaurantJsonLd.tsx` va en la portada.
    - Escapa `<` con `JSON.stringify(...).replace(/</g,"\\u003c")`.
    - Toma los datos de `BUSINESS`.
    - Se crea `lib/business-hours.ts` (hoy no existe), con los horarios estructurados por día, como fuente única que reemplaza el texto de `footer.hours_monday` y `footer.hours_tue_sun` en `messages/es.json`; el Footer la usa (sin cambio visual).
    - Los horarios y `geo` se emiten solo cuando el dueño los confirme.
    - Se omiten `priceRange`, `email` y `logo` mientras falten.
    - Se unifica la dirección, que hoy está en `BUSINESS` de `lib/legal.ts` y en `footer.address_line_2` de `messages/es.json`.
  - **Lo que no se toca, por las restricciones del dueño** (se anota en los pendientes del informe):
    - diseño, carrito y pedidos, esquema de Supabase, autenticación y `middleware.ts` (el matcher va en H06), productos y panel;
    - la configuración de Auth de Supabase (Site URL y Redirect URLs): por eso el cambio de dominio es un paso aparte, al terminar el bloque 1;
    - el `h1` que llega con `opacity:0` (`Hero.tsx:112-117`) y las animaciones con `initial={{opacity:0}}`, que van a H33;
    - el enlace a `/admin/login` del footer (DR6).
- **Depende de:** nada; puede ir en paralelo con H01. Necesita DR2 y DR3.
- **Toca producción:**
  - Sin migración.
  - Deploy junto con H03, avisando antes y con permiso.
  - Variable `NEXT_PUBLIC_SITE_URL` en Vercel (no es secreta).
  - El sitemap se envía en Search Console.
  - Se mide el TTFB para decidir DR10.
- **Aporta el dueño:**
  - la decisión DR2 (si hay dominio propio, el cambio va en el paso aparte «Cambio de dominio»);
  - horarios confirmados y el pin del local;
  - el logo en SVG y en PNG de 512 px o más;
  - una foto real para compartir, o su aprobación para una imagen provisional hecha a partir de `hero-cordero.webp`;
  - el enlace de Google Business Profile y el rango de precios;
  - acceso a Search Console.
- **Terminado cuando:**
  - Hay pruebas unitarias de `sitemap()` y `robots()`.
  - Las e2e comprueban:
    - `/sitemap.xml` responde 200, en XML y con URLs absolutas;
    - `/robots.txt` responde 200 en texto plano;
    - canonical y noindex correctos en cada ruta, incluido `/pedido/[id]`;
    - `og:image` también en `/menu`;
    - `lang="es"` y `Content-Language: es` sin cookie, aunque llegue `Accept-Language: en`.
  - La Prueba de resultados enriquecidos no muestra errores.
  - Lighthouse SEO da 90 o más en `/` y `/menu`.
  - Se revisaron responsive, textos `alt`, enlaces internos, la página 404 y la accesibilidad básica.
  - `curl` sin JavaScript muestra el texto de la página.
  - Pasan `npm run dead-code`, check y build.
  - Se entregó el **informe de 7 partes:**
    1. Causa del error.
    2. Archivos modificados.
    3. Cambios SEO.
    4. Pruebas.
    5. Pendientes y datos que faltan del restaurante.
    6. Despliegue en Vercel.
    7. Pasos exactos en Search Console: enviar el sitemap; Inspección de URL de `/` y `/menu` con solicitud de indexación; informe de robots.txt; revisar «Páginas» a los 3–7 días. Ojo: la verificación con la etiqueta HTML (la meta de `app/layout.tsx`) solo valida la propiedad de prefijo de URL de ese host. Un cambio de dominio necesita una propiedad nueva, o una propiedad de dominio verificada con un registro TXT en el DNS.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Un canonical con el dominio equivocado. Por eso `SITE_URL` va primero.
  - Quien navega en inglés pierde la detección hasta que sale H03. Por eso se publican juntas.
  - La marca repetida en el título si la ponen tanto el template como los mensajes.
  - Cambiar de dominio obliga a redirigir con 308, a crear una propiedad nueva en Search Console y a volver a enviar el sitemap. Por eso va en su propio paso, «Cambio de dominio».

#### H03 · Globo de idioma, tema en el panel y listas legibles (R2, R3, R4 y la detección de R5)

- **Qué es:**
  - el selector de idioma pasa a ser una bolita con un globo;
  - el idioma y el tema llegan al panel;
  - las listas desplegables se leen bien en modo oscuro;
  - el navegador sugiere el idioma del visitante.
- **Qué se hace:**
  - **Bolita de idioma:** sin texto; al hacer clic abre la lista de idiomas. Va en la web, en el panel y en el login del panel.
  - **Botón de tema:** `ThemeToggle` en el panel (barra móvil y pie del `Sidebar`) y en `/admin/login`.
  - **Listas desplegables** legibles en todo el sitio y el panel.
  - **Sugerencia de idioma:** en la primera visita sin cookie aparece «¿English?». Se cambia con un clic y no hay redirección. Si la persona la cierra, se recuerda.
    - Se pinta solo en el cliente, después de la hidratación, con `data-nosnippet` y en posición fija, para que no entre en los fragmentos de Google ni mueva la página (sin CLS).
    - No se escribe ninguna cookie hasta que la persona hace clic.
  - **Panel según DR4:**
    - si DR4 = por partes, el menú lateral, el login del panel y los botones fijos pasan a claves `admin.*`, para que la bolita del panel cambie algo visible;
    - si no, la bolita muestra la nota «el panel está en español».
  - **Tema del sistema (opcional, según DR7):** si no hay una elección guardada, se usa el tema del sistema.
- **Cómo (mini):**
  - **Menú de idioma:** `LanguageSwitcher.tsx` pasa a ser `LanguageMenu.tsx`.
    - Botón `Globe` con `aria-haspopup="menu"`, `aria-expanded` y `aria-label="Idioma / Language"`.
    - Opciones `menuitemradio` con `aria-checked`, que responden a Esc, a las flechas y al clic fuera.
    - La lista sale de `LOCALES` y `LOCALE_NAMES`, así que crece sola con cada idioma nuevo.
    - Usa `setLocale` y queda por encima del header (`z-50`) y del menú móvil (`z-[60]`).
  - **Dónde se monta:** `Navbar.tsx:112-113,144-145`, `Footer.tsx:91`, `Sidebar.tsx:57-68,163-174` y `app/admin/login/page.tsx`.
  - **Detección:**
    - función pura `suggestLocale(navigator.languages, LOCALES)`, que acepta códigos regionales (`pt-BR` → `pt`);
    - el texto `language.suggest` existe en cada idioma;
    - el «no gracias» se guarda en `localStorage`, siempre dentro de try/catch;
    - las páginas con `revalidate` que dependen de la cookie de idioma (`/menu` y `/pedido`) siguen siendo dinámicas por petición, para no guardar en caché un solo idioma.
  - **Estilos en `app/globals.css`:**
    - dentro de `@layer base`: `select, option, optgroup` con `--ojo-charcoal` de fondo y `--ojo-cream` de texto, más `option:checked` y `option:disabled`;
    - fuera de capa: `select.input { background-color: var(--ojo-charcoal) }`, porque `.input` (`:191-198`) gana sobre la capa base.
  - **Formularios afectados:** `InventoryForm.tsx:134`, `MenuItemForm.tsx:291`, `PurchaseForm.tsx:232` y los `<select>` de `ProductionPanel.tsx`. Los selectores de fecha y hora se revisan a ojo.
  - **Si DR4 = por partes:**
    - `lib/errors.ts:16` deja de importar `es.json` fijo;
    - el escáner de i18n también revisa los archivos del panel que ya se tradujeron (una lista que solo crece).
  - **Documentos y código viejo:**
    - se corrige `docs/20:24` (la primera visita ya no toma `Accept-Language`), `docs/20:33-35` (la etiqueta fija «Idioma / Language» que R2 elimina) y `docs/20:36-37,93-94`;
    - se quitan el comentario y la constante `LANGUAGE_LABEL` de `components/LanguageSwitcher.tsx:11-17` al pasar a `LanguageMenu.tsx`;
    - la regla F1 (colores por token) entra en `docs/00`.
- **Depende de:** H02 (la regla de idioma del servidor).
- **Toca producción:** sin migración. Deploy junto con H02.
- **Aporta el dueño:** las decisiones DR4 a DR7; probar en su celular y su PC, en claro y en oscuro.
- **Terminado cuando:**
  - Se reescribe la e2e de `smoke.spec.ts:24-43` (de combobox a botón con `menuitemradio`): abrir con teclado y con ratón, elegir inglés, recargar y seguir en inglés.
  - Una e2e con `en-US` y sin cookie muestra la sugerencia, mantiene `lang="es"` y no crea la cookie hasta el clic.
  - El HTML del servidor no trae la sugerencia (solo aparece después de la hidratación).
  - Hay prueba unitaria de `suggestLocale`.
  - Hay capturas de las listas en modo oscuro, en Chrome, Edge y Firefox, con contraste de 4,5:1 o más.
  - Los dos botones aparecen en el panel, en móvil y en escritorio.
  - Pasan `i18n:check`, check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Que el menú quede detrás del header o del menú móvil.
  - Algunos navegadores ignoran los estilos de `option`. En iOS y Android la lista es nativa y sigue el tema del sistema, así que se lee bien.
  - Una burbuja de sugerencia insistente: se muestra una sola vez.

#### Paso aparte · Cambio de dominio (solo si DR2 = dominio propio)

- **Qué es:** pasar la web de `ojo-del-amo.vercel.app` al dominio propio sin romper el inicio de sesión ni la indexación. Va aparte de H02 porque toca la configuración de Auth de Supabase, que R1 prohíbe tocar dentro de la SEO.
- **Qué se hace:** una lista de comprobación, en este orden:
  1. Conectar el dominio en Vercel, con redirección 308 desde `vercel.app`.
  2. En Supabase Auth, cambiar el Site URL y agregar el dominio a los Redirect URLs. La recuperación de contraseña usa `window.location.origin`, así que sin esto sus correos quedan rotos en el dominio nuevo.
  3. Poner el dominio en `NEXT_PUBLIC_SITE_URL` (Vercel) y volver a desplegar.
  4. Crear una propiedad nueva en Search Console, o una propiedad de dominio verificada con un registro TXT en el DNS.
  5. Volver a enviar el sitemap.
  6. Probar la recuperación de contraseña de punta a punta.
- **Cómo (mini):** se hace en los paneles de Vercel y de Supabase, siguiendo la lista, y cada ajuste queda anotado en `docs/08`. El código no cambia, porque `SITE_URL` sale de la variable (H02).
- **Depende de:** H02 y DR2.
- **Toca producción:** sí: dominio, DNS y configuración de Auth, solo con permiso explícito del dueño en esa conversación. Sin migración.
- **Aporta el dueño:** el acceso al DNS del dominio y su aprobación.
- **Terminado cuando:**
  - `vercel.app` redirige con 308 al dominio;
  - el canonical y el sitemap usan el dominio nuevo;
  - la recuperación de contraseña funciona;
  - la propiedad nueva de Search Console tiene el sitemap enviado.
- **Tamaño:** XS · media sesión. No suma al total si DR2 = vercel.app.
- **Riesgos:** correos de recuperación o de confirmación rotos si falta un Redirect URL; perder posiciones si falta la redirección 308.

### Bloque 2 · Red de seguridad y primeros arreglos (~9 sesiones)

*Prueba del dueño (P6):*
- Hacer un pedido de invitado completo y uno desde el panel.
- Registrar una compra mixta (una parte del hogar).
- Borrar una compra de prueba y ver que el stock vuelve a su valor.
- Registrarse con un correo de prueba y recibir el correo de confirmación (todavía con el correo de Supabase; el SMTP propio se activa con la v1.1).
- Recorrer el panel después de la actualización de Next.

#### H04 · Red de pruebas y robustez (parte de la Fase 5 de docs/12)

- **Qué es:** poner pruebas automáticas al flujo del dinero y avisos de error antes de tocar `create_order`, las compras y el empaquetador. No cambia nada visible.
- **Qué se hace:**
  - **Pruebas e2e** de un pedido de invitado completo y de un pedido desde el panel (pendientes de la F3).
  - **Variables de entorno:** `lib/env.ts` las valida al arrancar y desaparecen los `process.env.X!` de `lib/supabase/{client,server,middleware}.ts`.
  - **Páginas de error:** `app/error.tsx`, `app/global-error.tsx` y `app/loading.tsx`, con sus textos en `messages`.
  - **Avisos:** Sentry en plan gratuito (DR8) y un registro de errores estructurado, sin datos personales.
  - **Prueba T7:** cada código de error de SQL tiene su mensaje en `messages`.
  - **Modales base:** `Dialog` y `Sheet` accesibles (A11Y-03), con `role="dialog"`, foco atrapado, Esc y retorno del foco.
  - **Límite de tamaño:** regla de ESLint `max-lines: 300`, con una lista de excepciones que solo puede achicarse.
  - **Mensaje de error:** `NewOrderModal.tsx:144` pasa a usar `friendlyError` (C6).
  - **Correo de la cuenta (DR21):** «Confirm email» sigue activo, y Supabase Auth pasa a enviar con el SMTP del proveedor de DR25 en vez del correo por defecto de Supabase, que tiene un límite bajo de envíos y es solo para pruebas. Se corrige la recomendación de desactivar «Confirm email» en `docs/08` (tabla «Configuración pendiente en Supabase»).
    - El SMTP del proveedor de DR25 se deja configurado y probado, pero Supabase Auth empieza a usarlo recién al publicar la v1.1 (H07, o a más tardar H14): ese proveedor recibe el correo de cada persona que se registra, y la política vigente solo nombra a Supabase y a Vercel (regla 8). Mientras tanto sigue el correo por defecto de Supabase.
- **Cómo (mini):**
  - Las e2e se escriben contra el código actual y tienen que pasar sin cambiarlo.
  - **Sentry:**
    - `sendDefaultPii: false`, sin guardar la IP y con un `beforeSend` que borra el cuerpo, las cookies y los campos personales; así corre sin datos personales hasta que la v1.1 lo nombre (regla 8);
    - el id del pedido va en el contexto;
    - el token vive solo en Vercel y en la CI;
    - el dominio de ingesta de Sentry se agrega a `connect-src` (todavía en `next.config.ts`; desde H06, en `lib/csp.ts`).
  - Desde ya, los modales nuevos (Configuración, Marketing, despacho) usan el `Dialog` base.
- **Depende de:** H01.
- **Toca producción:** sin migración. Deploy de Sentry y de las páginas de error, y cuenta de Sentry. Los datos del SMTP de Auth se dejan listos y anotados en `docs/08`; el SMTP propio se enciende en el panel de Supabase con permiso, al publicar la v1.1 (H07).
- **Aporta el dueño:** crear la cuenta gratuita de Sentry o autorizar a crearla; responder DR8, DR21 y DR25; la cuenta del proveedor de correo con su dominio verificado.
- **Terminado cuando:**
  - Las e2e de invitado y de admin están en verde en la CI.
  - Un error forzado llega a Sentry con un id de pedido simulado y sin datos personales. Se fuerza en local, o en un preview sin crear pedidos, porque el preview usa la base de producción (regla 10).
  - `max-lines` está activo, con `lib/database.types.ts` excluido por `ignores` y la lista de excepciones igual a la tabla de la sección 2.
  - El proveedor de DR25 tiene su dominio verificado (SPF y DKIM) y un envío de prueba desde su panel llega. El registro de prueba por el SMTP nuevo se hace en H07, al activarlo con la v1.1.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - E2e frágiles por Realtime y Storage. Se mitiga con datos sembrados y esperando el estado, no un tiempo fijo.
  - Sentry sin filtro capturaría datos personales.

#### H05 · Compras del hogar (R16)

- **Qué es:** una casilla «Esto es del hogar» en Compras, para las compras mixtas, sin mezclar el hogar con el restaurante.
- **Qué se hace:**
  - La casilla desactiva «Sumar al inventario».
  - Una compra del hogar nunca toca el stock ni los indicadores del negocio.
  - `/admin/gastos/hogar` también lista las compras del hogar.
  - La fecha por defecto sale en hora de Ecuador.
  - **Borrar una compra devuelve el stock:** hoy se borra desde el navegador (`components/admin/PurchaseRow.tsx`) y el inventario no se descuenta. Pasa a una RPC del servidor.
- **Cómo (mini):**
  - **Migración `…_compras_del_hogar.sql`:**
    - `purchases.scope public.expense_scope not null default 'restaurante'`; las filas viejas quedan como restaurante;
    - `register_purchase` valida el `scope` y, si es hogar, nunca suma al inventario;
    - `daily_points` filtra solo el restaurante, con `create or replace` y la misma firma;
    - una RPC nueva devuelve las compras del hogar, revocada a `public` y `anon`;
    - `delete_purchase(purchase_id)`: `SECURITY DEFINER`, `search_path` fijo, `is_admin()` dentro, revocada a `public` y `anon`. En una sola transacción resta del inventario lo que esa compra sumó (si era del restaurante y sumaba stock) y borra la compra; devuelve `{ok,error,message}`.
  - **Fila de la compra:** `PurchaseRow.tsx` deja de hacer el `delete` desde el navegador y llama a `delete_purchase` por `lib/services`.
  - **Finanzas:** el hogar pasa a ser gastos del hogar más compras del hogar. La consulta nueva va en `lib/services/expenses.ts`; `lib/finance.ts` (615 líneas) solo recibe un cambio mínimo para usarla y sigue en la lista de excepciones hasta H31a.
  - **Formulario:** `PurchaseForm.tsx` (339 líneas) se parte al agregar la casilla. La fecha pasa a `ecuadorInputValue` y `ecuadorLocalToUTC` (`:27-29,83,106`).
  - **Modales de finanzas:** `DayDetailModal.tsx:118-123` y `RangeBreakdownModal.tsx:110-115` solo reciben el filtro y siguen en la lista de excepciones hasta H31a.
  - **Documentos:** leer `docs/03`, `docs/04` y `docs/05`; actualizar `docs/02`, `docs/04`, `docs/05` y `supabase/README.md`, y regenerar los tipos.
- **Depende de:** H04.
- **Toca producción:** migración que cambia `register_purchase`, `daily_points` y el borrado de compras (dinero e inventario), con respaldo antes (orden seguro, regla 4). Deploy y tipos regenerados.
- **Aporta el dueño:** confirmar que una compra mitad y mitad se registra como dos compras; probar una compra mixta.
- **Terminado cuando:**
  - `verify:schema` comprueba que una compra del hogar no cambia el inventario ni `daily_points`.
  - `verify:schema` comprueba que `delete_purchase` deja el stock como estaba antes de la compra, que anon y un cliente reciben un rechazo y que borrar una compra del hogar no toca el inventario.
  - Los totales del seed coinciden con los de antes.
  - Una e2e confirma que la compra aparece en Hogar y no en Stock.
  - Hay prueba unitaria de `splitExpensesOnDay`.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - `daily_points` alimenta todo el panel, así que hace falta una prueba de regresión.
  - Si el insumo de la compra ya se consumió, el stock quedaría en negativo. `delete_purchase` lo detecta y lo informa en su `message`; qué hacer en ese caso se acuerda con el dueño al empezar la fase.

#### H05b · Imágenes de platos e ingredientes (R17)

- **Qué es:** al crear o editar un plato o un ingrediente, un botón «Cargar imagen» sube la foto que se usará en la carta (y, más adelante, en la personalización de H28). Hoy el plato solo acepta una URL escrita a mano y el ingrediente no tiene imagen.
- **Qué se hace:**
  - En el editor de platos, «Cargar imagen» con vista previa, cambiar y quitar. La URL manual queda como opción avanzada.
  - En el formulario de ingredientes, el mismo botón.
  - La imagen se achica y se pasa a WebP en el navegador antes de subirla (máximo 1600 px de ancho y 2 MB).
  - Al reemplazar o quitar una imagen, la anterior se borra del bucket.
- **Cómo (mini):**
  - **Migración `…_imagenes_de_la_carta.sql`:**
    - bucket `menu-images` de lectura pública, con límite de tamaño y tipos (`image/webp`, `image/jpeg`, `image/png`);
    - policies de Storage: subir, reemplazar y borrar solo con `is_admin()`;
    - `inventory_items.image_url` (texto, 500 caracteres como máximo, igual que `menu_items.image_url`).
  - **Código:** `lib/services/images.ts` sube y borra; `ImageUploadField.tsx` es un componente de 300 líneas o menos que usan los dos formularios. `MenuItemForm.tsx` (576 líneas) no crece: el campo nuevo vive en su propio componente y el formulario sigue en la lista de excepciones hasta H28.
  - **Web pública:** `next/image` con el dominio de Storage permitido en `images.remotePatterns`; la CSP ya permite `img-src` de Supabase (confirmarlo).
  - **Textos:** el panel sigue en español (o `admin.*` si DR4 = por partes).
  - **Documentos:** `docs/02`, `docs/04` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H04.
- **Toca producción:** migración aditiva (bucket, policies y columna) y deploy (orden seguro, regla 4).
- **Aporta el dueño:** las fotos de los platos y de los ingredientes.
- **Terminado cuando:**
  - `verify:schema` comprueba que anon y un cliente no pueden subir ni borrar en `menu-images`, y que anon sí puede leer.
  - Una e2e carga una imagen en un plato, la ve en `/menu`, la reemplaza y confirma que la anterior se borró.
  - Una prueba unitaria confirma el achicado y el límite de tamaño.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Fotos muy pesadas desde el celular: por eso se achican antes de subir.
  - Imágenes huérfanas en el bucket: se borran al reemplazar.

#### H06 · Actualizar Next (P2)

- **Qué es:** subir a la versión estable vigente de Next (16 o posterior) para cerrar la alerta de postcss, antes de configurar el empaquetador para la traducción, los mapas y los nonces.
- **Qué se hace:**
  - Actualizar `next`, `eslint-config-next` y `next-intl` a versiones compatibles, con el codemod oficial.
  - Renombrar `middleware.ts` a `proxy.ts` si la versión lo exige.
  - **Crear `lib/csp.ts`** (módulo puro) y que `next.config.ts` lo importe. Se mueve la política tal como está, **sin cambiar nada de ella**: desde aquí, cada fase que agregue un dominio o un worker lo hace en ese archivo.
  - Que el matcher excluya las rutas de metadata (`sitemap.xml`, `robots.txt`, `icon`, `apple-icon`, `opengraph-image`) y los prefetch. Es el pendiente que dejó H02.
  - `npm audit` en nivel high pasa a bloquear la CI.
- **Cómo (mini):**
  - Rama propia; `npx @next/codemod@<versión> upgrade` y la guía oficial de migración.
  - Revisar la compatibilidad de `@supabase/ssr`, framer-motion, Recharts y Sentry.
  - Comparar la salida de `npm run build` y el Lighthouse de `/` y `/menu`, antes y después.
  - `lib/csp.ts` exporta una función por tipo de ruta (pública y panel) que devuelve la cadena de la cabecera; una prueba unitaria compara su salida con la política actual, carácter por carácter.
- **Depende de:** H04 (las e2e protegen la actualización).
- **Toca producción:** deploy. Sin migración.
- **Aporta el dueño:** responder DR9; probar el login del panel en el preview. Un pedido en el preview es un pedido en producción (regla 10): solo con permiso explícito y borrándolo después; si no, el pedido se prueba en el Supabase local.
- **Terminado cuando:**
  - La CI, las e2e y el build están en verde.
  - `npm audit` no muestra avisos altos.
  - Lighthouse no empeora.
  - Pedir `/sitemap.xml` ya no pasa por la sesión.
  - La e2e de cabeceras confirma que la CSP servida es la misma de antes, ahora generada por `lib/csp.ts`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Dependencias incompatibles y cambios en la caché.
  - Si se pospone, H10, H15 y H32 se configuran sobre Next 15 y habrá que rehacerlos.

### Bloque 2c · Correcciones de la auditoría 2 (~7 sesiones)

> Sale de `docs/26-auditoria-profunda-2.md` (2026-10-09, sobre el commit `4bdc315`): 132 hallazgos confirmados por verificadores independientes (0 críticos, 5 altos, 68 medios, 59 bajos); 57 ya estaban planificados en alguna fase y 75 son nuevos. Ninguno permite hoy robar dinero ni leer datos ajenos: la base aguanta; lo que falla está alrededor (límites, pruebas, pantallas, documentos). Este bloque cierra lo nuevo que no tiene fase y adelanta lo que toca el camino del dinero; lo demás se suma a su fase (tabla al final del bloque). Va antes del bloque 3 porque H07–H10 construyen encima de la herramienta de verificación, de los límites y de las pruebas que aquí se arreglan.

*Prueba del dueño (P6):*
- Abrir `/pedido/abc`, `/una-url-que-no-existe` y `/admin/no-existe` y ver la página 404 propia (o el panel) en vez de una pantalla técnica.
- Ver en el tema claro los badges «pagado» y «sin pagar» con color legible.
- Confirmar un pedido de prueba con la red cortada a medias y comprobar que no se duplica (y borrarlo).
- Dar permiso, si acepta DR41, para una RPC temporal que muestre las cabeceras que llegan en producción (se borra al terminar).

#### H06b · Auditoría 2, parte A: script seguro, límites y espejo en SQL

- **Qué es:** hacer segura la propia herramienta de verificación y cerrar los huecos de la base que la auditoría encontró (`docs/26` §3.1, §3.2 y §6.1 parte A).
- **Qué se hace:**
  - **`verificar-esquema.mjs` deja de ser destructivo** (pruebas-11, -12): guardia `IS_LOCAL` / `--allow-remote` en toda escritura que no sea sobre filas de la suite, borrados solo por id, leer y restaurar el stock y la receta que usa, `try/finally` que limpia y reactiva los límites (regla B13).
  - **`client_ip()` deja de confiar en el primer valor de `x-forwarded-for`** (seguridad-bd-1): primero `cf-connecting-ip`, si no el último valor que añade el proxy, si no `x-real-ip`; tope global por ventana en `create_order` y tope de pedidos sin pagar también por IP. Antes, con permiso (DR41), se mira qué cabeceras llegan en producción.
  - **`track_orders` distingue `rate_limited`** de «no existe» (rutas-errores-1), y el seguimiento conserva el pedido ya cargado.
  - **Pedido idempotente** (rutas-errores-5, DR42): `client_ref` único generado al abrir el checkout; si llega dos veces, se devuelve el mismo pedido sin volver a descontar stock.
  - **Espejo en SQL** (regla B12): teléfono de 7 a 15 dígitos, dirección obligatoria en domicilio (CHECK `NOT VALID` + `validate`), ingrediente repetido en receta, tope de reserva, formato del correo de factura, `billing_email` solo con factura, `paid_at` y `payment_verified_at` fijados por trigger, `discard_receipt` solo sobre objetos existentes, `privacy_version` en `app_settings` que `create_order` y `guard_profile` contrastan (seguridad-bd-6).
  - **Pedidos abandonados** (seguridad-bd-5, DR39): si el dueño acepta, cancelar (devuelve stock) y anonimizar los que nadie cerró; si no, documentar el plazo.
- **Cómo (mini):** una sola migración `…_auditoria2_endurecimiento.sql`, idempotente, que solo agrega (columnas, CHECK `NOT VALID`, trigger, función `client_ip` nueva); `docs/02` y `docs/03` en el mismo commit; tipos regenerados; cada punto con su fila en `verify:schema`.
- **Depende de:** H04 y H06.
- **Toca producción:** migración (orden seguro, regla 4): CI en verde, permiso, respaldo porque toca `orders`, aplicar, tipos. La RPC temporal de cabeceras (DR41) se crea y se borra en la misma conversación.
- **Aporta el dueño:** responder DR39, DR41 y DR42.
- **Terminado cuando:** `verify:schema` corre dos veces seguidas en local y deja el seed idéntico; 11 `create_order` con `X-Forwarded-For` distinto → la 11.ª sigue `rate_limited`; dos llamadas con el mismo `client_ref` → un pedido; `customer_phone: 'abc'` y domicilio sin dirección → `invalid_input`; la unitaria que lee el script falla si aparece un DELETE sin `&id=eq.`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** cambiar `client_ip()` sin saber qué cabecera llega en producción podría bloquear a todos con `'unknown'`; por eso primero se mira con DR41 y la migración tiene plan de vuelta (la función anterior).

#### H06c · Auditoría 2, parte B: pruebas que faltaban

- **Qué es:** que la CI pruebe lo que la documentación ya decía que probaba (`docs/26` §3.3, §3.4 y §6.1 parte B).
- **Qué se hace:**
  - **Matriz rol × función** (pruebas-4 = seguridad-bd-9): tabla `[función, args, {anon, cliente, admin}]` recorrida con los tres tokens, más la comparación del catálogo (`has_function_privilege`) contra una lista blanca versionada en `scripts/funciones-publicas.json`.
  - **`track_orders`** (pruebas-1): sección 5c (una fila con `items` y sin teléfono ni dirección; uuid inexistente → `[]`; 25 ids → máximo 20; límite → `rate_limited`) y la e2e que ve el plato y el código corto.
  - **Derechos LOPDP columna por columna** (pruebas-5, -6, -7): `export_my_data` con la lista de columnas esperadas y sin `role`; `delete_my_account` sobre un pedido con todos los campos personales; `anonymize_old_orders` con factura de 100 días y de 8 años, `invalid_input` e idempotencia (regla T8).
  - **Registro real** (pruebas-8): `signup` con metadatos en el script para que corra `handle_new_user`.
  - También: `discard_receipt` (pruebas-3), tres tablas internas con token de cliente (pruebas-13), límite por teléfono en dos cubetas (pruebas-19), `sanitize` del carrito (pruebas-14), HSTS y `Permissions-Policy` (pruebas-16), `knip` en CI (pruebas-17), `test-results/` fuera de git (clean-code-20).
  - Al cerrar: `docs/00` §7 y S8, `docs/10` y `docs/23` (N4, N5, N7, N9, N13) citan las pruebas reales por archivo y sección.
- **Cómo (mini):** todo en `scripts/verificar-esquema.mjs`, `tests/unit` y `tests/e2e`; sin migraciones salvo la de privilegios que apareció al hacerlo (ver «Hecho»); la CI debe ponerse en rojo si se quita un `revoke` a propósito en local.
- **Depende de:** H06b.
- **Toca producción:** solo la migración de privilegios `20261010150000` (sin datos), que se aplica junto a la de H06b (regla 4).
- **Aporta el dueño:** nada.
- **Terminado cuando:** la matriz cubre todas las funciones de `public`; `docs/23` no tiene filas que citen pruebas inexistentes; `npm run check` incluye `dead-code`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** pruebas que tarden demasiado en la CI; se reparten en secciones y se mide el tiempo.
- **Hecho (2026-10-10, rama `fase/h06c-auditoria2-b`):** todo lo anterior, con dos ajustes respecto al plan. (1) La comparación del catálogo no usa una RPC sino `psql` en la CI (`scripts/verificar-privilegios.mjs` con el `DB_URL` del Supabase local), así no hay función nueva que exponer. (2) Al recorrer todas las funciones de `public` aparecieron siete helpers puros (`try_*`, `receipt_path`, `is_receipt_url`, `app_storage_host`) todavía ejecutables por anon y authenticated: la migración `20261010150000` les quita EXECUTE (solo privilegios, sin datos; `is_receipt_url` y `app_storage_host` conservan `authenticated` porque los evalúa el CHECK de `orders` con el rol que escribe), así que la fase sí trae una migración y se aplica en producción junto a la de H06b (regla 4). El límite 10/h por teléfono se prueba simulando una IP distinta por intento con `cf-connecting-ip` (en local no hay Cloudflare que la pise); el 40/h por IP queda escrito como no ejercitado en S8. De paso se cierran pruebas-9 (e2e del cliente: `/admin` → portada, «Mi cuenta» con sus derechos), que estaba en G01, y pruebas-13 (tablas internas), que estaba en H07; H08, H13a y H32 ya no tienen que agregar pruebas-7, -14 ni -16. **La prueba §8b encontró un fallo real de minimización:** teléfono y cédula seguían en los metadatos de Auth porque GoTrue los reescribe al confirmar el correo; migración `20261010160000` (trigger BEFORE en `auth.users`).

#### H06d · Auditoría 2, parte C: rutas, errores y pantallas

- **Qué es:** que ninguna URL rara, red caída ni dato malo deje al cliente o al dueño ante una pantalla técnica o un estado falso (`docs/26` §6.1 parte C; regla S11 y C11; cierra DR38).
- **Qué se hace:**
  - **URL que no tenemos:** `/pedido/<no-uuid>` → `notFound()` y se detiene el polling (rutas-errores-4, validacion-10); `?desde`/`?hasta` y `?tipo=` validados con `parseDateKey` y `parseOrderType` (rutas-errores-3, -9); `app/admin/(panel)/error.tsx` y un catch-all del panel que lleva al inicio del panel (rutas-errores-12); ids de `localStorage` saneados (rutas-errores-14).
  - **Fallo ≠ vacío:** el panel y «Mis pedidos» leen `{data, error}` y muestran un aviso `role="alert"` (rutas-errores-7); `loadMenu` devuelve `degraded` y la carta en modo degradado no deja confirmar pedidos con ids `local-…` (rutas-errores-8).
  - **Enlaces de correo vencidos:** `/actualizar-contrasena` lee `#error_code` y ofrece pedir otro (rutas-errores-6).
  - **`finanzas/error.tsx`** sin `error.message` y con `logError` (rutas-errores-2); regla `no-console` (rutas-errores-15, clean-code-14).
  - **Formularios del panel:** precio > 0, campo de stock vacío, cantidad vacía en receta, extensión por MIME (validacion-4, -5, -7, -8).
  - **Pequeños pero visibles:** precios de la portada desde la carta (clean-code-1), fecha de gastos en hora de Ecuador (clean-code-5), el aviso de bienvenida ya no tapa «Ver pedido» en el celular (i18n-a11y-perf-17), el escáner i18n revisa los archivos del panel ya traducidos (i18n-a11y-perf-19).
  - **Tokens de estado** (i18n-a11y-perf-1, F2 adelantada): `--ojo-ok/warn/danger/info` con contraste ≥ 4,5:1 en ambos temas, en los 6 archivos con clases fijas, y la prueba `theme-contrast.test.ts`.
- **Cómo (mini):** sin migraciones; `lib/validation.ts` gana `parseUuid`, `parseDateKey`, `parseOrderType`; cada cambio con la unitaria o e2e de la columna «prueba que falta» de `docs/26`; regla del boy scout en los archivos grandes que se toquen.
- **Depende de:** H06b (contrato `rate_limited`) y H06c (pruebas con red).
- **Toca producción:** deploy.
- **Aporta el dueño:** responder DR38 (recomendado: 404 propia con enlace al inicio; `/admin` desconocido → panel).
- **Terminado cuando:** e2e: `/pedido/abc` → 404, `/admin/no-existe` conserva el menú, base caída → aviso y no «No hay órdenes»; grep en CI de clases de color fijas → 0; `theme-contrast` en verde; Lighthouse de accesibilidad no baja.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** tocar `OrderTracker`, `CheckoutSheet` y `OrderFlow` (archivos grandes) antes de H13a; se cambia lo mínimo y se parte lo que se toque.
- **Hecho (2026-10-10, rama `fase/h06d-auditoria2-c`):** todo lo anterior, con estos matices. El seguimiento deja de consultar ante «no existe» o fallo y ofrece un botón «Intentar de nuevo» (no reintenta solo: con el límite de 60/min, seguir consultando lo empeoraba). La portada ya no escribe precios a mano: `Specialties` recibe la carta y busca cada plato por nombre (`lib/specialties-pure.ts`); si no está, no inventa el precio. El aviso de bienvenida va arriba en pantallas pequeñas (bajo la barra de navegación). Las validaciones de los formularios del panel viven en `lib/admin-forms-pure.ts` para poder probarlas. Los colores fijos no eran solo los 6 archivos de badges: el barrido completo encontró 17 archivos y 71 clases, todas reemplazadas por `--ojo-ok/warn/danger/info` (y `--ojo-muted` para «reembolsada»); el `--ojo-ember` del tema oscuro se aclaró a `#e06b4c` porque daba 3,6:1. La prueba de «base caída → aviso» del panel no se puede hacer con `page.route` (las páginas del panel consultan desde el servidor): se prueba la función pura `rowsOrDegraded` y, en el navegador, «Mis pedidos» de invitado con la RPC caída. Al poner el catch-all del panel, la regla `no-html-link-for-pages` de Next detectó cinco `<a href="/admin/…">` que pasaron a `<Link>`. La 404 del panel se ve con su menú, pero el código HTTP es 200: el `loading.tsx` del panel crea un límite de Suspense y Next transmite el cascarón antes de que la página llame a `notFound()`; como `/admin` es noindex y exige sesión, no afecta a Google ni a la persona, y no se cambia la estructura del panel solo por el código de estado.

#### H06e · Auditoría 2, parte D: documentación veraz

- **Qué es:** que los documentos digan lo que el código hace (`docs/26` §6.1 parte D; regla T9).
- **Qué se hace:** los 24 hallazgos `docs-vs-codigo` (cabecera de `docs/10`, deuda técnica ya cerrada, migraciones listadas a medias en `docs/08`, `.env.example` que no existe y no se crea, `supabase init --force`, «Confirm email» contra DR21, README raíz, CHANGELOG bajo «Sin publicar», punteros de `docs/23`, `AGENTS.md` idéntico a `CLAUDE.md` con su unitaria, `order_events` con sus cinco eventos), más la frase de `docs/02` sobre `order_events.note` y la línea de `docs/03` sobre efectivo en domicilio; `docs/10` gana la sección «Auditoría 2» con lo cerrado.
- **Cómo (mini):** un solo commit `docs(auditoria2)`; se corre la lista de cierre de fase (T9) sobre H01–H06.
- **Depende de:** nada (puede ir en paralelo con las otras partes).
- **Toca producción:** no.
- **Aporta el dueño:** nada.
- **Terminado cuando:** `grep -rn "en H0[1-6]\|Fase [5-7]" docs/ README.md CHANGELOG.md` no devuelve pendientes ya hechos; la unitaria `AGENTS.md` = `CLAUDE.md` pasa.
- **Tamaño:** XS · media sesión.
- **Riesgos:** ninguno técnico; solo que se vuelva a desactualizar, y para eso está T9.
- **Hecho (2026-10-10, rama `fase/h06e-auditoria2-d`):** los 24 hallazgos, en un solo commit `docs(auditoria2)`; además `next.config.ts` (comentario «Fase 5» → H32) y el `comment on table` de `order_events` queda para una migración futura (no se abre una migración solo por un comentario). La lista de cierre (T9) se corrió sobre H01–H06d: lo que sigue apareciendo son referencias legítimas a fases futuras o a estados de pedido («pendiente»).

**Hallazgos de la auditoría 2 que se suman a otras fases** (`docs/26` §6.2; al abrir cada fase se lee su fila):

| Fase | Hallazgos | Qué hay que agregar al texto de la fase |
|---|---|---|
| H07 | seguridad-bd-8 (pruebas-13 ya hecho en H06c) | `show_holder_id` con `false` recomendado si la cuenta es personal (DR11); `privacy_version` editable; las pruebas de RLS de `app_settings`, `rate_limits` y `receipt_cleanup_queue` ya existen (§1 y §8 del script): si H07 agrega policies, se amplían |
| H08 | seguridad-bd-5 (DR39 aprobado y hecho en H06b; pruebas-7 hecho en H06c) | El job solo programa `anonymize_old_orders` con pg_cron; la cancelación de abandonados y las pruebas de `invalid_input` e idempotencia ya existen |
| H09 | seguridad-bd-7, clean-code-12 | Helper `isAdmin` único antes de exigir `aal2`, para que los redirects de TS no diverjan |
| H11 | seguridad-bd-4 | Migrar `order_events.note` y limpiarlo en `anonymize_old_orders` y `delete_my_account` |
| H13a | rutas-errores-9, validacion-1 (formulario), -8, -17, clean-code-9, -10, -13, -18, -19, i18n-a11y-perf-12 (3 overlays públicos); pruebas-14 ya hecho en H06c | `useMenuFilter`; `lib/limits.ts`; `trackOrders()` en `lib/services/orders.ts`; códigos de error por causa; `CheckoutSheet`, `ItemPicker` y el carrito sobre `Dialog` |
| H13b | clean-code-2, -10 | `combo_extra_price` en `Line`; ocultar la casilla si es null |
| H14 | seguridad-bd-2, -3, pruebas-2, validacion-9, pruebas-5/-6 (columnas nuevas) | Tope de subidas y vínculo con el pedido (no solo bucket privado); guardar la ruta, no la URL; firma por bytes; `nosniff` |
| H15a / H17 | validacion-2 (si no se hizo en H06b), pruebas-10, clean-code-15 | Dirección obligatoria en SQL; e2e que cobra, cancela y elimina; tipar `TrackedOrder.status` |
| H16 | seguridad-bd-15 (DR40), clean-code-14 | Cifrar `profiles.cedula` y `orders.billing_id`, o escribir el riesgo aceptado con fecha; corregir la fila de `docs/10` |
| H27 | validacion-18 (si no se hizo en H06b), pruebas-7 | Correo válido antes del RIDE; factura menor a 7 años |
| H28 | validacion-3, -4 (`invalid_price`), clean-code-4 | `is_variants` + `variant_key`; RPC atómica de alérgenos; quitar el delete muerto de `MenuItemRow` |
| H31a | clean-code-5, -6, -7, -8, -17, rutas-errores-11 | Helpers de fecha; constantes con nombre; `monthlyGoals` con unitarias; RPC `orders_summary` |
| H31b | clean-code-3 (cierre), -11, -16, docs-vs-codigo-7 | `lib/inventory-pure.ts`; `m()` con objeto o generado desde `seed.sql` |
| H32 | docs-vs-codigo-16 (pruebas-16 ya hecho en H06c) | Las aserciones de HSTS, `Permissions-Policy` y `/admin/login` ya existen en `smoke.spec.ts`; H32 las amplía con la CSP por nonce |
| H33 | i18n-a11y-perf-2 a -16 (menos -1, adelantado), -9, -15, -22, docs-vs-codigo-20 | Sin cambios de alcance; marcar A11Y-02 como hecho en H06d |
| H34 | validacion-5 | RPC `adjust_stock`; el UPDATE directo desaparece con los movimientos. **Hecho (2026-10-13):** `inventory_quantity_guard` rechaza el UPDATE directo y el panel usa `adjust_stock` |
| H39a | i18n-a11y-perf-18 | `lang="es"` intermedio en el panel hasta traducirlo |
| G01 | rutas-errores-10, -13 (pruebas-9 ya hecho en H06c) | `?next=` también para enlaces profundos del panel; distinguir error de «sin rol»; la e2e del cliente ya existe (`cuenta.spec.ts`) y G01 la adapta al login único; quitar el alias del correo del admin del bundle |
| G03 | clean-code-12 | Helper `isAdmin` / `my_permissions` único |

### Bloque 3 · Configuración, cuentas y traducción (~10 sesiones)

*Prueba del dueño (P6):*
- Cambiar el teléfono en Configuración y verlo en el footer.
- Si la v1.1 ya se publicó: aceptarla con una cuenta de prueba, que luego se borra, y recibir su correo de confirmación por el SMTP propio. Si no, esta prueba pasa al bloque 5 (H14).
- Ver la última ejecución del job de conservación.
- Entrar al panel con el código del celular.
- Traducir un plato con un clic.

#### H07 · Configuración: estructura, Negocio, Pagos y Datos (R6, P4, `show_holder_id`)

- **Qué es:** una sección «Configuración» en el panel, con un subpanel por módulo. Los datos del negocio dejan de estar fijos en el código.
- **Qué se hace:**
  - **`/admin/configuracion`**, con estos subpaneles:
    - Negocio, Pagos y Datos y retención (se hacen en esta fase);
    - Operación (H11: la ventana y el percentil de la sugerencia de preparación, para que no queden como números fijos), Seguridad (H09), Idiomas (H10), Módulos (H14), Marketing (H16 y H21), Envíos (H17) y Facturación (H25).
    - Los que dependen de una fase futura dicen «Se activa en Hxx».
  - **Negocio:**
    - razón social, RUC, nombre comercial y una dirección única;
    - teléfonos, WhatsApp y redes;
    - correo de privacidad y año de apertura;
    - horarios por día y coordenadas del local.
    - Reemplaza los `null` de `lib/legal.ts` (P4).
  - **Pagos:** `payment_settings` se puede editar desde el panel, incluido `show_holder_id` (DR11). Hoy solo se cambia desde el SQL Editor.
  - **Datos y retención:** los plazos viven en SQL y el navegador deja de mandarlos (`DataRetentionPanel.tsx:87-89`).
  - **Web pública:** el Footer, `LegalDocument`, el Hero y el JSON-LD leen de la base. `lib/legal.ts` queda solo como respaldo.
  - **Política v1.1** (regla 8), después de la revisión LOPDP que ya está pendiente (P4):
    - nombra a los destinatarios nuevos que solo prestan un servicio: Sentry (si DR8 = sí), el proveedor de correo de DR25, OpenFreeMap y Photon (mosaicos y buscador del mapa) y los motorizados, que reciben la dirección de entrega;
    - describe los datos nuevos del mapa (coordenadas redondeadas, 90 días y después solo el sector), cuya base legal es cumplir el pedido;
    - cambia la región («servidores en Canadá») si DR10 la cambia;
    - sube `PRIVACY_VERSION` con el flujo de reaceptación que ya existe.
  - **Si DR12 = sí:** se crea la tabla `tenants` con una fila, que nace con RLS (anon no tiene acceso directo y solo el admin escribe), y una función `current_tenant_id()` que la devuelve: STABLE, con `search_path` fijo y con grant a `anon` y `authenticated`, porque la evalúan los DEFAULT y las policies (regla 2). Desde aquí, toda tabla nueva nace con `tenant_id default current_tenant_id()` y con policies que ya incluyen `tenant_id = current_tenant_id()` (regla 13).
- **Cómo (mini):**
  - **Migración `…_configuracion_del_negocio.sql`:**
    - `business_profile` (una sola fila) y `business_hours`, con RLS de escritura solo para el admin;
    - el RUC se valida con `is_valid_billing_id(p)` y exigiendo 13 dígitos (fase4:124-163), que acepta el RUC de persona natural (cédula más 001, módulo 10), el de sociedades y el público;
    - la fila actual del negocio se inserta en la propia migración (`insert … on conflict do nothing`), solo con los datos que ya son públicos en `lib/legal.ts`; la razón social y el RUC se cargan después desde el panel. No va en `seed.sql`, porque la semilla no llega a producción con `supabase db push` (se aplicó a mano una vez, según `supabase/README.md`).
  - **Funciones:**
    - `get_public_business_profile()`, con grant a `anon` y una lista blanca de campos públicos (mismo patrón que `get_payment_settings`);
    - `update_business_profile(jsonb)` y `update_payment_settings(jsonb)`, solo para el admin, que devuelven `{ok,error,message}`;
    - `set_app_setting` pasa a validar cada clave con `validate_app_setting`.
  - La fila solo se lee a través de esas funciones.
  - **Navegación:** `ConfigNav.tsx` sigue el patrón de `FinanzasNav.tsx:7-11`, y se agrega una entrada al arreglo `items` de `Sidebar.tsx`.
  - **Lectura pública:**
    - con `unstable_cache` y una etiqueta que se invalida al guardar;
    - el Hero, que es un componente de cliente, recibe los datos por props.
  - **`lib/legal.ts`:** `BUSINESS` se queda como respaldo hasta comprobar en producción que la RPC responde, y se quita en H31b (regla 3: lo que se quita va después). Al final, `lib/legal.ts` queda solo con `PRIVACY_VERSION` y `whatsappHref` (que H17 mueve a `lib/whatsapp.ts`).
  - **v1.1:** los textos van en `messages/es.json` y `en.json`; las secciones que cambian se marcan para la persona experta.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H04. Conviene hacerla después de H02, porque el JSON-LD cambia de fuente. DR10 (región) se decide antes. Para publicar la v1.1 hace falta la revisión LOPDP (P4).
- **Toca producción:** migración que solo agrega tablas, funciones y la fila del negocio (orden seguro, regla 4); deploy y tipos. Mientras la RPC no exista o falle, la web usa el respaldo `BUSINESS`. La v1.1 se publica con permiso, cuando llega la revisión, y en ese momento se enciende el SMTP propio de Supabase Auth (H04), probado con un registro de prueba que luego se borra.
- **Aporta el dueño:** los datos del negocio (P4), las decisiones DR11 y DR12, y el visto bueno de la persona experta a la v1.1.
- **Terminado cuando:**
  - `verify:schema` comprueba que anon solo lee los campos públicos y no puede escribir, y que un usuario autenticado que no es admin tampoco.
  - Los valores inválidos devuelven `{ok:false}`.
  - Una e2e confirma que, si el admin cambia el teléfono, el footer lo muestra.
  - Los textos de la v1.1 están listos y enviados a la persona experta. Si la revisión ya volvió, la v1.1 está publicada, un cliente de prueba la acepta y el panel Datos personales cuenta las aceptaciones; si no, la publicación pasa a H14 y H07 se cierra igual.
  - Si DR12 = sí, `verify:schema` comprueba que anon no lee `tenants` y que sí puede ejecutar `current_tenant_id()`.
  - Pasan `i18n:check`, check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Exponer de más por la RPC pública.
  - Dos fuentes de datos (el respaldo queda documentado).
- **Hecho (2026-10-10, rama `fase/h07-configuracion`):** migración `20261010190000` (`tenants` + `current_tenant_id()`, `business_profile`, `business_hours`, `get_public_business_profile()`, `update_business_profile(jsonb)`, `update_payment_settings(jsonb)`, `validate_app_setting` dentro de `set_app_setting`, plazos en `app_settings` y `anonymize_old_orders` que los lee sin argumentos). Las tablas no se escriben por REST (solo por las RPC), así ningún CHECK llama a funciones revocadas. `/admin/configuracion` con Negocio (identidad, contacto, redes, coordenadas y horario por día con «confirmo para Google»), Pagos (DR11) y Datos y retención; los otros siete subpaneles dicen «Se activa en Hxx» y un segmento desconocido va a la 404 del panel. La web lee por `getBusiness()` (fetch con etiqueta `business`, 5 min, respaldo `lib/legal.ts`) y el panel la refresca con la acción de servidor `revalidateBusiness()` tras guardar; Footer, páginas legales, JSON-LD (con `geo` y horario solo si está confirmado), Hero y metadata ya salen de la base. `verify:schema` §7e y matriz §4b; `business-pure.test.ts`; e2e `configuracion.spec.ts`. **Queda para H14:** la política v1.1 (necesita la revisión LOPDP, P4) y el SMTP propio; **para H31b:** retirar `BUSINESS` de `lib/legal.ts`. DR10: la región se queda (`ca-central-1`); mudarse solo si la base fuera el cuello de botella.

  - Los textos legales que citan datos del negocio deben seguir siendo veraces.
  - Que la revisión LOPDP tarde. La v1.1 no se publica sin ella; si no llega a tiempo, se publica a más tardar en H14, antes de encender el mapa (H15).

#### H08 · Tareas automáticas con pg_cron (P1, P4)

- **Qué es:** que la conservación de datos («Aplicar ahora») se ejecute sola cada mes, y dejar la base lista para los jobs de las fases siguientes.
- **Qué se hace:**
  - Un job mensual de conservación.
  - La última ejecución se ve en Configuración → Datos y retención.
  - El botón «Aplicar ahora» sigue existiendo.
  - **Por qué no basta con programar `anonymize_old_orders`:** esa función devuelve `forbidden` si `is_admin()` es falso, e `is_admin()` depende de `auth.uid()`. Bajo pg_cron no hay sesión, así que el job fallaría todos los meses sin que nadie se entere.
  - **Archivos de Storage:** los comprobantes de `receipt_cleanup_queue` no se pueden borrar desde SQL. El job solo los pone en la cola y los marca. En H08 el borrado lo sigue haciendo el botón del panel que ya existe (`DataRetentionPanel.tsx`), con su e2e. La Edge Function programada con `service_role` llega en H26, cuando la CI habilite `edge-runtime` y se pueda probar.
- **Cómo (mini):**
  - **Migración:**
    - `create extension if not exists pg_cron`;
    - función interna `run_scheduled_retention()`: `SECURITY DEFINER`, `search_path` fijo, **sin** `is_admin()`, con los plazos de `app_settings`, revocada a `public`, `anon` y `authenticated`;
    - `anonymize_old_orders` (la RPC del admin) sigue exigiendo `is_admin()` y, por dentro, llama a `run_scheduled_retention()`: la lógica vive en un solo lugar;
    - tabla `retention_runs` (inicio, fin, resultado, filas tocadas, archivos puestos en cola y error), con RLS de lectura solo para el admin; la escriben las dos vías;
    - `cron.schedule` idempotente: antes de programar, se desprograma por nombre.
  - **Panel:** una RPC de admin lee `retention_runs` para mostrar la última ejecución y los archivos que esperan borrado.
  - **Jobs de fases posteriores:** cada una agrega el suyo de la misma forma:
    - coordenadas en H15a;
    - vista por zonas en H20;
    - IA en H23;
    - SRI en H26;
    - vistas materializadas de finanzas en H35.
  - **Documentos:** se actualizan `docs/09` (D20), la sección «Conservación de datos personales» de `docs/02`, la fila de conservación de la Fase 4 en `docs/12` y `supabase/README.md`, y se regeneran los tipos.
- **Depende de:** H07.
- **Toca producción:** migración (extensión, función, tabla y job), con respaldo antes porque anonimiza pedidos (orden seguro, regla 4); deploy.
- **Aporta el dueño:** responder DR13. Hasta que salga esta fase, sigue usando «Aplicar ahora» cada mes.
- **Terminado cuando:**
  - Se confirmó que el Supabase local de la CI trae `pg_cron`.
  - `verify:schema` ejecuta `run_scheduled_retention()` como `postgres` con fechas simuladas: anonimiza solo lo vencido, deja una fila en `retention_runs` y pone en la cola los comprobantes.
  - `verify:schema` comprueba que anon y authenticated no pueden ejecutar la función interna, y que `anonymize_old_orders` sigue devolviendo `forbidden` sin admin.
  - El job existe una sola vez aunque la migración corra dos veces.
  - El panel muestra la última ejecución en verde.
  - Una e2e del botón del panel borra un comprobante de prueba de la cola.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Un job mal programado anonimizaría antes de tiempo. Se mitiga con los mismos plazos legales y pruebas con fechas simuladas.
  - `pg_cron` trabaja en UTC.
  - Un fallo silencioso. Se mitiga mostrando el estado en el panel.
- **Hecho (2026-10-10, rama `fase/h08-conservacion-programada`):** migración `20261010200000` (`create extension pg_cron`; `retention_runs` con RLS de solo lectura para el admin; `run_scheduled_retention(source, days, years)` SECURITY DEFINER sin `is_admin()` y revocada a todos; `anonymize_old_orders` conserva la exigencia de admin y delega; `get_retention_status()`; `cron.schedule('retention-monthly', '0 8 1 * *')` reprogramado por nombre). El Supabase local de la CI trae pg_cron 1.6 preinstalado (comprobado). La CI corre el job como `postgres` antes de la suite y `verify:schema` comprueba la fila `cron` en verde, la fila `manual` con sus conteos, que `run_scheduled_retention` está negada a anon, cliente y admin por la API, que `anonymize_old_orders` sigue en `forbidden` sin admin y que `get_retention_status` devuelve el job con su programación. Configuración → Datos muestra la última corrida (verde o roja), la cola y si el job existe; `retencion.spec.ts` sube un comprobante huérfano, lo encola y el botón del panel lo borra del bucket. Lo de «fechas simuladas» lo cubre §7b con pedidos de 10, 100 días y 8 años.


#### H09 · MFA del admin (P2)

- **Qué es:** un segundo factor (un código del celular) para entrar al panel, antes de juntar más datos personales y de emitir facturas.
- **Qué se hace:**
  - El admin registra su celular (TOTP) en Configuración → Seguridad.
  - El login del panel pide el código.
  - `is_admin()` exige `aal2`, detrás del interruptor `admin_mfa_required`.
  - G03 amplía la exigencia a todo el personal del panel (R21, interruptor `staff_mfa_required`), con el mismo registro y la misma recuperación.
  - El procedimiento de recuperación queda documentado.
- **Cómo (mini):**
  - **Registro y desafío:** `supabase.auth.mfa.enroll`, `challenge` y `verify`.
  - **Permisos:** una migración hace que `is_admin()` lea `auth.jwt()->>'aal'` solo si el interruptor está encendido. Se enciende cuando todos los admins tienen su factor.
  - **Sesión sin código:** si está en `aal1`, el layout del panel muestra la pantalla del código.
  - **Pruebas:** la e2e genera el código con un secreto de prueba.
  - **Documentos:** `docs/02`, `docs/06` y `supabase/README.md` en el mismo commit, y tipos regenerados; el procedimiento de recuperación queda en `docs/08`.
- **Depende de:** H04 (e2e del panel) y H07 (subpanel Seguridad).
- **Toca producción:** migración en la función central de permisos (riesgo alto: el dueño podría quedar fuera), con el interruptor apagado (orden seguro, regla 4), y deploy.
- **Aporta el dueño:**
  - responder DR14;
  - instalar una app autenticadora;
  - tener un segundo admin o acceso al SQL Editor para emergencias.
- **Terminado cuando:**
  - `verify:schema` usa JWT simulados: con el interruptor encendido y `aal1` se niega todo (RLS y RPC); con `aal2` todo funciona.
  - El dueño confirma que puede entrar.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** dejar al dueño fuera del panel. Por eso el interruptor y la recuperación se preparan antes de encenderlo.
- **Hecho (2026-10-10, rama `fase/h09-mfa-admin`):** migración `20261010210000` (`admin_mfa_required` en `app_settings`, validada como booleano; `is_admin()` exige `aal2` solo con el interruptor encendido). `MfaEnrollCard` en Configuración → Seguridad (registrar con QR o clave a mano, confirmar con el código, quitar; el interruptor solo se enciende con una app verificada y no se puede quitar la app con la exigencia encendida). `MfaChallenge` en el layout del panel cuando la sesión está en `aal1` y hay app registrada. `supabase/config.toml` habilita TOTP en local y la CI exporta el secreto JWT: `verify:schema` §7f firma sesiones `aal1`/`aal2` y comprueba que con la exigencia encendida `aal1` no es admin (RLS vacía, RPC `forbidden`, también la sesión real del admin) y `aal2` sí, y la apaga al terminar aunque falle. `mfa.spec.ts` registra una app real con un código TOTP calculado en la prueba, enciende la exigencia, entra en otra sesión con contraseña y código, y deja todo como estaba. Recuperación escrita en `docs/08`. **Pendiente del dueño:** registrar su app y encender la exigencia (la migración nace apagada; en producción hay que confirmar que TOTP está habilitado en Authentication → Multi-Factor).

#### H10 · Traducción automática y gratuita (R5)

- **Qué es:** traducir la web y la carta a cualquier idioma con modelos de código abierto. Sin IA de pago y sin escribir cada descripción a mano.
- **Qué se hace:**
  - **Dónde corre el modelo:** solo en el navegador del admin (un Web Worker del panel) o en un script de Node en su computadora. **Nunca** en el navegador del visitante ni en las funciones de Vercel, que tienen un límite de 250 MB.
  - **`npm run i18n:add <código>`:** registra el idioma en `LOCALES`, `LOCALE_NAMES`, `INTL_LOCALES` y el mapa de `og:locale`, y crea `messages/<código>.json` ya traducido.
  - **`npm run i18n:sync`:** traduce solo las claves nuevas de `es.json`.
  - **Botones en el panel:**
    - «Traducir» en el editor de cada plato, como un componente aparte que se monta en `MenuItemForm` sin hacerlo crecer (el formulario se parte en H28);
    - «Traducir lo pendiente» en Configuración → Idiomas, con barra de progreso.
    - El admin revisa antes de guardar.
  - **Qué se traduce:** las 529 claves de `messages/es.json` (incluidos los textos legales), los platos, las categorías y las etiquetas de las variantes (Normal, Doble, Triple), que pasan a claves traducibles.
  - **Textos legales:** los traducidos llevan el aviso «traducción automática; prevalece el español».
  - **Chino y japonés:** fuentes Noto Sans SC y Noto Sans JP con `next/font` y `preload: false` (hoy solo se carga el subset latino), y la etiqueta `zh-Hans`, para no reducir `zh-TW` a `zh`.
  - **Carga inicial:** se traducen los 59 platos. Si DR4 = por partes, también las claves `admin.*`.
  - **Lo que hay que decir con honestidad:** un idioma nuevo para la web es un comando (`npm run i18n:add xx`), un commit y un deploy. Los textos de los platos se traducen desde el panel, sin deploy.
- **Cómo (mini):**
  - **Motor:** `lib/translate/`, con un adaptador `translate(texts, from, to)` que protege los marcadores `{x}`, los plurales ICU y las `<etiquetas>`.
    - Usa `@huggingface/transformers`: en Node para los scripts (como devDependency) y en un Web Worker del panel (`translate.worker.ts`).
    - Es una pieza separada de `lib/ai/`.
  - **Modelos:**
    - **Opus-MT donde existe el par:** es→en, es→de, es→fr, es→it y es→ru están verificados en Hugging Face como `Xenova/opus-mt-es-*` (unos 107 MB cuantizado por par). Corren en el navegador del admin.
    - **Pivote para el chino:** es→en→zh, con Opus en-zh, también en el navegador.
    - **M2M100-418M** (licencia MIT, unos 600 MB cuantizado): solo en el script local, para los idiomas sin un buen par Opus (por ejemplo el japonés, cuyo Opus en-jap es débil). El script inicia sesión como admin y guarda por el mismo `update` del panel; nunca usa la clave `service_role`. Como H09 ya salió, con `admin_mfa_required` encendido una sesión solo con contraseña queda en `aal1` y la RLS rechazaría el `update`. Por eso el script pide el código TOTP del admin en la terminal y completa `supabase.auth.mfa.challenge` y `verify` para subir a `aal2`. El secreto TOTP nunca se guarda en el script ni en `.env.local`.
    - **NLLB queda descartado:** su licencia no permite uso comercial.
    - Se revisa la licencia de cada modelo (Apache-2.0 o CC-BY-4.0) y se les da crédito en `AI-USAGE.md`.
  - **Agregar idiomas sin trabajo a mano:**
    - `LOCALE_NAMES` sale de `Intl.DisplayNames`;
    - `verificar-i18n.mjs` exige que `LOCALES` coincida con los archivos de `messages/`;
    - las pruebas de `tests/unit/i18n.test.ts` que suponen que solo existen `es` y `en` (la de las mismas claves y la de `missingTranslations`) pasan a recorrer `LOCALES`.
  - **Guardado:** se usa el `update` actual de la carta, con RLS y el check `is_translations`. No hay esquema nuevo. El lote usa `missingTranslations` (`lib/menu-i18n.ts:50-57`).
  - **CSP:** en `lib/csp.ts` (creado en H06). El panel (`/admin/:path*`) pasa a tener su propia política:
    - `'wasm-unsafe-eval'`;
    - `connect-src` hacia Hugging Face y su CDN (los dominios exactos se confirman con DevTools);
    - `worker-src 'self' blob:`;
    - el runtime de ONNX se copia a `public/ort/`.
    - La CSP pública no cambia.
    - Ojo: en `npm run dev` funciona gracias a `'unsafe-eval'` y fallaría en Vercel.
  - **Documentos:** se reescribe `docs/20`.
- **Depende de:** H03 (el menú admite N idiomas) y H07 (subpanel Idiomas). Conviene después de H06.
- **Toca producción:**
  - Sin migración.
  - Deploy con la CSP nueva del panel.
  - Traducir platos desde el panel es uso normal y lo hace el dueño.
  - El script local con M2M100 escribe en producción solo con permiso explícito, como cualquier otra prueba.
- **Aporta el dueño:** responder DR15; 10 minutos para revisar los nombres propios de los platos («Oveja Negra»).
- **Terminado cuando:**
  - Hay pruebas unitarias de la protección de marcadores.
  - Una prueba unitaria del script local, con el cliente de Supabase simulado, comprueba que pide el código, sube a `aal2` antes de guardar y no escribe nada si la sesión sigue en `aal1`.
  - `i18n:add xx`, en una rama, genera un archivo que pasa `i18n:check`.
  - Una e2e en `/admin/menu` funciona con el modelo simulado.
  - Una e2e confirma que la CSP pública no cambió y que el JavaScript de la web pública no incluye el modelo.
  - Una página en chino muestra los glifos con Noto Sans SC.
  - `AI-USAGE.md` da crédito a cada modelo usado, con su licencia.
  - Se probó a mano con el modelo real en un navegador limpio.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Hecho (2026-10-10, rama `fase/h10-traduccion`), con estas diferencias respecto al plan:**
  - Idiomas: `fr`, `it`, `de`, `pt`, `zh` (más `es` y `en`). **Sin japonés:** M2M100-418M y mBART-50 repiten la oración y cambian de idioma en transformers.js 4.3 (probado en q8 y fp32, con y sin opciones de generación), `opus-mt-en-jap` está entrenado con la Biblia y la conversión de terceros de `opus-tatoeba-en-ja` degenera. Entra cuando haya un modelo abierto usable; el motor ya admite rutas nuevas.
  - **Portugués en el navegador**, no con M2M100: pivote es→en→pt con `opus-mt-en-ROMANCE`; el tokenizador de transformers.js parte la ficha `>>pt_BR<<`, así que el motor la antepone a mano (`translateWithLangToken`). **Alemán también por pivote** (es→en→de): el par es→de directo degeneró en 122 de 784 claves.
  - Marcadores: las fichas son `[0]`, `[1]`… (seis formatos probados; `{0}` y símbolos raros rompen o disparan repeticiones). A los Opus no se les pasa ninguna opción de generación: cualquiera (`max_new_tokens`, `no_repeat_ngram_size`) hace que ignoren el fin de oración. Un texto por llamada: en lote con relleno los cortos degeneran. Se parte en oraciones, se recorta el remate de puntos, se rechaza la traducción que pierde un marcador o deja una etiqueta vacía y un detector (`looksGarbled`) manda a revisar repeticiones y textos tres veces más largos.
  - `npm run i18n:add` **no edita código**: el idioma se agrega a `LOCALES`, `LOCALE_NAMES` y `LOCALE_TAGS` a mano (una línea cada uno) y `i18n:check` exige que coincidan con `messages/`. Lo automático queda en `messages/pendientes/<idioma>.json` con su motivo.
  - **Sin fuentes Noto:** el navegador cae a la fuente CJK del sistema; `lang="zh-Hans"` elige los glifos.
  - Script local `i18n:carta`: entra con correo y contraseña, pide el código TOTP si hay app registrada y no escribe nada si `is_admin()` responde falso (prueba unitaria con dobles). Sirve para cualquier idioma desde la terminal.
  - Pruebas: unitarias de marcadores, oraciones, rutas, lote de la carta y script; `csp.test.ts` (panel con WASM y Hugging Face, pública idéntica); e2e `idiomas.spec.ts` (siete idiomas en la bolita, francés en la portada, aviso legal, cabeceras reales, Configuración → Idiomas). El modelo real no se descarga en la CI; se probó en Node con los seis pares.
  - Los textos de los 59 platos no se traducen aquí: los traduce el dueño desde Configuración → Idiomas (uso normal) cuando revise los nombres.
- **Riesgos:**
  - Calidad baja en chino y en los nombres propios; por eso hay revisión humana.
  - La primera vez el navegador del admin descarga unos 107 MB por par Opus; después queda en su caché. M2M100 (unos 600 MB) solo se descarga en el script local.
  - WASM con un solo hilo es lento; se usa WebGPU si el navegador lo tiene.
  - Un idioma nuevo para la web sigue necesitando un comando, un commit y un deploy.

### Bloque 3b · Gerencia básica: bitácora, login único, sucursales, permisos, personal y caja (~13 sesiones)

> Pedidos R18–R23, R30, R31 y R33 (`docs/25`). Va antes de Marketing, del lote LOPDP y del SRI porque cambia tres cosas que esas fases usan: quién puede hacer qué con los pedidos (H13b, H17), de qué sucursal es cada venta (H11, H20) y de dónde salen el establecimiento y el punto de emisión de cada factura (H25).
>
> Numeración propia, **G01–G15**, para no mover las H (regla 18).
>
> El Ojo del Amo tiene hoy una sola sucursal y lo atiende la familia, sin empleados. Todo tiene que funcionar igual con una sucursal y sin personal, y lo que el negocio no use queda apagado con su interruptor (H14, R31).

*Prueba del dueño (P6):*
- Entrar por la misma pantalla como cliente (se queda en la web) y como admin (va al panel).
- Crear un empleado de prueba, entrar con su contraseña temporal, cambiarla y registrar el código del celular.
- Con ese empleado: ver los pedidos sin poder crear ni cobrar. Darle un permiso temporal de caja y comprobar que ahora sí puede, y que al vencer deja de poder.
- Ver en la bitácora lo que hizo, darlo de baja y borrar los datos de prueba.
- Ver la sucursal y su caja; abrir y cerrar un turno con conteo ciego (si se enciende `module_caja`).

#### G01 · Bitácora y login único (R18; cierra DR6 y DR7)

- **Qué es:** una sola pantalla para entrar. El cliente se queda en la web y el personal va al panel. Además, la bitácora donde quedan las acciones sensibles, que usan todas las fases G.
- **Qué se hace:**
  - **Login único en `/login`:**
    - después de entrar, una ruta del servidor lee la sesión y el rol en la base y decide el destino: el personal va a `/admin` y el cliente vuelve a donde estaba (`next`, con `safeInternalPath`);
    - el navegador nunca decide el destino con un dato que pueda falsificar;
    - `/admin/login` pasa a redirigir a `/login?next=/admin`.
  - **Pie de página sin «Acceso administración»** (DR6).
  - **Tema del celular (DR7, aprobado por el dueño):** si la persona no eligió tema, la web sigue el modo claro u oscuro del sistema; el botón sol/luna manda después.
  - **Bitácora `audit_log`:**
    - solo se agregan filas, por una función interna `SECURITY DEFINER` (`log_audit`); no hay policies de UPDATE ni DELETE, ni siquiera para el admin;
    - guarda quién (`auth.uid()`), cuándo (hora del servidor), qué acción y sobre qué registro, con identificadores y no con contenidos (nunca contraseñas ni datos de salud);
    - las entradas y salidas ya las registra Supabase Auth (`auth.audit_log_entries`); la bitácora propia registra las acciones del negocio;
    - desde ya registra los cambios de rol, las descargas del panel Datos personales y las anonimizaciones manuales, y cada fase G suma las suyas.
  - **Gerencia → Bitácora:** lectura con filtros por persona, acción y fecha; al principio solo el admin, y desde G03 quien tenga `audit.view`.
  - **Plazo:** 5 años (diseño propio: ninguna norma fija un plazo para bitácoras, `docs/25` §5.1). Entra en el job de conservación de H08.
- **Cómo (mini):**
  - **Migración `…_bitacora.sql`:**
    - tabla con RLS y `tenant_id` por defecto (regla 13), índice `(tenant_id, created_at desc)`;
    - `log_audit(action, target_type, target_id, detail jsonb)` es interna: revocada a `public`, `anon` y `authenticated`, y la llaman las RPC;
    - `audit_log_list(filtros)` es una RPC de lectura con el permiso dentro.
  - **Login:** `app/ingreso/route.ts` redirige según el rol; la página `/login` actual solo cambia su destino después de entrar.
  - **Tema:** el script en línea de `app/layout.tsx` usa `matchMedia('(prefers-color-scheme: dark)')` cuando no hay tema guardado.
  - **Documentos:** `docs/02`, `docs/06` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H04. El plazo de la bitácora se suma al job de H08.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4) y deploy. El login se prueba con una cuenta de cliente de prueba que después se borra.
- **Aporta el dueño:** probar en su celular y en su PC.
- **Terminado cuando:**
  - Una e2e confirma que el cliente se queda en la web, que el admin llega al panel y que `/admin/login` lleva a `/login`.
  - Otra e2e, con `colorScheme: 'dark'` y sin tema guardado, ve la web en oscuro.
  - `verify:schema` comprueba que nadie actualiza ni borra filas de `audit_log`, que anon y un cliente no la leen y que `log_audit` no se puede llamar por la API.
  - Pasan `i18n:check`, check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** que el admin quede sin entrada si la redirección falla. Por eso `/admin/login` sigue existiendo como redirección y el layout del panel sigue comprobando el rol en el servidor.
- **Hecho (2026-10-12, rama `fase/g01-bitacora-login`):** migración `20261012120000` (`audit_log` solo agregar con trigger, `log_audit` interna, `audit_log_list` del admin, triggers de rol, módulos, `app_settings`, ficha, datos bancarios y anonimización manual, job `audit-log-monthly` de 5 años); Gerencia → Bitácora con filtros; login único con `/ingreso` (página del servidor que redirige por rol) y `lib/login-pure.ts`; `/admin/login` redirige; pie sin «Acceso administración» (DR6 cerrada); tema del sistema (DR7 cerrada). Pruebas: `verify:schema` §8j, unitarias y `login-unico.spec.ts`. Diferencia con el plan: el panel Datos personales no descarga nada hoy, así que no hay descargas que registrar; en su lugar se registran los cambios de configuración y de datos bancarios.

#### G02 · Sucursales y cajas (R23)

- **Qué es:** el árbol de la cadena (país, ciudad, zona…) con sus sucursales y cajas, y cada venta marcada con su sucursal.
- **Qué se hace:**
  - **Dos ejes separados** (`docs/25` §6.1):
    - el árbol de la cadena lo arma el dueño como quiera (cadena → país → ciudad → sucursal);
    - la estructura fiscal la fija el SRI (RUC → establecimiento → punto de emisión);
    - se unen en la sucursal (un establecimiento) y en la caja (un punto de emisión).
  - **`legal_entities`:** cada RUC; una cadena puede tener varios (otra sociedad, un franquiciado, otro país). La razón social y el RUC que carga H07 viven aquí, junto con `keeps_books` (obligado a llevar contabilidad), que decide qué se declara.
  - **`org_unit_kinds` y `org_units`:** los niveles del árbol son un catálogo editable con «crear nueva opción» (R30); el árbol usa `ltree` y no admite ciclos.
  - **`branches`:** la sucursal, con su entidad legal, dirección, ciudad, zona horaria y estado (`planned`, `active`, `temporarily_closed`, `closed`). Se cierra, nunca se borra: su historial de ventas se conserva.
  - **`cash_registers`:** las cajas de cada sucursal, más una caja «web».
  - **El Ojo del Amo** queda con una sucursal y una caja, creadas en la propia migración.
  - **Pedidos:** `orders.branch_id` y `orders.channel` (`dine_in`, `takeaway`, `web`, `delivery`). Los pedidos viejos se rellenan con la única sucursal, y `create_order` pone la sucursal en el servidor: la del panel desde donde se crea, o la sucursal web por defecto.
  - **Con más de una sucursal**, la web tendrá que elegir cuál atiende cada pedido; se resuelve con el sector de entrega de H15b y H17, o cuando un negocio encienda su segunda sucursal.
  - **Permisos de funcionamiento por sucursal** (LUAE, registro turístico y los que el negocio cree) con fecha de vencimiento y aviso. La patente va por entidad legal y cantón, no por local (`docs/25` §5.2).
  - **Interruptor `module_sucursales`:** apagado, el negocio tiene una sola sucursal y el árbol no se muestra.
- **Cómo (mini):**
  - Leer completos `docs/03` y `docs/02` antes de tocar `orders` y `create_order`.
  - **Migración `…_sucursales_y_cajas.sql`** (expand): tablas con RLS y `tenant_id` (regla 13), trigger que impide ciclos y mantiene `path`, índice GiST en `path`; `orders.branch_id` nullable y relleno en la misma migración.
  - El `not null` de `orders.branch_id` va en una migración posterior, después del deploy (contract, regla 3).
  - Las tablas del SRI (`sri_establishments` y `sri_emission_points`) no se crean aquí: H25 las cuelga de `branches` y `cash_registers`, una a una.
  - **Documentos:** `docs/02`, `docs/03` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H07 (`tenants` y datos del negocio) y H04.
- **Toca producción:** migración que agrega y rellena `orders.branch_id`. Toca pedidos, así que va con respaldo (orden seguro, regla 4); el `not null` va después del deploy.
- **Aporta el dueño:** el nombre de la sucursal y de la caja, y las respuestas del contador sobre establecimientos (`docs/25` §8).
- **Terminado cuando:**
  - `verify:schema` comprueba que todos los pedidos tienen sucursal, que el árbol no admite ciclos y que anon y un cliente no leen las tablas nuevas.
  - Una e2e muestra Gerencia → Sucursales con el árbol, y Finanzas sigue cuadrando igual que antes.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** tocar `orders`, la tabla más importante, y rellenarla mal. Se mitiga con el respaldo, el relleno en la misma transacción y las e2e de pedidos de H04.
- **Hecho (2026-10-12, rama `fase/g02-sucursales`):** migración `20261012140000` (`legal_entities` sincronizada con `business_profile`, `org_unit_kinds` y `org_units` con `ltree` sin ciclos, `branches` que se cierran y no se borran, `cash_registers` con una web por sucursal, `branch_permits`, RPC del admin con bitácora `branch.*`, `orders.branch_id` y `orders.channel` puestos por `create_order` y rellenados, módulos del bloque 3b apagados); Gerencia → Sucursales. Pruebas: `verify:schema` §8k, unitarias y `sucursales.spec.ts`. Falta el `NOT NULL` de `orders.branch_id` (contract, después del deploy).
- **G02b · Cajas y árbol (2026-10-14, rama `fase/g02b-cajas-y-arbol`):** pedido del dueño al probar Sucursales (13 y 14 de octubre): borrar una caja mal creada, que la bitácora diga cuál, armar el árbol de la cadena sin tanta vuelta y que el panel pregunte antes de borrar; absorbe el pedido «confirmaciones» del 14-oct. Migración `20261014030000` (siete funciones, sin DDL): `delete_cash_register` (solo una caja que nunca se usó: sin turnos, sin punto de emisión del SRI, sin asientos; nunca la web ni la única caja activa de una sucursal abierta, que desde aquí tampoco se desactiva), `move_org_unit` y `move_branch` (solo mueven; el destino actual no escribe ni registra), y `save_cash_register`, `save_org_unit`, `delete_org_unit` (un nivel que es alcance de roles del personal no se borra) y `save_branch` con la misma lógica de G02 y la bitácora con nombres (`AuditDetail` sobre `auditDetailParts` en Gerencia → Bitácora). Lo que cambió respecto del plan original: el árbol no es una lista con selects sino **bloques** con solo el nombre que se mueven arrastrando con el ratón o con «Mover» y un toque en el destino (sin librería ni `role="tree"`; `orgForest` y `canMoveUnit` en `lib/branches-pure.ts` solo bloquean a la vista, la base decide), con **RPC de solo mover** en vez de reusar `save_org_unit`; crear y editar niveles y sucursales van en **ventanas emergentes** sobre `Dialog` (`OrgUnitDialog`, `BranchCreateDialog`); las **cajas tienen ventana** (`RegisterDialog`: nombre, activar o desactivar, borrar) en vez de alternar al tocar el chip; y la **confirmación es un solo cuadro para todo el panel** (`useConfirm` + `ConfirmProvider`, regla F2 de `docs/00` ✅): los 31 `confirm` del navegador pasan por él, 17 acciones que no preguntaban ahora preguntan y las e2e lo aceptan con `acceptConfirms`. Los hermanos del árbol siguen por nombre (ordenarlos a mano exigiría `sort_order`; solo si el dueño lo pide). Pruebas: `verificar-cajas-y-arbol.sql` §1–§5, `verify:schema` §8k ampliada, unitarias `confirmaciones`, `bitacora` y `sucursales`, e2e `sucursales.spec.ts` ampliada y `sucursales-arbol.spec.ts` nueva. Hecho en la rama y probado en local (`npm run check`, `verify:schema` 1938/1938, el SQL); las e2e corren en la CI; todavía no en producción.

#### G03 · Roles y permisos en Postgres (R20, R21, R30)

- **Qué es:** cada persona del panel tiene un rol, y la base de datos decide qué puede ver y hacer. Lo que no puede, no lo ve; y si lo intenta por la API, la base se lo niega.
- **Qué se hace:**
  - **Roles de sistema:** dueño o admin, RRHH, contabilidad, encargado de caja y empleado. Cada negocio puede crear roles propios con «crear nueva opción» (R30), armados como una lista de permisos.
  - **Permisos** con claves fijas, por ejemplo `orders.view`, `orders.create`, `payments.confirm`, `inventory.manage`, `finance.view`, `staff.manage`, `staff.reset_password`, `hr.view`, `hr.sensitive`, `customers.view`, `customers.export`, `audit.view` y `settings.manage`.
  - **Lo que decidió el dueño** (`docs/25` §4b):
    - el **encargado de caja** crea los pedidos y confirma los cobros, y responde por ellos;
    - el **empleado** solo ve los pedidos;
    - si el encargado falta, el admin o RRHH le dan a otro empleado un **permiso temporal de caja** en esa sucursal, con inicio, fin y motivo. Vence solo y queda en la bitácora quién lo dio.
  - **Alcance:** un rol se asigna para una sucursal o para un nodo del árbol (por ejemplo, «todas las de Quito»), y la base filtra por ese alcance.
  - **Cada pedido guarda** quién lo creó y quién confirmó el cobro.
  - **Menú del panel:** muestra solo lo permitido. Es comodidad; la seguridad está en SQL.
  - **MFA para todo el personal** (R21): con el interruptor `staff_mfa_required` encendido, ningún permiso vale sin sesión `aal2`. Amplía H09, que lo hace para el admin.
- **Cómo (mini):**
  - **Tablas:** `roles` (por negocio, `is_system`), `role_permissions`, `staff_roles` (persona, rol, sucursal o nodo, vigencia) y `temporary_grants` (persona, permiso, sucursal, `starts_at`, `ends_at`, `granted_by`, `reason`).
  - **`has_permission(key, branch_id default null)`:** `SECURITY DEFINER`, STABLE, `search_path` fijo. La usan las policies, así que conserva EXECUTE para `authenticated` (excepción de la regla 2).
  - **`is_admin()`** sigue existiendo con el mismo nombre, para no tocar de golpe las policies viejas. `profiles.role` sigue diciendo si la cuenta es de cliente o del personal, y `guard_profile` sigue impidiendo que alguien se cambie el rol.
  - **Pedidos:** la lectura de `orders`, `order_items` y `order_events` pide `orders.view` dentro del alcance; crear desde el panel pide `orders.create`, y confirmar el pago, `payments.confirm`. Leer completo `docs/03` antes.
  - **Panel:** el layout pide `my_permissions()` y arma el menú con eso.
  - **`SelectWithCreate`:** componente para las listas con «crear nueva opción» (regla 19). Nace aquí con los roles y lo reutilizan las demás fases.
  - **Documentos:** `docs/02`, `docs/03`, `docs/06` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G02 (alcance por sucursal), H09 (MFA) y H04.
- **Toca producción:** cambia las policies de pedidos (riesgo alto). Las tablas y funciones se agregan antes del deploy; el cambio de policies va después, con respaldo (orden seguro, regla 4). Rollback: volver a las policies con `is_admin()`.
- **Aporta el dueño:** confirmar la tabla de permisos por rol (qué ve contabilidad y qué ve RRHH), y responder DR34.
- **Terminado cuando:**
  - `verify:schema`, con JWT simulados de cada rol, comprueba que:
    - el empleado lee los pedidos de su sucursal y no los de otra, y no crea ni cobra;
    - el encargado de caja sí crea y cobra;
    - con un permiso temporal vigente se puede, y vencido no;
    - nadie puede darse más permisos de los que tiene;
    - con el interruptor encendido y sin `aal2`, no se puede nada.
  - Una e2e confirma que un empleado no ve Finanzas en el menú y que recibe «sin permiso» si entra por la URL.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** dejar a alguien sin acceso o, peor, darle de más. Se mitiga con pruebas por rol y por sucursal, y con el respaldo antes de cambiar las policies.
- **Hecho (2026-10-12, rama `fase/g03-permisos`):** migraciones `20261012150000` (valor `personal`) y `20261012150100` (`permissions`, `roles` con los cuatro del sistema, `role_permissions`, `staff_roles` con alcance y vigencia, `temporary_grants`, `has_permission`, `permission_branches`, `my_permissions`, escrituras con bitácora `staff.*` sin dar de más, policies de pedidos por sucursal, `orders_staff_guard`, `orders.paid_by`, `create_order` para el personal, `staff_mfa_required`); panel con menú y botones por permiso, «sin permiso» por URL, Gerencia → Roles y `SelectWithCreate`. Pruebas: `verify:schema` §8l, `roles-y-permisos.test.ts` y `roles.spec.ts`. Quedan para G04/G05 la pantalla del permiso temporal y las cuentas con contraseña temporal; DR34 sigue abierta.
- **G03b · Acceso en vivo (2026-10-14, rama `fase/pulido-acceso-en-vivo`):** pedido del dueño al probar: los módulos aparecían o desaparecían solo al recargar. Migración `20261014010000`: `panel_access_signals` (un contador por persona, solo su fila por RLS, publicada en Realtime), `bump_panel_access` y disparadores en `staff_roles`, `temporary_grants`, `role_permissions` (todas las personas del rol), `staff_members` (estado, primera contraseña) y `profiles.role`; `my_permissions` devuelve `next_change_at` (cuándo vence o empieza por reloj el próximo rol o permiso temporal). Panel: `PanelAccessWatcher` escucha la señal, vuelve a preguntar `my_permissions`, adelanta el menú (`PanelAccessProvider` con estado; el servidor siempre gana al refrescar) y, si la pantalla actual se cerró, lleva a la primera que sí abre (`routeAfterAccessChange`); respaldo al volver a la pestaña, temporizador al vencimiento y sondeo si Realtime no conecta. La seguridad no cambió: la base sigue decidiendo cada lectura. Pruebas: `verificar-acceso-en-vivo.sql`, `verify:schema` §8l, `acceso-en-vivo.test.ts` y `roles.spec.ts` (sin recargar: aparece Contabilidad al darla y vuelve a Órdenes al quitarla).
- **2.3 · Historial de órdenes (2026-10-15, rama `fase/ordenes-historial`; fila 2.3 del plan de la fase 2 del dueño):** el catálogo suma `orders.history` («Ver el historial de órdenes»), en el rol Contabilidad. Con `orders.view` y sin él, las policies de pedidos solo dejan leer lo de hoy, lo abierto y las reservas que vienen de la sucursal (`order_visible_without_history`); Panel → Órdenes muestra eso y el historial completo pasa a Gerencia → Órdenes. De paso, quien ve a los clientes (G06, `customers.view`) entra a Gerencia. La revisión de 2.3 sumó: cada fila del historial abre su pedido en Órdenes con sus acciones (`?pedido=<uuid>`), el día de Órdenes cambia a las 06:00 (`orders_day_start`), las páginas siguen por hora e id, `customers.export` solo ya no abre Clientes y `track_orders` (v1) salió de la API. Migración `20261015080000`; detalle en `docs/03` («Cambios de 2.3») y `docs/02`; pruebas en `verify:schema` §8z, `verificar-ordenes-historial.sql`, `ordenes-historial.test.ts`, `ordenes.spec.ts` y `envios.spec.ts`.

#### G04 · Cuentas del personal (R19, R21)

- **Qué es:** el admin (y RRHH, cuando exista) crea las cuentas del personal desde el panel, con sus datos. Nadie puede ver una contraseña.
- **Qué se hace:**
  - **Gerencia → Personal:** alta con nombre, cédula (validada con la misma regla de la base), correo, teléfono, rol y sucursal.
  - **Contraseña temporal** (decisión del dueño):
    - la genera el sistema y se muestra **una sola vez** a quien crea la cuenta;
    - el empleado está obligado a cambiarla en su primer ingreso (`must_change_password`);
    - después nadie puede verla: Supabase Auth la guarda con bcrypt.
  - **Restablecer:**
    - genera otra contraseña temporal, también visible una sola vez, y deja huella (quién, a quién y cuándo);
    - pueden hacerlo RRHH y el admin para los empleados, y RRHH, contabilidad y el admin para los encargados de caja;
    - el permiso (`staff.reset_password`) se comprueba en Postgres.
  - **Recuperar por correo:** todos, con el flujo que ya existe (`/recuperar-contrasena`). Necesita el SMTP propio (DR25) para que los correos lleguen.
  - **Baja el mismo día:** suspender la cuenta corta el acceso de inmediato (se bloquea en Auth y se cierran sus sesiones), y queda quién la dio de baja.
  - **Primer ingreso:** cambiar la contraseña y registrar la app autenticadora; sin eso no entra (R21).
  - **Registro de quién tiene credenciales** (`docs/25` §5.1): `staff_members` con `user_id`, `tenant_id`, nombre, cédula, correo, teléfono, estado (`active`, `suspended`, `terminated`), fechas de alta y de baja, `created_by` y `terminated_by`.
  - Todo queda en la bitácora (G01).
- **Cómo (mini):**
  - **Crear una cuenta de Auth necesita la clave secreta de Supabase**, que hoy la app no usa en ningún lado. Propuesta (DR33):
    - una Edge Function de Supabase (`staff-accounts`), con la clave en los secretos de Supabase, nunca en Vercel ni en el repo;
    - recibe el JWT de quien llama y comprueba `has_permission('staff.manage')` antes de tocar nada;
    - crea el usuario con la API de administración, guarda la fila y la bitácora, y devuelve la contraseña temporal una sola vez, sin guardarla.
  - **CI:** se habilita `edge-runtime` aquí; antes estaba previsto para H26, que lo reutiliza.
  - **`staff_members`:** con RLS; RRHH y el admin leen todo, y cada persona solo su propia fila.
  - **Documentos:** `docs/02`, `docs/06`, `docs/08` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G03, H09, DR25 (para que lleguen los correos de recuperación) y DR33.
- **Toca producción:** Edge Function nueva con un secreto nuevo, y migración que agrega `staff_members` (orden seguro, regla 4).
- **Aporta el dueño:** decidir DR33 y probar con un empleado de prueba, que después se borra.
- **Terminado cuando:**
  - `verify:schema` comprueba que un empleado no lee la ficha de otro.
  - En la CI, con `edge-runtime`, la función niega a quien no tiene `staff.manage` y a quien no tiene `aal2`.
  - La contraseña temporal no queda guardada en ninguna tabla, log ni bitácora.
  - Una e2e cubre el primer ingreso: cambio obligatorio de contraseña y registro del MFA.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** la clave secreta es la llave maestra de la base. Vive solo en los secretos de Supabase, la función valida el permiso antes que nada y la clave se rota si se expone.
- **Hecho (2026-10-12, rama `fase/g04-cuentas`):** DR33 resuelta como se recomendó: Edge Function `staff-accounts` con la clave inyectada por Supabase, que autoriza con el JWT de quien llama (`staff_account_authorize`) y cierra con `staff_account_complete` (solo `service_role`). Migración `20261012170000` (`staff_members`, `staff_permission_ok` con la ficha, `save_staff_member`); Gerencia → Personal con contraseña temporal visible una sola vez; primer ingreso obligatorio; suspender y dar de baja cortan el acceso al instante; regla S14 en `docs/00`. Pruebas: `verify:schema` §8m, `cuentas-del-personal.test.ts`, `personal.spec.ts`, y la CI sirve la función. El registro del MFA en el primer ingreso queda detrás de `staff_mfa_required` (apagado por decisión del dueño). Falta publicar la función en producción, que necesita la sesión de la CLI del dueño.

#### G05 · Turnos de caja (R23: el responsable de la caja)

- **Qué es:** el encargado abre su turno con un fondo inicial, registra las entradas y salidas de efectivo y, al cerrar, cuenta el dinero sin ver cuánto «debería» haber (conteo ciego). La diferencia la revisa el admin.
- **Qué se hace:**
  - **Apertura:** una sola sesión abierta por caja; abrirla exige permiso de caja en esa sucursal, propio o temporal.
  - **Movimientos:** entradas, salidas, retiros y devoluciones de efectivo, siempre con motivo. Sobre un umbral, autoriza otra persona.
  - **Conteo ciego:** hasta dos intentos; el esperado lo calcula Postgres y no se muestra antes.
  - **Cierre:** no se cierra con pedidos abiertos en esa caja.
  - **Revisión:** obligatoria si la diferencia pasa el umbral que el negocio fija en Configuración (no un número fijo).
  - **Faltantes:** se registran, pero **no** se descuentan del sueldo. El Código del Trabajo (art. 44) solo permite multas previstas en un reglamento interno aprobado, y hasta el 10 % de la remuneración (`docs/25` §5.2).
  - **Interruptor `module_caja`:** apagado por defecto; un negocio familiar puede no usarlo.
- **Cómo (mini):**
  - Tablas `cash_sessions`, `cash_movements` y `cash_counts`, con RLS y `tenant_id`.
  - RPC `open_cash_session`, `register_cash_movement`, `submit_cash_count`, `close_cash_session` y `review_cash_session`: `SECURITY DEFINER` y `{ok,error,message}`. El esperado y la diferencia se calculan en SQL.
  - Los cobros en efectivo del panel guardan `cash_session_id`.
  - **Documentos:** `docs/02`, `docs/03` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G02, G03 y G04.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4) y deploy, con `module_caja` apagado hasta que el dueño lo pruebe.
- **Aporta el dueño:** el umbral de diferencia y el fondo inicial habitual.
- **Terminado cuando:**
  - `verify:schema` comprueba que una segunda sesión abierta en la misma caja da error, que el esperado no sale antes del conteo y que un empleado sin permiso de caja no abre turno.
  - Una e2e recorre un turno completo.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** complicar el día a día de un negocio familiar. Por eso va con interruptor y apagado por defecto.
- **Hecho (2026-10-12, rama `fase/g05-caja`):** migración `20261012180000` (`cash_sessions`, `cash_movements`, `cash_counts`; una sesión abierta por caja y por persona; conteo ciego con dos intentos; el esperado lo calcula `cash_expected` y no existe en ninguna fila antes del cierre; movimientos sobre el umbral autorizados por otra persona; cierre forzado; revisión con `finance.view`; montos del dueño en `app_settings`; `orders.cash_session_id` por trigger y `create_order` con `cash_session_required`). El cierre ocurre dentro de `submit_cash_count` cuando cuadra o al segundo intento; `close_cash_session` quedó como el cierre forzado de un turno ajeno. Gerencia → Caja, también con la pantalla del permiso temporal de G03. Pruebas: `verify:schema` §8n, `turnos-de-caja.test.ts` y `caja.spec.ts`.

- **G05b hecho (2026-10-13, rama `fase/g05b-alertas-caja`):** migración `20261013010000`.
  - **Pedido del dueño:** ver los pedidos en efectivo cancelados y que salte una alerta si un empleado anula muchos.
  - **Anulaciones en efectivo:** cancelados, reembolsados, borrados, cambiados a otra forma de pago y devoluciones en caja, con quién, cuánto y en qué turno.
  - **Alerta por persona:** salta con N anulaciones en D días (3 en 7 por defecto, ajustable), o con N cierres con faltante aunque cada uno quede bajo el umbral. Las del dueño no cuentan.
  - **Conteo ciego más estricto:** el cajero ya no ve la diferencia al cerrar ni el umbral de revisión.
  - **Dónde se ve:** Gerencia → Caja, para quien ve las finanzas.
  - **Pruebas:** `verify:schema` §8n y e2e `caja.spec`.

### Bloque 4 · Marketing con los datos que ya existen (~5 sesiones)

*Prueba del dueño (P6):*
- En Marketing, filtrar «hamburguesas, viernes» y compararlo con lo que él sabe.
- Armar y guardar una consulta en el Explorador.
- Confirmar que los pedidos del local ya no salen a su nombre.

#### H11 · Marketing I: platos, días y horas (R9, R10 y R7 en forma agregada)

- **Qué es:** el apartado Marketing, con números calculados por código y sin IA: qué se vende, qué día, a qué hora y qué se repite. Funciona desde el primer día con el historial.
- **Qué se hace:**
  - **Primer PR, como condición previa:**
    - los pedidos que crea el admin dejan de quedar a su nombre (`customer_id` null y una columna nueva `created_by`), y el historial se corrige de forma idempotente;
    - `log_order_delete` deja de guardar `customer_name`;
    - se arreglan los conteos de `/admin/datos`.
  - **`/admin/marketing`**, con esta navegación: Resumen, Platos, Días y horas, Explorador (H12), Clientes (H19), Sectores (H20) y Contenido (H23).
  - **Filtros:** fechas, día, franja horaria, plato, categoría, tipo de pedido y canal (web o local). Se guardan en la URL.
  - **Vistas:**
    - ranking por unidades y por ingreso;
    - combinaciones de platos que salen juntos;
    - mapa de calor plato × día × hora;
    - segmentos agregados «consumidor final» y «cliente identificado».
  - **Hallazgos calculados en código:**
    - del tipo «los viernes se vende un X % más de hamburguesas que el promedio»;
    - una sugerencia de preparación para mañana (promedio y percentil 75 del mismo día en las últimas 8 semanas). La ventana y el percentil se guardan en Configuración → Operación (`app_settings`, validados por clave), no como números fijos.
  - Exportación a CSV.
- **Cómo (mini):**
  - **Arreglo en `create_order`** (`fase4:234,561`): si `v_is_admin`, guarda `customer_id = null` y `created_by = auth.uid()`. La corrección del historial usa el actor del evento `creado` en `order_events`. Hay que leer `docs/03` completo.
  - **RPC nuevas:** `mkt_sales_by_item`, `mkt_sales_heatmap`, `mkt_weekday_patterns`, `mkt_item_affinity` y `mkt_prep_suggestion`. Todas:
    - de `daily_points` (`…100200…sql:818-853`) solo copian el cálculo y la zona horaria. A diferencia de ella, que devuelve una tabla y filtra con `where public.is_admin()` (un cliente recibe 0 filas, no un error), devuelven `jsonb`: `{ok:true, data}` o `{ok:false, error, message}` (regla 5), como `mkt_explore` en H12;
    - son `SECURITY DEFINER`, con `is_admin()` y la hora de America/Guayaquil;
    - validan antes de castear y limitan el rango de fechas;
    - están revocadas a `public` y `anon`.
  - **Reglas de negocio:** lo que cuenta como venta se define una sola vez en SQL, sin duplicar `docs/05`.
  - **Cédula de facturación:** ninguna RPC ni vista de marketing lee ni devuelve `billing_*` (regla 8).
  - **Índices:** ya existen `orders_created_at_idx` y `order_items_menu_item_idx` (`tablas.sql:254,285`). Solo se agrega uno si el `EXPLAIN` de las RPC `mkt_*` con un año de datos lo pide.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
  - **Código:** `lib/services/marketing.ts`; Recharts cargado con `next/dynamic`.
  - **Muestras:** no se afirma un patrón con menos de 3 semanas de datos, y siempre se muestra el tamaño de la muestra.
- **Hecho, primer PR (H11a, 2026-10-10, rama `fase/h11a-pedidos-del-admin`):** migración `20261010230000` (`orders.created_by` solo para pedidos del admin; `create_order` con `customer_id = null` y `created_by = auth.uid()` si es admin; `log_order_delete` sin `customer_name` y notas viejas recortadas; corrección idempotente del historial por el actor del evento `creado`); conteos de Datos personales (invitados = sin cuenta y sin admin); `verify:schema` §5 y §6 comprueban el pedido del admin, que ninguno queda a su nombre y que «eliminado» no guarda el nombre; `docs/02`, `docs/03`, `supabase/README`, tipos regenerados. Lo demás de H11 sigue pendiente.
- **Hecho, segundo PR (H11b, 2026-10-10, rama `fase/h11b-marketing`):** migración `20261011000000` con `mkt_sales_by_item`, `mkt_sales_heatmap`, `mkt_weekday_patterns`, `mkt_item_affinity` y `mkt_prep_suggestion` (definer, `is_admin()`, `{ok,data}`/`{ok:false,error,message}`, validan antes de castear, rango ≤ 400 días, revocadas a `public` y `anon`, el cliente recibe `forbidden`); la venta se define una vez en `mkt_orders`; `prep_window_weeks` y `prep_percentile` en `app_settings` (Configuración → Operación). `/admin/marketing` con Resumen (sugerencia de preparación, hallazgos «los viernes se vende un X % más», top 5), Platos (ranking, CSV, pares que salen juntos) y Días y horas (mapa de calor); Explorador, Clientes, Sectores y Contenido dicen en qué fase llegan. Filtros en la URL (fechas, día, franja, tipo, canal, categoría, plato), ignorando lo inválido. Pruebas: unitarias (`marketing-pure.test.ts`: filtros, CSV, patrones, ninguna `mkt_*` menciona `billing_`), `verify:schema` §9 con ocho pedidos sembrados en septiembre de 2025 (viernes de hamburguesas exacto: 12 unidades, +462,5 %; hora pico; afinidad; sugerencia = 3; `invalid_input`; anon sin acceso) y §4b (matriz), e2e `marketing.spec.ts`. Recharts no hizo falta: tablas y una cuadrícula CSS. Diferencias con el plan: no hay vista «segmentos consumidor final / identificado» (va con H19, que trae los clientes) y la muestra se dice siempre en pantalla.
- **Depende de:** H04, cuya e2e del pedido del admin protege el cambio en `create_order`.
- **Toca producción:** migración (columna, funciones y corrección del historial), con respaldo antes (orden seguro, regla 4); deploy y tipos.
- **Aporta el dueño:** sus 5 preguntas más importantes, que sirven de casos de prueba; validar que los patrones tienen sentido.
- **Terminado cuando:**
  - `verify:schema` con pedidos sembrados:
    - el «viernes de hamburguesas» y la hora pico dan exactos;
    - anon recibe un error de permiso y un cliente recibe `{ok:false, error:'forbidden'}`;
    - un pedido del admin queda sin `customer_id`;
    - la corrección del historial es idempotente;
    - ninguna función `mkt_*` menciona `billing_` en su definición ni lo devuelve.
  - Hay e2e de los filtros.
  - La página responde en menos de 2 segundos con un año de datos.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Patrones débiles cuando hay pocos datos.
  - Leer una correlación como causa; por eso los hallazgos se redactan como sugerencias.
  - La corrección del historial debe tocar solo los pedidos del admin.

#### H12 · Explorador de consultas sin IA (R10)

- **Qué es:** un armador de consultas. El dueño elige qué cruzar (día, hora, plato, categoría, tipo de pedido y canal) y qué medir, y el sistema lo calcula con código, sin costo por consulta. Con H11 cubre esas dimensiones de R10; «persona» llega en H19 y «sector» en H20.
- **Qué se hace:**
  - Elegir dimensiones (día, hora, plato, categoría, tipo de pedido y canal), métricas (pedidos, unidades, ingreso y ticket promedio) y filtros.
  - La dimensión «persona» **no** está en esta fase: la suma H19, solo con clientes que dieron su consentimiento y después del lanzamiento de H18, porque la política publicada promete no usar los datos para publicidad (la frase «No usamos tus datos para publicidad…» de `legal.privacy`, en `messages/es.json`). La dimensión «sector» la suma H20.
  - El resultado sale en tabla, en gráfico y en CSV.
  - Las consultas se pueden guardar con un nombre.
- **Cómo (mini):**
  - **`mkt_explore(p_dimensions text[], p_metrics text[], p_filters jsonb)`:**
    - tiene una **lista blanca** que traduce cada opción a una expresión SQL fija, armada con `format('%I')`;
    - **nunca** ejecuta SQL escrito por el usuario;
    - limita las filas y el rango de fechas.
  - **Consultas guardadas:** tabla `mkt_saved_queries`, con RLS solo para el admin.
  - **Privacidad:** las celdas por persona o por zona aplican k ≥ 3 (desde H19 y H20).
  - La lista blanca de esta fase no incluye «persona» ni «sector», y **nunca** incluye `billing_*`.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H11.
- **Toca producción:** migración (función y tabla) (orden seguro, regla 4) y deploy.
- **Aporta el dueño:** 5 consultas reales, que sirven de casos de prueba y de demo.
- **Terminado cuando:**
  - Una dimensión inventada devuelve `{ok:false}`, y también «persona», «sector» o `billing_id`.
  - Los intentos de inyección se rechazan.
  - Los resultados coinciden con las RPC de H11.
  - Pasan `/security-review`, check y build.
  - La prueba de aceptación completa de R10 (con persona y sector) se hace en H20.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - SQL dinámico dentro de una función `SECURITY DEFINER`. Por eso hay lista blanca y revisión de seguridad.
  - Consultas pesadas. Por eso hay límites.

### Bloque 5 · Lote LOPDP: mapa, clientes y envíos (~17,5 sesiones)

> - H13a, H13b y H14 se despliegan al terminar.
> - El mapa (H15a y H15b) y los envíos (H17) se despliegan apagados y se encienden al cerrar su propia fase, con la política v1.1 ya publicada (H07, o a más tardar H14). Su base legal es cumplir el pedido, así que no esperan a los clientes frecuentes, y los datos por sector empiezan a juntarse antes.
> - Los clientes frecuentes (H16) se despliegan apagados. H18 los enciende al publicar la v2, que solo agrega su consentimiento opcional.
> - La persona experta en LOPDP revisa la v1.1 (P4, ya pendiente) y después la v2.
> - Antes de empezar: leer completo `docs/03-pedidos.md`.

*Prueba del dueño (P6), al cerrar cada parte:*
- Al cerrar H15b: hacer un pedido a domicilio con pin.
- Al cerrar H17: despachar ese pedido por WhatsApp al motorizado y abrir la dirección en Maps y Waze.
- En H18: aceptar la v2 con una cuenta de prueba y registrar a un cliente frecuente de prueba en el local, con su constancia.
- Borrar los datos de prueba después de cada una.

#### H13a · Flujo de pedido público en piezas (parte de la Fase 5)

- **Qué es:** ordenar por dentro el flujo de pedido antes de agregarle el mapa y el cliente frecuente. El cliente no ve ningún cambio.
- **Qué se hace:**
  - Partir en hooks y componentes de 300 líneas o menos:
    - `OrderFlow.tsx` (970 líneas);
    - `CheckoutSheet.tsx` (805);
    - `ItemPicker.tsx` (334).
  - `lib/services/orders.ts` concentra todas las llamadas a Supabase del flujo, incluido `storage.from` (`CheckoutSheet.tsx:223,234`).
  - Se quitan los `eslint-disable` de `CheckoutSheet.tsx:144,159` y `OrderFlow.tsx:89,104`.
- **Cómo (mini):**
  - Las e2e de H04 son la red de seguridad.
  - Hooks nuevos: `useCart`, `useCheckoutForm`, `useReceiptUpload` y `useOrderSubmit`.
  - Un PR por componente.
  - Deploy en un horario de poco movimiento.
- **Depende de:** H04. Conviene después de H06.
- **Toca producción:** deploy sin migración. Es un refactor que no se nota.
- **Aporta el dueño:** un pedido de prueba después del deploy, que luego se borra.
- **Terminado cuando:**
  - Las e2e de invitado y de admin están en verde antes y después.
  - En los archivos tocados, `grep -nE "\.(from|rpc)\(" … | grep -v "Array\.from"` no devuelve nada; incluye `storage.from`. El patrón `.from(` solo no sirve, porque también encuentra `Array.from(` (`OrderFlow.tsx` lo usa).
  - Los tres archivos quedan en 300 líneas o menos y salen de la lista de excepciones.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** una regresión en la pantalla por donde entra el dinero. Se mitiga con las e2e primero, un PR por componente y el rollback instantáneo de Vercel.

#### H13b · Pedido del panel con los mismos hooks (parte de la Fase 5)

- **Qué es:** que el pedido que se toma en el local use las mismas piezas que el flujo público. Así, el mapa (H15b) y el cliente frecuente (H16) se escriben una sola vez.
- **Qué se hace:** `NewOrderModal.tsx` (628 líneas) pasa a reutilizar los hooks de H13a (`docs/12:226`) y queda en 300 líneas o menos.
- **Cómo (mini):** usa `useCart`, `useCheckoutForm` y `useOrderSubmit`; lo que solo existe en el panel queda en un hook aparte. Un solo PR, con la e2e del pedido del admin antes y después.
- **Depende de:** H13a.
- **Toca producción:** deploy sin migración.
- **Aporta el dueño:** un pedido de prueba desde el panel, que luego se borra.
- **Terminado cuando:**
  - La e2e del admin está en verde antes y después.
  - `NewOrderModal.tsx` sale de la lista de excepciones y no tiene llamadas directas a Supabase.
  - Pasan check y build.
- **Tamaño:** S · 1 sesión.
- **Riesgos:** que el panel pierda algo propio del local. Se mitiga con la e2e del admin.

#### H14 · Preparar el lote: textos, consentimiento, plazos, interruptores y comprobantes privados

- **Qué es:** dejar listo lo legal y lo de control antes de juntar datos nuevos: los textos (v1.1 y borrador de la v2), el modelo de consentimiento, los plazos de conservación, un interruptor por módulo y el bucket de comprobantes cerrado.
- **Qué se hace:**
  - **Textos:**
    - comprobar que la v1.1 (H07) cubre el mapa y los envíos tal como quedaron diseñados; si la revisión de P4 no había vuelto en H07, la v1.1 se publica aquí, antes de encender el mapa;
    - borrador de la **v2**, en una rama y sin publicarse: solo las finalidades opcionales del programa de clientes frecuentes, `cliente_frecuente` (perfilamiento) y `contacto_promociones`, cada una con su casilla aparte y sin marcar;
    - hoy la sección «Qué datos recogemos y para qué» de `legal.privacy` dice «No usamos tus datos para publicidad … ni tomamos decisiones automatizadas», así que esa frase cambia en la v2;
    - la v2 se envía a la persona experta en LOPDP.
  - **Modelo de consentimiento por finalidad** (se diseña aquí; la tabla nace en H16):
    - una tabla donde solo se agregan filas: titular, finalidad, versión del texto, `granted_at` con la hora del servidor, `withdrawn_at`, canal (`web` o `local`) y `recorded_by`. Lo único que se actualiza es `withdrawn_at`, una sola vez y solo por la RPC de retiro; ninguna otra columna se puede cambiar, y ninguna fila se borra salvo por `delete_my_account`. Volver a dar el consentimiento es una fila nueva;
    - finalidades `cliente_frecuente` y `contacto_promociones`, con casillas separadas y sin marcar;
    - el retiro se hace desde Mi cuenta (o pidiéndolo en el local) y tiene efecto inmediato; así se ejerce también el derecho a oponerse al perfilamiento;
    - constancia del consentimiento dado en persona: quién lo registró, cuándo, con qué versión del texto, y el formulario firmado que archiva el local;
    - **sin perfilamiento hacia atrás:** H19 solo analiza los pedidos con `created_at` posterior a `granted_at`.
  - **Plazos por finalidad** (regla 8), que cada fase aplica en su migración:
    - coordenadas, 90 días y después solo el sector (H15a);
    - perfil de cliente frecuente, 24 meses (DR23) y después se desvincula o se agrega (H16 y H19);
    - motorizados, según DR20 (H17);
    - XML y RIDE del SRI, 7 años (H25–H27).
    - Cada columna o tabla nueva queda cubierta por `anonymize_old_orders`, `export_my_data` y `delete_my_account`, cada una con su prueba en `verify:schema`.
  - **Evaluación de impacto (EIPD) breve** del perfilamiento y de la geolocalización: un documento en `docs/` con los riesgos, las medidas (k ≥ 3, redondeo, plazos, casillas sin marcar) y quién accede a qué.
  - **Interruptores** en Configuración → Módulos: `module_mapa`, `module_clientes`, `module_envios`, `module_facturacion` y `module_personalizacion`. Se respetan en SQL y en la interfaz. Nacen por negocio, con `tenant_id` (regla 13); G02 a G15 suman los suyos (`docs/25` §6.7).
  - **Comprobantes privados:** el bucket `payment-receipts` pasa a ser privado. El pedido guarda la ruta y el admin ve el comprobante con una URL firmada de vida corta. Esto cierra D17 de `docs/09:278`.
- **Cómo (mini):**
  - **Interruptores:**
    - `is_module_enabled(key)` es una función interna, revocada a `anon` y `authenticated`, siempre que ninguna policy la use; si alguna la usa, sigue la viñeta de funciones de policies de la regla 2;
    - aparte hay una lectura pública que solo devuelve los interruptores;
    - si un módulo está apagado, sus RPC devuelven `{ok:false, error:'module_disabled'}`.
  - **Versión de la política:** la v2 no se publica aquí, porque los textos deben ser veraces. Se publica en H18, junto con el encendido de `module_clientes`.
  - **Comprobantes:**
    - migración de Storage y de sus policies;
    - revisar si los pedidos guardan la URL pública o la ruta;
    - la subida ya vive en `lib/services` desde H13a;
    - el admin ve el comprobante con un componente nuevo y pequeño, `ReceiptLink.tsx`, que pide la URL firmada por `lib/services`. `OrderCard.tsx` solo cambia una línea para montarlo (hoy enlaza directo a `payment_receipt_url`) y sigue en la lista de excepciones hasta H17 (regla 7).
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados; la EIPD queda enlazada desde `docs/README.md`.
- **Depende de:** H07 y H13.
- **Toca producción:** migración pequeña (interruptores y Storage) (orden seguro, regla 4) y deploy con todo apagado. La v2 todavía no se publica. Si la v1.1 se publica aquí y no en H07, en ese momento también se enciende el SMTP propio de Supabase Auth (H04).
- **Aporta el dueño:**
  - responder DR16, DR19, DR20 y DR23;
  - contratar la revisión LOPDP de la v2;
  - aprobar los textos y la EIPD;
  - decidir cómo se archiva en el local el formulario firmado.
- **Terminado cuando:**
  - Con un módulo apagado, sus RPC devuelven `module_disabled`.
  - El admin sigue viendo los comprobantes con URL firmada, y anon no puede leer el bucket.
  - La v1.1 está publicada; la v2 y la EIPD están enviadas a revisión.
  - Pasan `i18n:check`, check y build.
- **Tamaño:** L · 3 sesiones, más el tiempo de la revisión, que corre en paralelo.
- **Riesgos:**
  - La revisión de la v2 puede tardar. Mientras tanto se avanza con H15a, H15b y H17, que no la necesitan, y con H16 apagado.
  - Los enlaces viejos a comprobantes públicos dejan de funcionar.

#### H15a · Ubicación de entrega en la base (R11, y la captura de datos para R8)

- **Qué es:** la parte del mapa que vive en la base: el servidor recibe un punto, lo valida, lo redondea, le asigna el sector de la ciudad y borra las coordenadas a los 90 días.
- **Qué se hace:**
  - **Servidor:** valida que el punto esté en Quito y dentro de la zona de cobertura, y asigna sector, celda y distancia al local.
  - **Sectores:** son las parroquias de Quito (DR18).
  - **Conservación:** las coordenadas se borran a los 90 días y el sector se conserva (plazo de H14).
- **Cómo (mini):**
  - **Migración `…_ubicacion_de_entrega.sql`:**
    - `create extension if not exists postgis with schema extensions`;
    - `delivery_zones`: polígonos del DMQ tomados de OpenStreetMap o del Municipio (licencia ODbL, con atribución), guardados como GeoJSON en el repo y cargados con una migración de datos idempotente (`insert … on conflict do nothing`), no con `seed.sql`, que no llega a producción con `supabase db push`;
    - `order_delivery`: lat y lng redondeadas a 4 decimales (unos 11 m), origen, precisión, `zone_id`, `cell_id` y `distance_km`, con RLS para el admin y el titular.
  - **`create_order`:**
    - acepta `p.location` como dato opcional, lo redondea y lo valida en SQL;
    - asigna la zona con `ST_Contains` y la distancia con las coordenadas del local (H07);
    - la celda se calcula con `ST_SnapToGrid` (H3 solo si la extensión existe);
    - respeta `module_mapa`;
    - un `create_order` viejo ignora la clave nueva, así que es compatible durante el deploy.
  - **Conservación:** un job de pg_cron borra las coordenadas a los 90 días y deja el sector. `anonymize_old_orders`, `export_my_data` y `delete_my_account` cubren `order_delivery`.
  - **Documentos:** `docs/02`, `docs/15` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H13, H14, H07 y H08 (el job que borra las coordenadas sigue el patrón de pg_cron de H08).
- **Toca producción:** migración con una extensión nueva y un cambio en `create_order` (riesgo alto, con respaldo antes) (orden seguro, regla 4). Deploy con `module_mapa` apagado.
- **Aporta el dueño:** el pin exacto del local; la zona de cobertura y el radio máximo; la decisión DR18.
- **Terminado cuando:**
  - Al empezar, se confirmó que el Supabase local de la CI trae PostGIS.
  - `verify:schema` comprueba:
    - un punto fuera de Quito o fuera de la cobertura se rechaza;
    - la zona sale bien para 5 puntos conocidos;
    - las coordenadas quedan redondeadas y se borran a los 90 días (con fechas simuladas), y el sector se conserva;
    - `export_my_data` incluye `order_delivery`, `delete_my_account` la borra y `anonymize_old_orders` la limpia;
    - anon no puede leer `order_delivery`.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - PostGIS en la CI.
  - La privacidad de las coordenadas; por eso se redondean y caducan.

#### H15b · Mapa en el checkout y en el panel (R11)

- **Qué es:** cuando el cliente escribe su dirección, aparece un mapa con un pin que puede mover. Desde el día en que se enciende empiezan a juntarse datos por sector.
- **Qué se hace:**
  - **Mapa:** pin que se puede arrastrar, botón «Usar mi ubicación» (el GPS solo se pide con un clic) y búsqueda opcional. La dirección en texto sigue siendo obligatoria.
  - El mismo selector aparece en los pedidos del panel, gracias a H13b.
  - **Encendido:** al cerrar la fase se enciende `module_mapa`, con la v1.1 ya publicada. No espera a H18.
- **Cómo (mini):**
  - **Interfaz:**
    - `DeliveryMapPicker.tsx` con MapLibre GL, cargado con `next/dynamic` y sin SSR;
    - mosaicos según DR17;
    - Photon opcional para buscar (Nominatim prohíbe el autocompletado);
    - textos en `messages`.
  - **CSP** (en `lib/csp.ts`): los dominios de los mosaicos y de Photon en `img-src` y `connect-src`, y `worker-src 'self' blob:` para los workers de MapLibre, **en las dos políticas**: la pública (checkout) y la del panel (`/admin/:path*`, propia desde H10), porque el mismo selector se monta en `NewOrderModal` y H20 pinta el mapa de sectores en `/admin/marketing`.
- **Depende de:** H15a y H13b. Conviene después de H06.
- **Toca producción:** deploy sin migración. Encender `module_mapa` con permiso explícito, después de la prueba del dueño.
- **Aporta el dueño:** la decisión DR17; probar con el GPS de su celular.
- **Terminado cuando:**
  - Hay una e2e con geolocalización simulada y sin descargar mosaicos.
  - La e2e de cabeceras confirma `worker-src 'self' blob:` y los dominios de los mosaicos y de Photon en la CSP pública y en la de `/admin`.
  - Lighthouse de `/pedido` no baja más de 5 puntos.
  - Se probó con el GPS del celular.
  - `module_mapa` está encendido, la prueba del dueño pasó y los datos de prueba se borraron.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - El peso del mapa; por eso se carga en diferido.
  - GPS impreciso dentro de casa; manda el pin.
  - Que el proveedor gratuito de mosaicos cambie sus condiciones. Plan B: mosaicos propios en PMTiles.

#### H16 · Clientes frecuentes: registro y consentimiento (R7, parte de registro)

> **En producción el 2026-10-11** (PR #25, `main` `6ba1ca3`, migración `20261011080000` aplicada con respaldo): todo lo de abajo, con dos ajustes. El guardián de `customer_consents` deja pasar las cascadas de la base (borrar la cuenta, el miembro o el admin que registró), así `delete_my_account` no se toca. Marketing → Clientes se abre con el registro en el local y H19 le suma el análisis. Se despliega con `module_clientes` apagado. DR40 no se cifra aquí: queda como riesgo aceptado provisional en `docs/00` hasta que responda el dueño, con la recomendación de hacerlo en H25.

- **Qué es:** saber qué pide cada cliente que aceptó ser «cliente frecuente», por su cuenta en la web o por su cédula en el local. El consumidor final solo se analiza de forma agregada.
- **Qué se hace:**
  - **En la web:** dos casillas opcionales, separadas y sin marcar, «Quiero ser cliente frecuente» y «Quiero recibir promociones», en Mi cuenta y en el checkout con sesión. Cada una se retira desde Mi cuenta cuando se quiera.
  - **En el local:** registro por cédula, con el consentimiento dado en persona y su constancia (formulario firmado que archiva el local; en la base, canal `local` y `recorded_by`). Al registrar un pedido en el panel, se busca al cliente por su cédula.
  - **Configuración → Marketing:** versión del consentimiento, ventana de análisis y umbral k.
  - **Registro:** `app/(public)/registro/page.tsx` (334 líneas) se parte al agregarle la casilla.
- **Cómo (mini):**
  - **Migración `…_clientes_frecuentes.sql`:**
    - `customer_consents`, según el modelo de H14: solo se agregan filas; titular, finalidad (`cliente_frecuente` o `contacto_promociones`), versión, `granted_at` con la hora del servidor, `withdrawn_at`, canal (`web` o `local`) y `recorded_by`;
    - `loyalty_members`: nombre, `recorded_by`, `withdrawn_at` y la cédula del programa (ver abajo);
    - `orders.loyalty_member_id`;
    - RLS: el titular ve lo suyo y el admin lee;
    - las RPC de dar y retirar el consentimiento están revocadas a `anon`;
    - respeta `module_clientes`.
  - **Cédula del programa, aparte de la de facturación:**
    - se valida con `public.is_valid_cedula` (fase4:82-112) y se guarda en `loyalty_members` como un HMAC (la clave vive en Vault) para poder buscarla;
    - solo se muestra enmascarada (por ejemplo, los últimos 3 dígitos);
    - tiene su propio consentimiento y **nunca** se cruza con `billing_id` ni con `profiles.cedula`.
  - **Plazo:** el perfil se conserva 24 meses (DR23); después se desvincula o se agrega. Lo aplica `anonymize_old_orders`.
  - **Derechos del titular:** `export_my_data` y `delete_my_account` cubren las tablas nuevas.
  - **Límites:** nunca se usan `allergy_notes` ni el `billing_id` de las facturas, porque sería cambiar su finalidad.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H11 (atribución corregida), H13 y H14.
- **Toca producción:** migración que toca `create_order` (el vínculo opcional), con respaldo antes (orden seguro, regla 4). Deploy con `module_clientes` apagado hasta H18.
- **Aporta el dueño:** responder DR19; decidir cómo y quién pide el consentimiento en el local.
- **Terminado cuando:**
  - `verify:schema` comprueba:
    - sin consentimiento no se vincula nada, y cada finalidad se da y se retira por separado;
    - en `customer_consents` no se puede cambiar ninguna columna salvo `withdrawn_at`, una sola vez y por la RPC de retiro; un `update` de otra columna o un `delete` directo se rechazan;
    - al retirarlo, el cliente deja de aparecer;
    - una cédula inválida se rechaza, y la cédula del programa no se guarda en claro;
    - ningún camino de marketing lee `billing_id`;
    - el perfil de más de 24 meses se desvincula con fechas simuladas;
    - `export_my_data` incluye y `delete_my_account` borra las tablas nuevas;
    - un cliente no ve a otro, y anon no ve nada.
  - Hay una e2e de dar y retirar cada consentimiento desde Mi cuenta.
  - `registro/page.tsx` sale de la lista de excepciones.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Riesgo legal si se perfila a alguien sin consentimiento.
  - Pocos clientes frecuentes al principio.

#### H17 · Envíos asistidos (R13)

> **En producción el 2026-10-11** (PR #26, `main` `0f4387d`, migración `20261011100000` aplicada con respaldo), sin lo que depende de DR22: no hay tarifas por sector ni cambia `create_order`; Finanzas muestra el costo de los motorizados aparte, sin tocar la utilidad. El plazo de DR20 queda en 30 días provisionales (`driver_retention_days`, editable). `OrderTracker.tsx` no cambió (el estado «En camino» ya existía), así que su partición queda para H31b. Se despliega con `module_envios` apagado; encenderlo espera la v1.1 publicada, los motorizados del dueño y su prueba.

- **Qué es:** el restaurante sigue llamando a su motorizado, pero el sistema le ayuda: abrir la ubicación en Maps o Waze, mandar el WhatsApp ya escrito y registrar quién entregó y cuánto costó. Sin integración con inDrive, Uber ni Rappi.
- **Qué se hace:**
  - **En la tarjeta de cada pedido a domicilio:**
    - «Abrir en Google Maps» y «Abrir en Waze»;
    - «WhatsApp al motorizado», con el mensaje ya escrito;
    - elegir motorizado y costo, y pasar a «En camino» en un solo paso;
    - registrar la entrega y marcar «pagado al motorizado».
  - **Configuración → Envíos:** motorizados de confianza (alias, teléfono, activo), tarifas por sector y plantilla del mensaje.
  - El costo del envío llega a finanzas.
  - **Encendido:** al cerrar la fase se enciende `module_envios`, con la v1.1 ya publicada (nombra a los motorizados como destinatarios de la dirección). No espera a H18.
- **Cómo (mini):**
  - **Migración `…_envios_asistidos.sql`:**
    - `delivery_drivers`, con RLS solo para el admin, revocada a anon y con plazo de conservación;
    - `delivery_fees` por zona;
    - columnas nuevas en `order_delivery`: `driver_id`, `dispatched_at`, `delivered_at`, `driver_cost` y `driver_paid_at`.
  - **Funciones:**
    - `dispatch_order(order_id, driver_id, driver_cost)`, atómica, que respeta la condición de estado de `docs/03:216-218`;
    - `delivery_costs(from,to)`, una RPC nueva para no cambiar la firma de `daily_points`;
    - si DR22 = sí, `create_order` calcula `delivery_fee` por zona y el checkout la muestra antes de pagar (leer `docs/03` y `docs/05:28`).
  - **Finanzas:** la consulta del costo del envío va en `lib/services/delivery.ts`; `lib/finance.ts` y `finanzas/page.tsx` solo reciben un cambio mínimo para mostrarla y siguen en la lista de excepciones hasta H31a.
  - **Tarjeta del pedido:** `OrderCard.tsx` (559 líneas) se parte en cabecera, ítems y acciones, más un `DispatchPanel.tsx` nuevo. Si el estado «En camino» cambia `OrderTracker.tsx` (418), también se parte aquí; si no, queda para H31b.
  - **Plazo:** los motorizados inactivos se borran según DR20; `anonymize_old_orders` limpia los datos del despacho junto con el pedido.
  - **Enlaces, sin API ni costo:**
    - `google.com/maps/search/?api=1&query=lat,lng`;
    - `waze.com/ul?ll=lat,lng&navigate=yes`;
    - `wa.me/<tel>?text=…`.
    - Si no hay pin, se usa el texto de la dirección.
    - `whatsappHref` pasa a `lib/whatsapp.ts`.
  - **Mensaje de WhatsApp:** código corto del pedido, dirección, referencia, enlace al pin, monto a cobrar y forma de pago. **Sin** cédula, alergias ni datos de factura.
  - **Documentos:** `docs/02`, `docs/03` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H15 (amplía `order_delivery`), H14 y H07.
- **Toca producción:** migración (y cambio en `create_order` si DR22 = sí), con respaldo antes (orden seguro, regla 4). Deploy con `module_envios` apagado; se enciende con permiso al cerrar la fase, después de la prueba del dueño.
- **Aporta el dueño:** los motorizados (alias y teléfono, con su permiso); las tarifas; las decisiones DR20 y DR22.
- **Terminado cuando:**
  - `verify:schema` comprueba que despachar un pedido en un estado inválido falla, que anon no ve a los motorizados, que un motorizado desactivado se borra en su plazo (fechas simuladas), que `export_my_data` y `anonymize_old_orders` cubren las columnas nuevas y que `delete_my_account` borra o desvincula las columnas nuevas del despacho.
  - Una prueba unitaria confirma que el mensaje no incluye cédula, alergias ni datos de factura y está bien codificado.
  - Una e2e despacha un pedido y lo ve «En camino».
  - `OrderCard.tsx` sale de la lista de excepciones.
  - `module_envios` está encendido, la prueba del dueño pasó y los datos de prueba se borraron.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Datos personales de terceros: se guarda lo mínimo y con plazo.
  - Si la tarifa entra al total, cambia la definición de ingresos (`docs/05:28`).

#### H18 · Lanzamiento de clientes frecuentes (v2)

- **Qué es:** publicar la política v2, que solo agrega el consentimiento opcional del programa de clientes frecuentes, y encender `module_clientes`. El mapa y los envíos ya están encendidos desde H15b y H17.
- **Qué se hace:**
  - Subir la constante `PRIVACY_VERSION` de `lib/legal.ts` junto con los textos aprobados de la v2, con el flujo de reaceptación que ya existe.
  - Encender `module_clientes`.
  - Hacer la prueba del dueño.
  - Borrar los datos de prueba.
- **Cómo (mini):** lista de comprobación, en este orden:
  1. La revisión LOPDP de la v2 está aprobada.
  2. La migración de H16 está aplicada y los tipos al día.
  3. Respaldo previo.
  4. Deploy del texto.
  5. Encender `module_clientes`.
  6. Prueba del dueño.
  7. Borrar los datos de prueba.
- **Depende de:** H16 y la revisión LOPDP de la v2.
- **Toca producción:** sí (texto legal e interruptor), con permiso explícito. Sin migración.
- **Aporta el dueño:** el tiempo para hacer la prueba.
- **Terminado cuando:**
  - La prueba del dueño de esta parte del bloque pasa.
  - Un cliente con sesión ve la v2 para aceptarla, con las dos casillas opcionales sin marcar.
  - El panel Datos personales cuenta los consentimientos por finalidad.
- **Tamaño:** XS · media sesión.
- **Riesgos:**
  - Publicar antes de que termine la revisión. No se hace.
  - Molestia por tener que volver a aceptar; la v2 solo pide aceptar el texto, y las casillas del programa siguen siendo opcionales.

### Bloque 6 · Marketing completo (~7 sesiones, con G06)

*Prueba del dueño (P6):*
- Ver el mapa de sectores con filtros.
- Ver los clientes frecuentes y «quién viene los viernes».
- Comprobar que alguien que retira su consentimiento desaparece de las consultas.

#### H19 · Marketing II: clientes frecuentes (análisis de R7; R9 por persona)

- **Qué es:** quién pide qué, cada cuánto y qué día, solo entre quienes aceptaron.
- **Qué se hace:**
  - **Marketing → Clientes:**
    - top de clientes y sus platos;
    - frecuencia, último pedido y ticket promedio;
    - día y hora preferidos («viene casi todos los viernes»);
    - los clientes que más compran un plato;
    - filtro por persona.
  - El Explorador gana la dimensión «persona» (parte de R10), solo con clientes que dieron su consentimiento.
- **Cómo (mini):**
  - `mkt_customer_insights`, `mkt_top_customers_by_item` y `mkt_customer_weekday_regularity` filtran el consentimiento `cliente_frecuente` vigente en el momento de consultar.
  - **Sin perfilamiento hacia atrás:** solo cuentan los pedidos con `created_at` posterior al `granted_at` de ese consentimiento.
  - La ventana de análisis y el umbral de «frecuente» salen de Configuración → Marketing.
  - Siguen el contrato de las `mkt_*` de H11: devuelven `jsonb`, `{ok:true, data}` o `{ok:false, error, message}`.
  - El CSV no incluye la cédula, y ninguna función lee `billing_*`.
  - La demo se hace con datos sembrados.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H18 y H12.
- **Toca producción:** migración de funciones (orden seguro, regla 4) y deploy.
- **Aporta el dueño:** confirmar DR23; esperar unas semanas de datos.
- **Terminado cuando:**
  - `verify:schema` comprueba que sin consentimiento no aparece nadie, y que al retirarlo la persona desaparece al instante.
  - `verify:schema` comprueba que un pedido anterior al consentimiento no entra en el análisis.
  - anon y un cliente son rechazados.
  - Hay e2e de los filtros.
  - Responde en menos de 2 segundos.
  - Pasan check y build.
  - **Hecho (2026-10-13):** migración `20261013150000`; `verify:schema` §9; `docs/02`. Se construyó detrás de `module_clientes` (H18, la política v2, sigue siendo del dueño).
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Pocos datos al principio.
  - Reidentificar a alguien; se mitiga con k ≥ 3 en los agregados.

#### H20 · Marketing III: sectores y mapa coloreado (R8, R12)

- **Qué es:** un mapa de Quito en Marketing donde cada sector se colorea según el filtro elegido, y donde se ve qué se pide en cada zona y cuánto deja.
- **Qué se hace:**
  - **Mapa coloreado (R12):** un color suave por cada filtro activo (plato, día, segmento…), con la intensidad según la métrica elegida (ingreso, pedidos o ticket promedio); paleta apta para daltonismo; leyenda; legible en claro y en oscuro.
  - **Al tocar un sector** se ve:
    - ingreso, pedidos y ticket promedio;
    - platos más pedidos y hora pico;
    - tiempo hasta la entrega;
    - costo del motorizado frente a la tarifa.
  - **Además:** tabla y comparativa por sector, y exportación a CSV.
  - El Explorador gana la dimensión «sector», la última que faltaba de R10.
- **Cómo (mini):**
  - **Datos:** `mkt_sales_by_zone(filtros)` devuelve, dentro del `jsonb` `{ok:true, data}` de H11, un GeoJSON simplificado (`ST_AsGeoJSON(ST_Simplify(...))`) con las métricas. Oculta los sectores con menos de 3 pedidos y nunca muestra puntos individuales.
  - **Vista materializada:** `zone_daily_stats`, refrescada con pg_cron. Como no admite RLS, se hace `revoke select … from anon, authenticated` y solo se lee por la RPC de admin (regla 2).
  - **Mapa:** capa `fill` de MapLibre, reutilizando el componente de H15b y la política CSP del panel que H15b ya amplió.
  - **Colores:** un tono suave por filtro activo y la intensidad por métrica, con una paleta apta para daltonismo y los colores definidos como tokens en `globals.css`, para claro y oscuro.
  - **Componentes:** `ZoneMap`, `ZoneLegend`, `ZoneDetail` y `ZoneTable`, de 300 líneas o menos.
  - **Documentos:** `docs/02`, `docs/15` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H15 (datos con pin), H17 (costo del motorizado), H12, H19 (la prueba completa de R10 incluye «persona») y H08 (el refresco de `zone_daily_stats` es un job de pg_cron). Sus datos se juntan desde H15b, pero H20 se cierra después de H19, y por lo tanto después de la v2 (H18), porque hace la prueba completa de R10.
- **Toca producción:** migración (RPC y vista) y un job nuevo (orden seguro, regla 4); deploy.
- **Aporta el dueño:** probarlo con sus propias preguntas.
- **Terminado cuando:**
  - Con datos sembrados, se respeta k ≥ 3 y los filtros dan bien.
  - `verify:schema` comprueba que anon y un cliente no leen `zone_daily_stats` ni la RPC.
  - Una e2e confirma que, al activar o cambiar un filtro, cambian el color y la leyenda.
  - Los colores tienen buen contraste en los dos temas y se distinguen con un simulador de daltonismo.
  - **Prueba de aceptación completa de R10:** con datos sembrados, el Explorador cruza día, hora, plato, categoría, tipo de pedido, canal, persona (solo con consentimiento) y sector, y los resultados coinciden con las RPC de H11, H19 y H20.
  - Pasan check y build.
  - **Hecho (2026-10-13):** migración `20261013160000`; `verify:schema` §9; `docs/02` y `docs/15`. Simplificación documentada: un solo degradado secuencial por métrica (cinco tramos por cuantiles) en vez de un tono por filtro; los filtros activos se ven en la barra.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Al principio habrá pocos pedidos con pin; la demo de la tesis se hace con datos sembrados en local.
  - Los polígonos pesan; por eso se simplifican.
  - Colores que no se distinguen bien.
  - Que la revisión de la v2 se demore mucho. En ese caso se puede publicar el mapa de sectores antes de H19 y dejar pendiente solo la parte «persona» de la prueba de R10, que se cierra cuando salga H19.

#### G06 · Gerencia → Clientes y requerimientos de autoridad (R22)

> **Hecho el 2026-10-13** (rama `fase/gerencia-clientes`, migración `20261013170000`, Edge Function `authority-requests`; `docs/02` y `docs/06`). Lo que quedó distinto del plan: la exportación es un JSON que arma la base (`authority_request_export`) y se descarga en el navegador tras comprobar su huella, en vez de un archivo guardado en Storage; la huella de la última exportación se vuelve a exigir al registrar la entrega. El apartado de la política (comunicaciones a autoridades y plazos) está redactado en `docs/32` y entra con la v2 (H18, del dueño).

- **Qué es:** ver a los clientes registrados y sus compras, y responder con orden, y dejando huella, cuando una autoridad pide datos.
- **Qué se hace:**
  - **Ficha del cliente registrado:**
    - muestra sus datos, pedidos, montos, sucursal, días y horas, a partir de lo que ya existe por el contrato (sus propios pedidos);
    - abrir una ficha queda en la bitácora (quién, cuándo y qué cliente).
  - **Platos favoritos y patrones por persona:**
    - solo de quienes dieron el consentimiento de cliente frecuente (H16 y H18), dentro de los 24 meses (DR23); del resto, solo números agregados con k ≥ 3;
    - guardar datos «por si alguna autoridad los pide» no es una finalidad válida (`docs/25` §5.1). Ante un requerimiento se entrega lo que ya existe por otras finalidades; las facturas ya se guardan 7 años por ley.
  - **Requerimientos de autoridad:**
    - se registra el oficio: autoridad, número, fundamento, fecha, plazo y alcance pedido;
    - también quién lo aprobó, el PDF del oficio (bucket privado) y el hash del archivo entregado;
    - la exportación se limita a los titulares y al período pedidos (LOPDP art. 11);
    - solo la genera el dueño (o un rol con `customers.export`), con MFA;
    - no se avisa al titular de forma automática; lo decide el responsable (`docs/25` §5.1).
  - **Registro de comunicaciones** (a quién se entregó qué y cuándo), que exige en la práctica el reglamento de la LOPDP (art. 23).
  - **Política de privacidad:** debe declarar las comunicaciones a autoridades y los plazos por categoría (LOPDP art. 12). Entra en la versión que toque (v2 en H18 o v3 en H27).
- **Cómo (mini):**
  - Tablas `authority_requests` y `data_disclosures`, con RLS y `tenant_id`.
  - Lectura con `customers.view` y exportación con `customers.export`, ambas por RPC o Edge Function, nunca con una consulta directa desde el navegador.
  - **Documentos:** `docs/02`, `docs/06` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G01, G03, H18 y H19 (la parte por persona necesita el consentimiento y su análisis).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4) y deploy.
- **Aporta el dueño:** aprobar el texto de la política y decidir quién puede exportar.
- **Terminado cuando:**
  - `verify:schema` comprueba que un empleado sin `customers.view` no lee fichas y que exportar sin `customers.export` o sin `aal2` da `forbidden`.
  - Abrir una ficha y exportar dejan su fila en la bitácora.
  - Una e2e registra un requerimiento de prueba y genera su archivo limitado al período.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** convertir la ficha en un perfil sin base legal. Por eso la parte por persona solo existe con el consentimiento de H16.

### Bloque 7 · IA de contenido semanal (`docs/16`, Fases B–F; ~10 sesiones)

*Prueba del dueño (P6):* revisar el primer informe del lunes, aprobar y descartar propuestas, y ver el costo de la semana.

#### H21 · IA-B: datos y números

> **En producción el 2026-10-11** (PR #27, `main` `b6b0300`, migración `20261011120000` aplicada), adelantada porque H18 a H20 esperan la revisión LOPDP de la v2. Ajustes: el perfil se llama `marketing_profile` (no choca con `business_profile` de H07); el engagement y el outlier se calculan al leer, sin columnas guardadas que se desactualicen; la captura y el tablero viven en Marketing → Competencia, y la cobertura en Marketing → Compras. La redacción del porqué de cada compra queda para H22 (DR24: con plantilla).

- **Qué es:** las tablas y los cálculos que alimentan el informe semanal. Todo se calcula con código.
- **Qué se hace:**
  - **Tablas de `docs/16:197-300`,** con RLS y, si DR12 = sí, `tenant_id` con valor por defecto y policies que ya incluyen `tenant_id = current_tenant_id()` (regla 13):
    - `business_profiles`, `competitors` y `competitor_posts`;
    - `weekly_briefs`, `marketing_proposals`, `proposal_scripts` y `purchase_recommendations`;
    - `ai_runs`.
  - **Captura asistida:** el tema, el gancho y el tono se eligen en el formulario. Reemplaza la clasificación con Haiku (DR24).
  - **Cálculos en SQL:**
    - engagement;
    - publicaciones destacadas (por encima de la media más 2σ);
    - demanda por día de la semana, reutilizando H11;
    - cobertura de inventario.
- **Cómo (mini):**
  - Las fórmulas de `docs/16:142-149`, con pruebas.
  - `ai_weekly_budget_usd` se guarda en un solo lugar, Configuración → Marketing. Así se resuelve la contradicción entre `docs/16:176` y `:217`.
  - No se guarda ningún dato de quienes comentan.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H11 y H07.
- **Toca producción:** migración (orden seguro, regla 4) y deploy.
- **Aporta el dueño:**
  - la lista de competidores y de sus cuentas propias;
  - revisar `ai/business-profile.md`;
  - **cargar las recetas**: sin ellas, la cobertura no sirve.
- **Terminado cuando:**
  - Los outliers y la cobertura dan exactos con datos de ejemplo.
  - anon no tiene acceso.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** la captura manual es tediosa, así que el formulario tiene que ser rápido.

#### H22 · IA-C: el lote semanal

> **En código y en `main` el 2026-10-11** (PR #28, `main` `ba924a0`, migración `20261011140000` aplicada): todo lo de abajo con el proveedor simulado. El lote entra con la sesión del admin y escribe por tres RPC (`ai_log_run`, `ai_save_week`, `ai_save_script`) en vez de usar service_role. Los tres casos de `ai/eval/cases/` son sintéticos hasta que existan semanas reales. **Falta para cerrarla:** la clave de la API del dueño, la corrida real bajo el tope y la rúbrica aplicada a las tres semanas.

- **Qué es:** el lote semanal con IA (unos 0,75 USD por semana; **no está cancelado**) que redacta el resumen, las propuestas y los guiones. Los números siguen saliendo de SQL.
- **Qué se hace:**
  - `lib/ai/`: adaptador de proveedor, esquemas, resumen, propuestas, crítico y guiones.
  - El costo queda en `ai_runs`, con tope semanal y tope por llamada.
  - `npm run ai:week` para correrlo en local.
  - Un harness de evaluación con casos anonimizados en `ai/eval/cases/`.
  - El porqué de cada compra sugerida sale de una plantilla en código.
- **Cómo (mini):**
  - Modelos de `docs/16`: Opus para la síntesis, el crítico y los guiones. No se usa Haiku.
  - La salida JSON se valida con esquemas, y la IA no decide cantidades.
  - **No hay ningún endpoint de «pregúntale a la IA».**
  - `ANTHROPIC_API_KEY` vive solo en el servidor; el escáner ya la detecta (`scripts/escanear-secretos.mjs:29-31`).
  - Este módulo no se usa para traducir.
  - **Destinatario:** al proveedor de IA solo van agregados y publicaciones públicas, sin datos de clientes, comentaristas ni motorizados; por eso no figura como destinatario en la política. Si eso cambia, se nombra en la siguiente versión. Una prueba unitaria comprueba que el payload no lleva campos personales (nombre, teléfono, correo, cédula, dirección ni `billing_*`).
- **Depende de:** H21.
- **Toca producción:** no. `npm run ai:week` corre contra el Supabase local, con datos sembrados o con los casos anonimizados de `ai/eval/cases/`. Si alguna vez corre contra producción (el único `.env.local` apunta ahí), se pide permiso explícito y se borran las filas de prueba de `ai_runs` y `weekly_briefs`.
- **Aporta el dueño:** la clave de la API, con un límite de gasto puesto en la consola del proveedor, y el presupuesto semanal.
- **Terminado cuando:**
  - Hay pruebas unitarias con el proveedor simulado, incluida la del payload sin datos personales.
  - Una corrida con llamadas reales al proveedor de IA (sobre datos sembrados, no de producción) queda por debajo del tope.
  - La rúbrica se aplicó a 3 semanas de ejemplo.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Que el costo se dispare; hay tope en el código y en la consola.
  - Que el modelo invente; hay un paso de crítico y revisión humana.

#### H23 · IA-D: automatización y panel de contenido (empieza la Fase F)

> **Partida en dos el 2026-10-11.** **H23a en producción** (PR #29, `main` `f05f9ac`, migración `20261011160000` aplicada): el panel de Marketing → Contenido con el resumen, las propuestas y su evidencia, aprobar o descartar con motivo, los guiones, las compras sugeridas, el historial y el costo, leído de SQL, con su e2e. **H23b hecho el 2026-10-13** (rama `fase/h23b-ia-semanal`, migración `20261013220000`; `docs/02` y `docs/16` §8): el lote corre en la Edge Function `ai-weekly` con `pg_cron` los lunes a las 06:00 de Quito (en vez de la ruta de Vercel: la clave de la IA vive en Vault, regla S14), el dueño puede adelantarlo desde Marketing → Contenido, el aviso sale por Integraciones → Correo (DR25) al correo de Configuración → Marketing, y los guiones y las variantes se piden desde cada propuesta con cupo semanal (5 y 3). Sin clave cargada, en local corre el proveedor simulado y en producción la semana queda «fallido» con el motivo: **la clave sigue siendo del dueño** y hace falta pronto para las 8 semanas de evaluación (Fase F).

- **Qué es:** cada lunes el informe se prepara solo y el equipo lo revisa en Marketing → Contenido.
- **Qué se hace:**
  - **Cron semanal**, idempotente por semana (`unique(tenant_id, week_start)`).
  - **Panel de contenido:**
    - el resumen y las propuestas con su evidencia;
    - aprobar o descartar, con motivo;
    - los guiones de lo aprobado, con cupo semanal;
    - «pedir variante», también con cupo;
    - las compras sugeridas, el historial y el costo.
  - **Aviso** por correo.
  - **Empieza la Fase F:** 4 a 8 semanas de evaluación con datos reales.
- **Cómo (mini):**
  - El lote se dispara por un endpoint protegido con un secreto de cron, o por un job de pg_cron.
  - Todo el panel se lee de SQL.
  - El correo sale por el proveedor de DR25, el mismo que usa Supabase Auth desde la v1.1 (configurado en H04).
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H22 y H08.
- **Toca producción:** sí: cron, deploy, una migración menor (orden seguro, regla 4) y un secreto.
- **Aporta el dueño:** revisar las propuestas cada semana (es parte de la evaluación de la tesis); el correo que recibe los avisos.
- **Terminado cuando:**
  - Hay e2e del panel con datos sembrados.
  - La semana no se duplica aunque el cron corra dos veces.
  - El costo semanal medido queda bajo el tope.
  - Está en producción al menos 8 semanas antes de la defensa.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** si sale tarde, no alcanzan las 8 semanas de evaluación.

#### H24 · IA-E: fuentes oficiales (flotante)

> **Hecho el 2026-10-13** (rama `fase/h24-fuentes-oficiales`, migración `20261013230000`; `docs/02` y `docs/16` §5): recolectores sin IA para YouTube (API de datos v3) e Instagram (Business Discovery de Meta) en la Edge Function `sources-collect`, despertada por pg_cron los lunes a las 05:30 de Quito antes del lote (H23b) o desde Marketing → Competencia; los tokens se cargan en Integraciones (Vault, S14) y cada corrida queda en `source_runs`. Pruebas unitarias con respuestas grabadas y un recolector simulado para la pila local. **Pendiente del dueño:** la app de Meta verificada con su cuenta de Instagram de negocio, la clave de YouTube y la solicitud a TikTok (que sigue con captura asistida); «se recolectó una semana real» se cumple cuando haya claves. La «búsqueda web del modelo» (`docs/16:87`) se descartó: la IA solo recibe el tablero.

- **Qué es:** traer las métricas de Instagram, YouTube y TikTok por sus APIs oficiales, sin scraping.
- **Qué se hace:**
  - Recolectores sin IA:
    - Instagram Business Discovery;
    - YouTube Data API;
    - TikTok, si aprueban la solicitud académica.
  - Quitar o justificar la «búsqueda web del modelo» (`docs/16:87`).
- **Cómo (mini):**
  - Los tokens se guardan como secretos del servidor.
  - Un job semanal corre antes del lote.
  - Se respetan las cuotas de cada API.
  - **Documentos:** `docs/02`, `docs/16` y `supabase/README.md` en el mismo commit.
- **Depende de:** H21 y de las aprobaciones, cuyo trámite empieza en H01. Entra cuando lleguen, en cualquier momento después de H21.
- **Toca producción:** sí: secretos y un job, que se programa con una migración (orden seguro, regla 4).
- **Aporta el dueño:** la app de Meta verificada y la cuenta business; la clave de YouTube; la solicitud a TikTok.
- **Terminado cuando:**
  - Hay pruebas unitarias con respuestas grabadas.
  - Se recolectó una semana real.
- **Tamaño:** M · 2 sesiones, más los trámites.
- **Riesgos:** Meta o TikTok pueden tardar o negar el acceso. La captura asistida de H21 sigue funcionando igual.

### Bloque 8 · Facturación electrónica SRI (~8 sesiones)

*Prueba del dueño (P6):* emitir 5 facturas en el ambiente de pruebas del SRI (ambiente 1, con permiso; como no tienen valor tributario, se borran al terminar), cancelar una para ver su nota de crédito y revisar el RIDE en su correo. El paso a producción se hace solo con su permiso y el del contador.

#### H25 · SRI-1: emisor, numeración y clave de acceso (R14)

> **Antes de empezar:** aplicar los 8 ajustes de `docs/22` §5.0 (factura XML 1.1.0 y no 2.1.0; librería `ec-sri-invoice-signer` en el spike; categoría de IVA por plato con `tax_rate_periods`; negocio popular emite factura con IVA 0 % si quiere electrónico; correo por API HTTP; pasaporte). El detalle técnico, las fuentes y las preguntas para el contador están en `docs/22`.

- **Qué es:** preparar en la base todo lo que necesita la factura: el emisor, un punto de emisión propio para la web, una numeración sin huecos y la clave de acceso de 49 dígitos.
- **Qué se hace:**
  - **Configuración → Facturación:**
    - establecimiento y punto de emisión de la web;
    - ambiente (pruebas o producción);
    - si está obligado a llevar contabilidad, y el régimen;
    - la fecha de vencimiento del certificado (la fecha, no el certificado).
  - **En la carta:** un código SRI corto (25 caracteres como máximo) y la tarifa de IVA de cada plato.
  - **Facturas:** una tabla con una copia congelada del comprador y de los totales.
  - **Conservación:** la factura, su XML autorizado y su RIDE se guardan 7 años en un bucket privado, porque es una obligación tributaria.
  - **Documentos:**
    - decisión nueva en `docs/09`: sistema propio, que reemplaza lo dicho en `docs/17:106-108`;
    - documento nuevo `docs/22-facturacion-electronica.md`;
    - `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Cómo (mini):**
  - **Migración de tablas:**
    - `sri_establishments`, colgada de `branches` (G02: una sucursal = un establecimiento);
    - `sri_emission_points`, colgada de `cash_registers` (G02: una caja = un punto de emisión), con clave `estab` + `pto` + `ambiente` + `codDoc` y la columna `next_sequential`;
    - `electronic_invoices`:
      - `order_id` único y **sin cascade**, porque la factura debe vivir 7 años;
      - `access_key char(49)` única;
      - estados de `pendiente` a `anulada`;
      - `sri_messages`;
      - rutas a un bucket privado;
    - `electronic_invoice_lines`;
    - `menu_items.sri_code`;
    - todo con RLS solo para el admin y respetando `module_facturacion`.
  - **`prepare_invoice(order_id)`** (solo admin):
    - numera sin huecos con `select … for update` sobre la fila de su punto de emisión en `sri_emission_points` (un bloqueo por punto de emisión), en la misma transacción que crea la factura; nunca con `SEQUENCE`, que deja huecos;
    - calcula la clave de acceso con `sri_access_key_check_digit()` (módulo 11 con pesos de 2 a 7; `ruc_mod11_ok` no sirve), que tiene una gemela en TypeScript;
    - congela al comprador y los totales, porque `anonymize_old_orders` borra los `billing_*`.
  - **IVA y datos del comprador:**
    - base = precio / (1 + tarifa), con redondeo por línea (DR26);
    - comprador con tipo 04 o 05 según el largo de su identificación;
    - consumidor final: tipo 07, con `9999999999999` y el tope de monto vigente.
  - **Formas de pago:**
    - efectivo 01 y transferencia 20;
    - tarjeta de débito 16 y de crédito 19;
    - un pedido con pago `pendiente` no se factura.
  - **Datos personales y plazo** (regla 8):
    - `anonymize_old_orders` no toca `electronic_invoices` ni sus archivos durante los 7 años, porque guardarlos es una obligación legal; al vencer, un job (H27) los borra;
    - la conservación de 7 años y el bloqueo de borrado aplican solo a las facturas del ambiente 2 (producción). Las del ambiente 1 (pruebas) no tienen valor tributario y se pueden limpiar al terminar cada prueba;
    - `export_my_data` incluye las facturas del titular (sus datos y un enlace firmado al RIDE);
    - `delete_my_account` desvincula la cuenta, pero la factura se conserva hasta cumplir los 7 años, y el titular recibe ese aviso.
- **Depende de:** H07 y H14. Conviene después de H09. DR26 y DR27 deben estar resueltas.
- **Toca producción:** migración (orden seguro, regla 4) y deploy, con el módulo apagado.
- **Aporta el dueño:**
  - el régimen del RUC;
  - los códigos de establecimiento y del punto de emisión;
  - cómo distinguir al cobrar si la tarjeta es de débito o de crédito;
  - las respuestas del contador: IVA incluido, propina, débito o crédito, tope de consumidor final y **qué RUC de proveedor va en la factura con sistema propio**.
- **Terminado cuando:**
  - Los ejemplos de la ficha técnica dan el mismo dígito verificador en SQL y en TypeScript.
  - No hay huecos en la numeración aunque haya transacciones simultáneas en el mismo punto de emisión.
  - Borrar un pedido no borra su factura.
  - `verify:schema` comprueba que `anonymize_old_orders` no borra una factura de menos de 7 años, que `export_my_data` la incluye, que `delete_my_account` desvincula la cuenta, conserva `electronic_invoices` y devuelve el aviso de los 7 años, y que una factura del ambiente 1 sí se puede borrar.
  - anon no tiene acceso.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:**
  - Reglas tributarias mal entendidas. Todo se valida con la ficha técnica vigente y con el contador.
  - Si el RUC es RIMPE negocio popular, se emiten notas de venta y no facturas, y cambia el diseño.
  - El pasaporte (tipo 06) no se admite hoy (`tablas.sql:242`).

- **Hecho (2026-10-12, rama `fase/h25-sri`):** migración `20261012190000` (emisor sobre la entidad legal de G02, establecimiento por sucursal y punto de emisión por caja, `tax_rate_periods`, `menu_items.sri_code` y `tax_category`, `electronic_invoices` con copias congeladas y conservación de 7 años, `prepare_invoice` con numeración por `select … for update` y clave módulo 11, la firma en Vault con la Edge Function `sri-certificate`, `delete_my_account` y `export_my_data` con las facturas); Configuración → Facturación y «Facturar» en el pedido. Decisión D27 (`docs/09`). Pruebas: `verify:schema` §8o, `scripts/sql/verificar-sri.sql`, `sri.test.ts` y `facturacion.spec.ts`. Ambiente 1 y módulo apagado.

#### H26 · SRI-2: XML, firma y envío al ambiente de pruebas

- **Qué es:** el sistema arma el XML, lo firma con el `.p12` del restaurante, lo envía al SRI de **pruebas** y recibe la autorización, sin carga manual.
- **Qué se hace:**
  - Un spike de una sesión para decidir dónde se firma (DR28).
  - El flujo completo: XML v2.1.0 → firma XAdES-BES → recepción → autorización → el XML autorizado se guarda en el bucket privado.
  - Envío automático cuando un pedido con factura queda pagado o entregado.
  - **Cola de reintentos:** cada factura que el SRI no respondió guarda sus intentos y la hora del próximo; un job de pg_cron reintenta con espera creciente, y hay un botón «Reintentar».
  - El estado de cada factura y los mensajes del SRI se ven en el panel.
  - **CI:** al empezar la fase se habilita `edge-runtime` en la CI (hoy excluido en el paso `supabase start -x …` de `ci.yml`), para probar la firma dentro de la Edge Function.
  - **Comprobantes en cola (pendiente de H08):** con `edge-runtime` ya en la CI, una Edge Function programada con `service_role` borra los archivos de `receipt_cleanup_queue`, con su prueba. El botón del panel sigue existiendo.
- **Cómo (mini):**
  - **Dónde se firma:** en una Edge Function de Supabase que lee el `.p12` y su contraseña desde Supabase Vault (los cargó el dueño en Configuración → Facturación, H25). Si el spike falla, en una ruta Node en Vercel que los lee igual, con `service_role`.
  - **Librerías:** abiertas y probadas (por ejemplo `node-forge` y `xadesjs`), con los algoritmos que pida la ficha técnica vigente.
  - **Envío:** a los servicios SOAP offline del SRI.
  - **Resultado:** `record_invoice_result` tiene grant solo a `service_role` y está revocada a `public`, `anon` y `authenticated`.
  - **Producción:** queda bloqueada por configuración.
  - **Pruebas:** con `edge-runtime` habilitado y el `supabase/config.toml` versionado en H01, la Edge Function corre en la CI con un firmador de prueba; la lógica de firma también tiene unitarias en Node.
  - **Documentos:** `docs/02`, `docs/08`, `docs/22` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H25 y H08.
- **Toca producción:**
  - Deploy de la Edge Function, que es un camino nuevo de despliegue.
  - Secretos nuevos y una migración menor (orden seguro, regla 4).
  - Solo contra el ambiente de pruebas del SRI.
- **Aporta el dueño:** el `.p12` vigente y su contraseña, cargados por él mismo en Configuración → Facturación, **nunca por el chat**; el ambiente de pruebas habilitado en el SRI.
- **Terminado cuando:**
  - El XML valida contra el XSD.
  - La firma se verifica con un certificado de prueba que se genera dentro de la propia prueba y nunca se guarda en el repo.
  - Hay 5 facturas autorizadas en el ambiente de pruebas del SRI (consumidor final, cédula, RUC, transferencia y tarjeta), emitidas desde el Supabase local con datos sembrados y con el `.p12` cargado solo como secreto local, fuera del repo. Si se emiten desde producción, es con permiso explícito y, como son del ambiente 1, se borran al terminar (H25).
  - El reintento funciona: con el SRI simulado caído, la factura queda en la cola y se autoriza cuando vuelve.
  - La CI corre la Edge Function con `edge-runtime`.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Caídas o cambios del SRI; se mitiga con cola y reintentos.
  - Errores de firma difíciles de entender.
  - El certificado vence; habrá un aviso.

- **Hecho (2026-10-12, rama `fase/h26-sri-envio`):** migración `20261012200000` y Edge Functions `sri-invoices` (XML 1.1.0 con el XSD oficial, firma con `ec-sri-invoice-signer` y la firma de Vault, recepción y autorización por SOAP, XML en el bucket privado), `receipt-cleanup` (lo pendiente de H08) y `sri-simulado` (solo local y CI). Cola con espera creciente, despertador con pg_cron y pg_net (`jobs_dispatch`), factura automática al cobrar y estado y mensajes en el panel. La CI sirve las funciones. Pruebas: `verify:schema` §8o con el SRI simulado y `sri-xml.test.ts`. Falta, del dueño: las 5 facturas en `celcer` con su `.p12` real.

#### H27 · SRI-3: RIDE, correo, notas de crédito y paso a producción

- **Qué es:** cerrar el ciclo: el PDF llega al cliente por correo, se pueden facturar pedidos del local, anular, y pasar a producción.
- **Qué se hace:**
  - **RIDE y correo:** el RIDE en PDF y un correo automático con el XML y el PDF.
  - **Pedidos del local:** agregar datos de factura a un pedido ya creado, reenviar y descargar.
  - **Notas de crédito** (`codDoc 04`): cuando un pedido ya facturado se cancela o pasa a `reembolsada` (ese valor ya existe en el enum), el sistema prepara la nota de crédito, que el admin revisa y envía.
  - **Mis pedidos:** la factura se ve ahí, con URL firmada.
  - **Conservación:** el XML autorizado y el RIDE quedan 7 años en el bucket privado, y un job los borra al vencer (plazo de H14).
  - **Política y términos v3** (regla 8): los términos dejan de decir que la web solo recoge los datos de factura (la sección «Factura» de `legal.terms`, en `messages/es.json`) y explican la emisión electrónica, el correo con el RIDE y el plazo de 7 años. Se publican con el flujo de reaceptación y se actualiza la regla E1 de `docs/00`.
  - **CI:** al empezar la fase se habilita `mailpit` en la CI (hoy excluido en el paso `supabase start -x …` de `ci.yml`), para probar el correo del RIDE.
  - **Producción:** paso al ambiente 2 con un interruptor y la lista de control del contador.
- **Cómo (mini):**
  - **PDF:** se genera con `pdf-lib`.
  - **Correo:** sale por el proveedor de DR25 (el mismo de H04), con dominio propio y SPF y DKIM configurados.
  - **Pedidos del local:** `add_billing_to_order`, solo admin, con las mismas validaciones de cédula y RUC. La plantilla va en `messages`.
  - **Notas de crédito:** usan la misma numeración sin huecos de H25, con su propio `codDoc` en `sri_emission_points`.
  - **Registro como proveedor:** ante el SRI (Resolución NAC-DGERCGC26-00000027, código J62021002) no aplica mientras el sistema sea solo de El Ojo del Amo. Se ve en H39c.
  - **Respaldo:** el Facturador gratuito del SRI.
  - **Documentos:** `docs/02`, `docs/22` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H26 y DR2 (el dominio, para el correo; si hay dominio propio, el paso «Cambio de dominio» ya se hizo).
- **Toca producción:** sí. Migración (`add_billing_to_order`, notas de crédito y job de conservación) (orden seguro, regla 4); publicar la v3 con permiso. El cambio a producción del SRI se hace solo con permiso explícito del dueño y del contador.
- **Aporta el dueño:** el correo remitente; el visto bueno del contador; aprobar el texto v3; supervisar la primera factura real.
- **Terminado cuando:**
  - El RIDE tiene todos los campos obligatorios.
  - En la CI, `mailpit` recibe el correo con el XML y el RIDE.
  - El correo llega a Gmail y a Outlook sin caer en spam.
  - Cancelar un pedido facturado genera su nota de crédito, y hay una autorizada en pruebas.
  - `verify:schema` comprueba que el job borra solo los archivos de más de 7 años (fechas simuladas).
  - Un cliente con sesión ve la v3 para aceptarla.
  - La primera factura real se verifica en el portal del SRI.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Sin dominio propio, los correos caen en spam.
  - Un error en producción afecta a clientes reales; por eso se empieza con pocas facturas.
  - Multas por facturas mal emitidas.

- **1.ª parte hecha (2026-10-12, rama `fase/h27-sri-ride`):** migración `20261012210000`. RIDE con `pdf-lib` y correo con el XML y el RIDE (Resend si hay clave, Mailpit en local y CI; la CI ya levanta Mailpit), «Facturar» con `add_billing_to_order`, la factura en Mis pedidos con enlace firmado, purga de 7 años con `receipt-cleanup` y paso a producción con la lista de control (sin activar). Pruebas: `verify:schema` §8o, `verificar-sri.sql` y `sri-ride.test.ts`. Quedan las notas de crédito, los términos v3 (con el dueño y el abogado), DR25 con dominio propio y la primera factura real.

- **2.ª parte hecha (2026-10-12, rama `fase/h27b-notas-credito`):** migración `20261012220000`. Notas de crédito 1.1.0: cancelar o reembolsar un pedido facturado deja una solicitud (`credit_note_requests`) que el dueño emite con su motivo (`issue_credit_note`) o descarta; el número se toma al emitir (D28), por el total y sin propina, nunca a consumidor final. XML validado contra el XSD oficial, firma `signCreditNoteXml`, RIDE «NOTA DE CRÉDITO» y correo. Pruebas: `verify:schema` §8o, `verificar-sri.sql`, `sri-xml.test.ts` y `sri-ride.test.ts`. Quedan las notas parciales.

### Bloque 9 · Personalización y 3D (~9 sesiones; H30 es opcional para la tesis)

*Prueba del dueño (P6):* quitarle la cebolla y pedir queso doble en una hamburguesa y ver que el precio sale bien; abrir una hamburguesa en 3D en su celular y despiezarla.

#### H28 · Personalización por ingredientes en 2D (base de R15)

> **Hecho el 2026-10-13** (rama `fase/personalizacion`, migración `20261013200000`; `docs/02`, `docs/03`, `docs/04` y `docs/14`). Lo que quedó distinto del plan: las variantes siguen siendo variantes (DR27 es del dueño) y los alérgenos del plato siguen en `menu_item_allergens` (el selector recalcula los que quedan con los cambios); los nombres de los ingredientes se traducen con la misma `translations` de la carta, pero la etiqueta guardada en el pedido («sin Lechuga · + Huevo») va en español, como la cocina y la factura. `MenuItemForm.tsx` se partió (`MenuItemFormFields`, `MenuItemComponentsEditor`) y salió de la lista de excepciones.

- **Qué es:** quitar, agregar o duplicar ingredientes, con el precio recalculado en el servidor. Es la base del 3D y funciona sin él.
- **Qué se hace:**
  - Componentes por plato, cada uno con precio extra, alérgenos y si se puede quitar o agregar.
  - Personalización en 2D dentro de `ItemPicker`.
  - Los cambios se ven en cocina y en la descripción de la línea de la factura.
  - Las variantes (Normal, Doble, Triple) pasan a ser modificadores (DR27).
- **Cómo (mini):**
  - **Migración:** `menu_item_components`, `component_allergens` y `order_item_modifiers` (`docs/14:46-94`), con RLS.
  - **`create_order`:** recalcula el precio y valida cada modificador. Hay que leer `docs/03`.
  - **Alérgenos:** los del plato pasan a salir de sus componentes.
  - **Inventario:** el consumo se calcula por componente.
  - **Traducción:** los nombres de los componentes se traducen con H10.
  - **Editor del plato:** `MenuItemForm.tsx` (576 líneas) se parte aquí, porque sus variantes pasan a modificadores (tabla de la sección 2).
  - Respeta `module_personalizacion`.
  - **Documentos:** `docs/02`, `docs/03`, `docs/04` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H13. Conviene después de H10.
- **Toca producción:** migración que cambia `create_order` (dinero y stock), con respaldo antes (orden seguro, regla 4); deploy.
- **Aporta el dueño:** los componentes y los precios extra de las 7 hamburguesas; las recetas por componente; responder DR27 y DR29 (el recorte a las 7 hamburguesas).
- **Terminado cuando:**
  - Un precio manipulado desde el navegador se ignora, y un modificador inválido se rechaza.
  - Una e2e confirma que, sin cebolla y con queso doble, el total sale correcto.
  - `MenuItemForm.tsx` sale de la lista de excepciones.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** toca dinero y stock, así que las pruebas tienen que ser fuertes.

#### H29 · Visor 3D con vista despiezada (piloto, R15)

> **Hecho el 2026-10-13** (rama `fase/visor-3d`, migración `20261013210000`; `docs/02` y `docs/14`, sección «Lo construido»). Lo que quedó distinto del plan: la vista 2D de respaldo es la lista de ingredientes de H28 en HTML, no una ilustración por capas; `'wasm-unsafe-eval'` entró a la CSP pública con nonce (H32) y `worker-src 'self' blob:` ya estaba; el modelo se sube desde el editor del plato (parte de H30 adelantada) y cada ingrediente lleva su clave de capa; la e2e de la vista despiezada comprueba que la capa del ingrediente quitado se esconde (el cobro en el servidor ya lo prueba `personalizacion.spec`). Lighthouse y la carga en un celular de gama media quedan por medir con un modelo real: el dueño aporta los de las 7 hamburguesas (H30).

- **Qué es:** al elegir un plato, se ve en 3D, se puede girar y «despiezar». Al personalizarlo, las capas aparecen o desaparecen.
- **Qué se hace:**
  - Un visor de carga diferida, con vista despiezada animada y capas conectadas a H28.
  - Una vista 2D de respaldo siempre disponible: sin WebGL o en celulares lentos.
  - Con movimiento reducido (`prefers-reduced-motion`), una vista despiezada **estática**, sin animación.
  - **Piloto con una sola hamburguesa**, para validar todo el proceso antes de modelar la carta. Alcance según DR29: el 3D y la vista despiezada son primero para las 7 hamburguesas; los otros 52 platos siguen con su foto.
- **Cómo (mini):**
  - React Three Fiber y drei.
  - GLB con Draco, de 1,5 MB y 50 mil triángulos como máximo.
  - El decodificador de Draco se sirve desde `/public`, sin CDN externo. En `lib/csp.ts` se agregan a la CSP pública `worker-src 'self' blob:` (Draco crea sus workers desde un Blob) y, si usa WASM, `'wasm-unsafe-eval'`. Si H32 ya salió, se suman a la política con nonce.
  - Tabla `menu_item_models`, con RLS y policies explícitas (la de lectura pública usa `current_tenant_id()`, que conserva su grant a anon: regla 2), y un bucket público de solo lectura para los modelos.
  - Toda la información del plato también está en HTML.
  - **Documentos:** `docs/02`, `docs/14` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H28.
- **Toca producción:** migración pequeña y bucket nuevo (orden seguro, regla 4); deploy.
- **Aporta el dueño:** los modelos, hechos por él con herramientas de GPT (ajuste del 2026-10-09), con este formato: un archivo GLB por plato, **una malla por ingrediente** con nombre (`pan_arriba`, `carne`, `queso`, `lechuga`…) para poder despiezarlo, 1,5 MB y 50 mil triángulos como máximo, texturas de 1024 px; y las fotos de referencia del plato.
- **Terminado cuando:**
  - Una e2e confirma que el visor carga o cae a la vista 2D.
  - Una e2e abre la vista despiezada, quita y agrega un componente, y comprueba que `create_order` cobra el precio del servidor.
  - Con `prefers-reduced-motion`, la e2e ve la vista despiezada estática.
  - La e2e de cabeceras confirma que el decodificador de Draco carga con la CSP pública.
  - `verify:schema` comprueba que anon solo lee `menu_item_models` y no puede escribir.
  - Lighthouse de `/menu` no baja más de 5 puntos.
  - Carga en menos de 3 segundos en un celular de gama media.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:**
  - Rendimiento en celulares.
  - Las fotos no son modelos 3D: hace falta tiempo de modelado.

#### H30 · Modelos de la carta y editor del panel (opcional para la tesis)

- **Qué es:** tener las 7 hamburguesas en 3D y un editor para que el admin gestione los componentes y los modelos. Para la tesis basta el piloto de H29; esta fase depende del contenido (imágenes y modelador) y no bloquea la defensa.
- **Qué se hace:**
  - Biblioteca de capas reutilizables en Blender (pan, carne, queso…) y las 7 hamburguesas.
  - Editor de componentes, precios, alérgenos y orden de las capas.
  - Subida de GLB con límite de tamaño.
  - Los otros 52 platos siguen con su foto (y con la personalización 2D de H28 donde tenga sentido), salvo que el dueño mande más imágenes y haya quién modele (DR29).
- **Cómo (mini):**
  - Las capas se combinan por plato.
  - Policy de Storage solo para el admin, en una migración.
  - El tamaño se valida en el cliente y en el servidor.
  - Pasar de imagen a 3D con modelos abiertos queda solo como experimento.
  - **Documentos:** `docs/02`, `docs/14` y `supabase/README.md` en el mismo commit.
- **Depende de:** H29 y de las imágenes del dueño.
- **Toca producción:** deploy, policy de Storage (orden seguro, regla 4) y archivos en Storage.
- **Aporta el dueño:** las imágenes; el visto bueno de cada modelo; quién modela.
- **Terminado cuando:**
  - Los 7 platos tienen 3D y 2D, y el dueño probó el editor.
  - La e2e de H29 (vista despiezada, quitar y agregar un componente, precio del servidor y vista estática con movimiento reducido) pasa con cada una de las 7 hamburguesas.
  - `verify:schema` comprueba que solo el admin puede subir modelos.
- **Tamaño:** L · 3 sesiones, más el tiempo de modelado.
- **Riesgos:** depende del calendario de las imágenes y del modelador.

### Bloque 10 · Calidad: resto de la Fase 5 y Fase 6 (~9 sesiones)

*Prueba del dueño (P6):* recorrer todo el panel, en móvil y en escritorio; smoke test general después de aplicar los nonces.

#### H31a · Finanzas en piezas (resto de la Fase 5)

> **Primera pieza en producción el 2026-10-11** (PR #30, `main` `d75f718`; las 245 cifras visibles de Finanzas, idénticas antes y después): pruebas de caracterización de `lib/finance` y el archivo partido en dos módulos puros (621 → 217 líneas, fuera de las excepciones). **Segunda pieza en producción** (PR #31, `main` `ea46e72`; texto de Finanzas idéntico antes y después): `finanzas/page.tsx` 651 → 70 líneas, cuentas en `lib/finance-summary-pure.ts`, textos en `admin.finance.summary`. **Piezas 3 y 4 en producción** (PR #32, `main` `64f74e6`, migración `20261011180000`; los 26 modales comparados en producción antes y después: iguales donde no había corte, y los rangos largos ahora cuadran con su tarjeta): los dos modales piden `finance_range_breakdown` y `finance_day_detail` (sin el tope de 500 filas del desglose), usan la ventana accesible, tienen sus textos en `admin.finance.modal` y quedan en 57 y 36 líneas; los cuatro archivos salieron de las excepciones. Detalle en `docs/10`.

- **Qué es:** partir la parte de finanzas del panel y sacar sus consultas del navegador. Es la mitad más delicada del criterio de la Fase 5.
- **Qué se hace:**
  - Partir, según la tabla de la sección 2:
    - `finanzas/page.tsx` (641) y `lib/finance.ts` (615);
    - `RangeBreakdownModal` (474) y `DayDetailModal` (450).
  - `lib/services/{finance,expenses}.ts`.
  - Los modales de finanzas pasan a usar RPC en vez de `select("*")`, que hoy tiene el tope de 1000 filas.
  - Helpers de fecha de Ecuador en gastos.
  - Si DR4 = por partes, los textos de cada archivo pasan a `admin.*` al partirlo.
- **Cómo (mini):**
  - Primero, pruebas unitarias de `lib/finance`.
  - **Migración** con las RPC de los modales: `SECURITY DEFINER`, `search_path` fijo, `is_admin()` dentro, revocadas a `public` y `anon`, y con respuesta `{ok,error,message}`.
  - Una pieza por commit, con e2e antes y después.
  - **Documentos:** `docs/02`, `docs/05` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H05 (los modales ya filtran el hogar).
- **Toca producción:** migración con las RPC de los modales (orden seguro, regla 4) y deploy.
- **Aporta el dueño:** recorrer Finanzas y comparar con sus cifras.
- **Terminado cuando:**
  - Hay pruebas unitarias de `lib/finance`, escritas antes de partirlo.
  - Los cuatro archivos quedan en 300 líneas o menos y salen de la lista de excepciones.
  - Con datos sembrados, un rango largo muestra más de 1000 filas en los modales.
  - `verify:schema` comprueba que anon y un cliente reciben un rechazo en las RPC nuevas.
  - Las e2e están en verde.
  - Pasan check y build.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** regresiones en finanzas. Se mitiga con las pruebas unitarias primero.

#### H31b · Resto del panel en piezas (cierre de la Fase 5)

> **Primera pieza, Inventario, en producción** (PR #33, `main` `fb2b3c9`, sin migración; texto de la pantalla idéntico antes y después salvo el espacio en los porcentajes): `ProductionPanel` (485) e `InventoryRow` (335) partidos en `components/admin/inventory/` y fuera de las excepciones; reglas en `lib/inventory-pure.ts`, lectura en `lib/inventory.ts`, escrituras en `lib/services/inventory.ts`; textos en `admin.inventory`; e2e `inventario.spec.ts` antes y después. **Segunda pieza, la carta, en producción** (PR #34, `main` `30dcf1b`; carta, portada y Menú del panel idénticos antes y después): `lib/menu-catalog.ts` 412 → 55 líneas; la carta de respaldo pasa a `lib/menu-fallback.ts` con sus datos en `menu-fallback.json`, idéntica plato por plato a la anterior y comprobada contra el seed por `menu-respaldo.test.ts`. **Tercera pieza, el seguimiento, en producción** (PR #35, `main` `7210e15`; pedido de invitado de prueba seguido y borrado en producción): `OrderTracker` 441 → 34 líneas con `useTrackedOrder`, `lib/tracking-steps-pure.ts` y `components/public/tracking/`; e2e `seguimiento.spec.ts` antes y después; solo queda `MenuItemForm` (H28) en las excepciones. **Cuarta pieza, Configuración, en producción** (PR #36, `main` `16b1930`; texto y valores de las nueve páginas idénticos antes y después): sin llamadas a Supabase en sus páginas ni formularios (`lib/settings.ts`, `lib/services/settings.ts`); quedan 44 en 22 archivos. **Quinta pieza, datos personales, en producción** (PR #37, `main` `ab27f8e`; Datos personales idéntico antes y después): Datos personales, «Mi cuenta» y «Mis pedidos» sin llamadas (`lib/personal-data.ts`, `lib/my-account.ts`, `lib/services/{retention,account}.ts`); quedan 28 en 18 archivos. **Sexta pieza, Gastos y Menú, en producción** (PR #38, `main` `eec45d5`; Gastos y Menú idénticos antes y después): sin llamadas en Gastos ni en Menú (`lib/services/{expenses,menu}.ts`, `loadAdminMenu`); e2e `gastos-menu.spec.ts`; quedan 15 en 10 archivos. **Séptima pieza, Marketing y el resto del panel, en producción** (PR #39, `main` `2bf7be4`; pantallas idénticas antes y después, pedidos de prueba creados y borrados): ya no queda ninguna llamada en `components/` ni en `app/`; `sin-supabase-en-pantalla.test.ts` lo exige. Faltan los `eslint-disable`, `BUSINESS` y el JSDoc. **Octava pieza, cierre, en producción** (PR #40, `main` `e071e4f`): sin `eslint-disable` en `components/` ni `app/` y JSDoc en todo `lib/` (con prueba). **H31b completa** salvo `MenuItemForm` (lo parte H28) y quitar `BUSINESS`, que espera la decisión DR43 del dueño. Medido al empezar: unas 90 llamadas `.from(`/`.rpc(` en unos 48 archivos de `components/` y `app/`, más de lo que estimaba el tamaño M.

- **Qué es:** terminar el criterio de la Fase 5: ningún archivo de más de 300 líneas y ninguna llamada a Supabase dentro de los componentes.
- **Qué se hace:**
  - Partir lo que queda de la tabla de la sección 2:
    - `ProductionPanel` (477) e `InventoryRow` (326);
    - `lib/menu-catalog.ts` (412);
    - `OrderTracker` (418), si H17 no lo partió.
  - `lib/services/{inventory,menu}.ts`.
  - Quitar el `eslint-disable` de `OrderNotifications.tsx:147`.
  - Quitar `BUSINESS` de `lib/legal.ts`, el respaldo de H07, si ya se comprobó en producción que `get_public_business_profile()` responde.
  - JSDoc en `lib/`.
  - Si DR4 = por partes, los textos de cada archivo pasan a `admin.*` al partirlo.
- **Cómo (mini):**
  - Una pieza por commit, con e2e antes y después.
  - Al terminar, `max-lines` queda sin excepciones; los archivos generados siguen fuera por `ignores`.
- **Depende de:** H17 y H31a. Conviene después de H28 (`MenuItemForm` ya partido).
- **Toca producción:** deploy sin migración.
- **Aporta el dueño:** recorrer el panel completo.
- **Terminado cuando:**
  - `grep -rnE "\.(from|rpc)\(" components app | grep -v "Array\.from"` no devuelve nada. El patrón `.from(` solo no sirve, porque también encuentra `Array.from(`, que hoy se usa en 8 archivos.
  - La lista de excepciones de `max-lines` está vacía.
  - `grep -rn "eslint-disable" components app` no devuelve nada.
  - Las e2e están en verde.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** regresiones en producción y en inventario. Se mitiga con las e2e antes y después de cada pieza.

#### H32 · CSP con nonces (Fase 5)

> **Primer paso, modo informe** (rama `fase/h32-csp-nonces-informe`, sin migración): nonce por petición en `proxy.ts`, la política con `'nonce-…' 'strict-dynamic'` como `Content-Security-Policy-Report-Only` (la obligatoria no cambia), el nonce en el script del tema, y colector propio `POST /api/csp-report` hacia los registros de Vercel (DR8 sin cuenta), con límites de tamaño y cantidad. La e2e `csp.spec.ts` recorre cinco páginas públicas y cinco del panel sin ninguna violación. De paso, el Realtime del Supabase local (`http` → `ws`) ya no queda bloqueado por la CSP. En producción los scripts de Next salieron sin nonce: en Vercel la CSP obligatoria de `next.config.ts` reemplaza la de la petición (vercel/next.js#99360, confirmado con un diagnóstico temporal, PR #43), así que la semana en modo informe no se podía hacer. **Segundo paso** (rama `fase/h32-csp-obligatoria`): la política con nonce pasa a ser la obligatoria, puesta por el proxy en la petición y en la respuesta; `next.config.ts` deja de mandar CSP a las páginas (decisión D26). **En producción** desde `main` `8e9d492` (PR #44, 2026-10-11): todos los scripts con nonce y ninguna violación en quince pantallas; H32 completa.

- **Qué es:** quitar `'unsafe-inline'` de `script-src` cuando ya se conocen las fuentes de seguridad de la CSP: traducción (H10), mapas (H15) y Sentry. El 3D no la bloquea: H29 suma sus fuentes a `lib/csp.ts`, antes o después de esta fase.
- **Qué se hace:**
  - Un nonce por petición: `script-src 'self' 'nonce-…' 'strict-dynamic'`.
  - `style-src` mantiene `'unsafe-inline'`, porque framer-motion, Recharts y sonner lo necesitan.
  - Una política por tipo de ruta, generada desde `lib/csp.ts`.
  - Primero se publica como `Report-Only` durante una semana y después se hace obligatoria.
  - **Colector de informes** para el Report-Only: el endpoint de seguridad (CSP) de Sentry si DR8 = sí; si no, un route handler propio con límite de peticiones. Queda documentado en `docs/08`.
- **Cómo (mini):**
  - `proxy.ts` (o `middleware.ts`) genera el nonce y lo pasa en `NextResponse.next({ request })` y en las redirecciones que arma `updateSession` (`NextResponse.redirect`).
  - La cabecera CSP deja de salir de `headers()` en `next.config.ts` y la pone el proxy en cada petición, con `lib/csp.ts`.
  - El script inline del tema en `app/layout.tsx` lleva el nonce o un hash.
  - El JSON-LD no lo necesita, porque no se ejecuta.
- **Depende de:** H06, H10 y H15. Conviene después de H31. **No** depende de H29.
- **Toca producción:** deploy en dos pasos: Report-Only y luego obligatoria. Sin migración.
- **Aporta el dueño:** el smoke test general después de aplicarla.
- **Terminado cuando:**
  - `smoke.spec.ts` exige `nonce-` y que no haya `'unsafe-inline'` en `script-src`.
  - Mapas, traducción y Sentry siguen funcionando; si H29 ya salió, también el 3D.
  - El colector recibe los informes y, tras la semana de Report-Only, no muestra violaciones.
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** romper scripts en producción. Por eso va primero en Report-Only.

#### H33 · Accesibilidad y rendimiento (Fase 6)

- **Qué es:** cumplir WCAG 2.1 AA y que la web y el panel carguen rápido.
- **Qué se hace:** las tareas A11Y-01 a 05 y PERF-04 a 09 de `docs/12:238-249`:
  - **Contraste y estados:**
    - contraste del dorado de 4,5:1 o más, y badges con tokens del tema;
    - `aria-pressed`, `aria-checked` y labels en los formularios.
  - **Movimiento:**
    - `prefers-reduced-motion` y pausa de la marquesina;
    - el `h1` del hero visible sin JavaScript (pendiente de H02, según DR30).
  - **Carga:**
    - `next/dynamic` para Recharts y `motion` importado por partes;
    - carta en caché, con la clave por idioma; las páginas que dependen de la cookie de idioma siguen siendo dinámicas por petición (H03);
    - solo los namespaces de mensajes que usa cada página.
  - **Panel:** paginación y columnas explícitas en los listados, y realtime que actualiza la fila en vez de recargar todo.
- **Cómo (mini):**
  - Lighthouse y axe en la CI.
  - El `Dialog` base de H04 ya está en uso.
  - La regla F2 entra en `docs/00`, y E7 (que ya existe) pasa a cumplida.
- **Depende de:** H04. Conviene después de H31 y H20 (gráficas).
- **Toca producción:** deploy.
- **Aporta el dueño:** aprobar los cambios visuales mínimos (DR30).
- **Terminado cuando:**
  - Lighthouse de accesibilidad da 90 o más en `/`, `/menu`, `/pedido` y `/admin/ordenes`.
  - `/admin/finanzas` carga menos de 250 kB de JavaScript inicial.
  - Una e2e pide `/menu` con la cookie en inglés y luego sin cookie, y cada una recibe su idioma (la caché no mezcla idiomas).
  - Pasan check y build.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** cambios visuales que el dueño no quiere. Se le muestran antes.

> **Primera pieza, JavaScript inicial** (rama `fase/h33-js-inicial`, sin cambios visuales): Recharts y los modales de Finanzas con `next/dynamic`; Framer Motion con `LazyMotion` (`m.*`, funciones aparte) y `MotionConfig reducedMotion="user"`; el cliente de Supabase a pedido (`loadBrowserClient`); `lib/errors.ts` y la página de error global sin los `messages/*.json` enteros. `/admin/finanzas` baja de 505 a 236 kB (gzip) y la portada de 381 a 243; la e2e `rendimiento.spec.ts` fija los topes. **En producción** desde `main` `04df65b` (PR #45, 2026-10-11), con las mismas cifras.

> **Segunda pieza, accesibilidad sin cambios visuales** (rama `fase/h33-accesibilidad`): `aria-pressed` en los botones que eligen una opción, `aria-current` en los menús y en el paso del seguimiento, etiqueta en el selector de día de Órdenes (y su texto traducido), el logo del panel sin un `aria-label` distinto de lo que se ve, títulos del pie en orden y la marca de agua de la portada como decoración CSS. axe-core corre en la CI (`accesibilidad.spec.ts`, WCAG 2.1 A/AA, dos temas). Lighthouse medido en producción antes de esta pieza: accesibilidad 91 en `/`, 92 en `/menu`, `/pedido` y `/admin/ordenes` (criterio ≥ 90 ✅). **Lo visual queda para DR30**, ya con la lista exacta: en el tema claro, el dorado `#a97a1f` con texto crema da 3,42:1 (botones, títulos y enlaces) y los grises `text-ojo-cream/50` y `/60` dan 3,28:1 y 4,47:1 (se pide 4,5:1); los enlaces dentro de un texto necesitan subrayado; Privacidad y Términos en el pie miden 16 px de alto (se piden 24); y el `h1` visible sin JavaScript. **En producción** desde `main` `f95125a` (PR #46, 2026-10-11): Lighthouse 92 en `/`, `/menu` y `/pedido`, 96 en `/admin/ordenes`.

> **Tercera pieza, carta en caché** (rama `fase/h33-carta-cache`, PERF-04): la carta pública se lee con la clave pública y sin cookies, con `fetch` etiquetado `menu` (60 s), sin traducir; cada petición la pasa a su idioma. Las escrituras de la carta en el panel llaman a `refreshPublicMenu()` (`app/actions/menu.ts`, `updateTag`). Se quita el `revalidate = 60` de `/menu` y `/pedido`, que no hacía nada (la cookie de idioma las vuelve dinámicas). Una e2e pide `/menu` en inglés, sin cookie y otra vez en inglés; `gastos-menu.spec.ts` comprueba que el plato nuevo aparece y el oculto desaparece enseguida (un control negativo sin la invalidación la hace fallar). **En producción** desde `main` `56d735c` (PR #47, 2026-10-11), comprobado en Vercel con un plato de prueba creado, ocultado y borrado.

> **Cuarta pieza, listas del panel** (rama `fase/h33-listas-panel`, PERF-05, -06 y -09): Órdenes filtra la pestaña en la consulta, pagina de a 50 por `created_at` (`?antes=`, «Ver órdenes más antiguas»), pide columnas explícitas y cuenta «Activas», «Sin pagar», «Ingresos hoy» y «Pagadas hoy» en la base (antes, sobre los últimos 200 pedidos: con ~1 800 en producción podían mentir). Gastos → Stock cuenta sus compras y suma el mes en la base. Realtime deja de escuchar `order_items` y comparte con las tarjetas un solo refresco por ráfaga (antes, dos por cambio). La cabecera y los filtros de Órdenes, traducidos (`admin.orders`). El inicio del panel (PERF-09) ya estaba resuelto desde H31b. **En producción** desde `main` `6f90b26` (PR #48, 2026-10-11): «Activas» y «Sin pagar» pasaron de 40 y 9 a 340 y 44, lo que dice la base. **H33 queda completa salvo DR30** (lo visual) y los mensajes por página. Quedan: carta en caché por idioma (PERF-04), mensajes por página, listas del panel (PERF-05, -06, -09), estados `aria-*`, etiquetas, axe y Lighthouse; y, con el visto bueno del dueño (DR30), el contraste del dorado y el `h1` visible sin JavaScript.

### Bloque 11 · Multi-tenant y finanzas avanzadas (~22 sesiones)

> - **Actualización del 2026-10-09:** el dueño decidió **vender** el sistema (DR31), así que H37–H39 dejan de ser condicionales. Las tablas de Gerencia y RRHH (G02 en adelante) nacen con `tenant_id` (regla 13) y H37 solo migra las viejas. Las finanzas avanzadas (H34–H36) siguen según DR1.
> - `docs/18` y `docs/19`, ya presentados al tutor, ponen la plataforma replicable (multi-tenant) y las finanzas avanzadas entre los objetivos y en el alcance mínimo defendible. Si el tutor los mantiene (DR1), este bloque deja de ser condicional y hay que volver a contar las sesiones del camino de la tesis.
> - Mitigación que ya está en el plan: desde H07, toda tabla nueva nace con `tenant_id` y con policies por negocio (regla 13), así que H37 solo migra las tablas viejas.

*Prueba del dueño (P6):*
- Revisar el margen de 3 platos con sus propios números.
- Crear un segundo negocio de prueba y confirmar que no ve nada de El Ojo del Amo. Se hace en el Supabase local con datos sembrados, porque un preview usa la base de producción (regla 10). En producción, o en un preview, solo con permiso explícito y un script de limpieza, o con un proyecto de pruebas aparte.

#### H34 · Finanzas 1: movimientos de inventario y costo promedio (`docs/17`)

> **Hecho el 2026-10-13** (rama `fase/finanzas-1`, migración `20261013180000`; `docs/02`, `docs/04`, `docs/17` y `docs/36`). Lo que quedó distinto del plan: la migración es una sola (crea el libro, abre cada insumo con stock al último precio de compra y cambia las puertas en el mismo paso), y el consumo por componente llega con H28 (las recetas siguen siendo por plato). El conteo físico inicial lo hace el dueño con los ajustes con motivo.

- **Qué es:** registrar cada entrada y salida de inventario con su costo.
- **Qué se hace:**
  - `inventory_movements` (compra, venta, ajuste, merma y devolución) y costo promedio ponderado.
  - `inventory_items.quantity` pasa a ser una caché del saldo.
  - La RPC `delete_purchase` de H05 pasa a registrar también su movimiento inverso.
  - El consumo incluye los modificadores de H28.
- **Cómo (mini):**
  - Seguir `docs/17:29-49` y leer `docs/03` y `docs/04`.
  - `inventory_movements` nace con RLS, policies explícitas y `tenant_id` (regla 13).
  - Migración en dos pasos: primero crear y llenar, después cambiar las lecturas. Con respaldo antes.
  - **Documentos:** `docs/02`, `docs/04`, `docs/17` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H05 y H28, y de que las recetas estén cargadas.
- **Toca producción:** migración que mueve saldos de inventario (riesgo alto), con respaldo (orden seguro, regla 4), y deploy.
- **Aporta el dueño:** las recetas completas y un conteo físico inicial del inventario.
- **Terminado cuando:**
  - El saldo de cada insumo es igual a la suma de sus movimientos.
  - El costo promedio da bien en casos de libro.
  - `verify:schema` comprueba que anon y un cliente no leen `inventory_movements`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** un saldo inicial mal tomado; descuadres al migrar.

#### H35 · Finanzas 2: resultados y proyecciones

> **Hecho el 2026-10-13** (rama `fase/finanzas-2`, migración `20261013190000`; `docs/02`, `docs/05` y `docs/38`). Lo que quedó distinto del plan: en vez de vistas con `security_invoker` y materializadas con pg_cron, son RPC de solo lectura (`finance_pnl`, `finance_dish_margin`, `finance_cashflow`, `finance_budget_report`, `finance_projection`, `finance_household`) guardadas por `finance_guard`, porque `finance.view` no es RLS de las tablas base y porque con el volumen de un restaurante se calculan al vuelo en menos de un segundo; `budgets` se llama `finance_budgets`. El IVA usa `sri_tax_rate` por línea y día (la regla de la factura) y el costo de ventas sale de los movimientos de H34.

- **Qué es:** las vistas que responden «¿cuánto gano de verdad?».
- **Qué se hace:**
  - `v_pnl_monthly`, `v_dish_margin`, `v_cashflow_daily` y `budgets`.
  - Punto de equilibrio y proyección por día de la semana, reutilizando H11.
  - El IVA usa el cálculo de H25, sin duplicar la regla.
  - La línea de envíos sale de `driver_cost` (H17).
- **Cómo (mini):**
  - Vistas SQL con `WITH (security_invoker = true)` (regla 2).
  - Las materializadas se refrescan con pg_cron, con `revoke select … from anon, authenticated`, y se leen solo por una RPC de admin.
  - `budgets` nace con RLS, policies explícitas y `tenant_id` (regla 13).
  - **Documentos:** `docs/02`, `docs/05`, `docs/17` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H34, H25, H17 y H08 (el refresco de las vistas materializadas es un job de pg_cron).
- **Toca producción:** migración (orden seguro, regla 4) y deploy.
- **Aporta el dueño:** los presupuestos mensuales.
- **Terminado cuando:**
  - Un mes de ejemplo cuadra a mano y con el contador.
  - `verify:schema` comprueba que anon y un cliente no obtienen nada de las vistas ni de `budgets`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** definiciones contables discutibles. Se validan con el contador.

#### H36 · Finanzas 3: pantallas, exportación y hogar

> **Hecho el 2026-10-13** (rama `fase/finanzas-2`): Finanzas → Resultados, Platos, Flujo de caja, Presupuesto, Proyección y Hogar (`app/admin/(panel)/finanzas/*`, `components/admin/finance/advanced/*`), cada una con su CSV y el gráfico de barras con carga diferida en el flujo; el documento de cálculo es `docs/38`. La e2e `finanzas-avanzadas.spec` recorre las seis pantallas y guarda un presupuesto; las cifras de 3 platos las reconoce el dueño en su revisión.

- **Qué es:** el panel de finanzas avanzado.
- **Qué se hace:**
  - 5 pantallas y exportación.
  - Vista del hogar del dueño: gastos más compras del hogar (H05).
  - Documento de cálculo para el anexo de la tesis.
- **Cómo (mini):** componentes de 300 líneas o menos y Recharts con carga diferida.
- **Depende de:** H35.
- **Toca producción:** deploy.
- **Aporta el dueño:** revisar las pantallas con sus propios números.
- **Terminado cuando:** hay e2e de las 5 pantallas y el dueño reconoce las cifras de 3 platos.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** que el alcance crezca sin control; cifras que el dueño no reconoce.

#### H37a · Multi-tenant 1a: `tenant_id`, relleno e índices (`docs/13`)

- **Qué es:** que cada fila de las tablas viejas sepa de qué negocio es. Es el paso «expand»: agrega, sin cambiar todavía quién ve qué.
- **Qué se hace:**
  - **Inventario al empezar**, sacado del catálogo (`pg_tables` y `storage.policies`), no de `docs/13`: hoy son 15 tablas, no 12 (las 12 de `tablas.sql` más `app_settings`, `rate_limits` y `payment_settings`), más las policies de Storage. Las tablas nacidas desde H07 ya tienen `tenant_id` y policies por negocio (regla 13).
  - Decidir si `rate_limits` es global o por negocio. `payment_settings` guarda datos bancarios y **no** puede quedar compartida.
  - `tenant_id` en las tablas viejas: se agrega con valor por defecto, se rellena con el negocio actual y después pasa a `not null`.
  - Índices `(tenant_id, …)`.
- **Cómo (mini):**
  - Se apoya en la base mínima de H07.
  - Migración «expand», idempotente, que no cambia ninguna policy.
  - **Documentos:** `docs/02`, `docs/13` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H07 (DR12) y DR31.
- **Toca producción:** migración grande, con respaldo y ventana de mantenimiento (orden seguro, regla 4); como solo agrega, va antes del deploy.
- **Aporta el dueño:** responder DR31.
- **Terminado cuando:**
  - El inventario de tablas y policies está escrito en `docs/13`.
  - Todas las filas tienen `tenant_id` y los índices existen.
  - Las e2e siguen en verde sin cambios.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** olvidar una tabla o una policy de Storage; por eso el inventario sale del catálogo.

#### H37b · Multi-tenant 1b: policies, RPC y prueba con dos negocios

- **Qué es:** que la base haga cumplir el aislamiento entre negocios. Es el paso de endurecimiento.
- **Qué se hace:**
  - `current_tenant_id()` pasa a leer el claim del JWT. Sin claim (el visitante anónimo de la web pública), devuelve el negocio por defecto hasta H39a, y después el negocio del slug que fija el proxy. Así la carta, que `lib/menu-loader.ts` lee como anon, no queda en 0 filas ni cae en silencio al catálogo estático (`FALLBACK_MENU`). Desde ese momento, las tablas nacidas desde H07 quedan aisladas solas.
  - Policies por negocio en las tablas viejas y en las de Storage.
  - Las RPC sacan el negocio del JWT o del slug, nunca de un parámetro.
- **Cómo (mini):**
  - Como las funciones de configuración de H07 son la única puerta de entrada, se cambian en un solo lugar.
  - Migración de endurecimiento, que va después del deploy.
  - **Documentos:** `docs/02`, `docs/06`, `docs/13` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H37a.
- **Toca producción:** la migración que reescribe la RLS, con respaldo y ventana de mantenimiento (orden seguro, regla 4).
- **Aporta el dueño:** nada.
- **Terminado cuando:**
  - `verify:schema`, con dos negocios sembrados en el Supabase local, demuestra aislamiento total en todas las tablas, policies de Storage y RPC.
  - Una e2e, como anon y después de H37b, carga `/menu` desde la base y no desde el catálogo estático (con un plato sembrado que no existe en `FALLBACK_MENU`).
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** fugas de datos entre negocios; regresiones generales.

#### H38 · Multi-tenant 2: cuentas, roles y alta de negocios

- **Qué es:** que cada negocio tenga sus propios usuarios y roles.
- **Qué se hace:**
  - Claim `app_metadata.tenant_id` mediante un Auth Hook.
  - Roles owner, admin, marketing y cocina.
  - Un alta que crea el negocio y su primer owner.
  - Selector de negocio para el super-admin.
  - **Cédula de facturación:** el rol marketing no lee `billing_*`; se usan privilegios por columna o vistas (regla 8).
- **Cómo (mini):**
  - Seguir `docs/13:83-89`. El usuario no puede editar su claim.
  - **Auth Hook** (regla 2): se versiona en `supabase/config.toml`, con `grant execute` solo a `supabase_auth_admin`; activarlo en producción es un paso manual, documentado en `docs/08` y hecho con permiso.
  - Las RPC nuevas devuelven `{ok,error,message}` y el cliente revisa los dos.
  - **Documentos:** `docs/02`, `docs/06`, `docs/08` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H37.
- **Toca producción:** migración (orden seguro, regla 4), activar el Auth Hook con permiso y deploy.
- **Aporta el dueño:** nada.
- **Terminado cuando:**
  - Hay e2e del alta y de los permisos por rol, y ningún rol puede subir sus privilegios.
  - `verify:schema` comprueba que el rol marketing no lee `billing_id`.
  - El Auth Hook corre en la CI con el `config.toml` del repo.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** escalada de privilegios.

#### H39a · Multi-tenant 3a: web y módulos por negocio

- **Qué es:** que cada negocio tenga su propia web, marca y módulos.
- **Qué se hace:**
  - **Rutas:** por slug en la ruta. Los subdominios por negocio solo si hay dominio propio con comodín en Vercel (DR2); con `vercel.app` no se puede.
  - Marca propia en una columna nueva `tenants.theme`.
  - Módulos por negocio: los interruptores de H14, que hoy son globales, pasan a tener `tenant_id`.
  - **Panel:** traducción completa, si DR4 no la cubrió.
- **Cómo (mini):**
  - Seguir `docs/13:97-103`.
  - **Migración:** `tenants.theme` y los interruptores por negocio, con RLS y policies por negocio.
  - **Documentos:** `docs/02`, `docs/13` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H38 y H14. Para subdominios, DR2 y el paso «Cambio de dominio».
- **Toca producción:** migración (orden seguro, regla 4), deploy, y DNS solo si hay subdominios.
- **Aporta el dueño:** la decisión comercial.
- **Terminado cuando:**
  - Hay dos webs de prueba con marca y módulos distintos, en el Supabase local con datos sembrados (un preview usa la base de producción: regla 10).
  - `verify:schema` comprueba que un negocio no lee ni cambia el tema ni los interruptores de otro.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** que la marca de un negocio se filtre en la web de otro por la caché; la caché lleva el negocio en la clave.

#### H39b · Multi-tenant 3b: SRI por negocio

- **Qué es:** que cada negocio facture con su propio emisor.
- **Qué se hace:** certificado, establecimiento y punto de emisión por negocio, con la misma numeración sin huecos de H25.
- **Cómo (mini):** el `.p12` de cada negocio se carga desde su Configuración → Facturación y vive cifrado en Supabase Vault, nunca en una tabla en claro ni en Storage (regla 11). **Documentos:** `docs/02`, `docs/22` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** H38 y H27.
- **Toca producción:** migración (orden seguro, regla 4) y secretos nuevos.
- **Aporta el dueño:** el contador.
- **Terminado cuando:**
  - Un negocio de prueba no tiene un `.p12` real, así que se prueba con un segundo punto de emisión del mismo RUC o con un firmador simulado en la CI.
  - La prueba real se hace con un solo certificado, en el ambiente de pruebas del SRI.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** mezclar certificados o numeraciones entre negocios.

#### H39c · Multi-tenant 3c: lo legal y comercial de vender

- **Qué es:** que vender el sistema sea legal.
- **Qué se hace:**
  - Contrato de encargo del tratamiento de datos (LOPDP).
  - **Registro como proveedor ante el SRI (Resolución NAC-DGERCGC26-00000027, código J62021002), solo si se vende**, a confirmar con el contador.
  - Cobro de la suscripción (`tenants.plan`).
  - **Analítica entre negocios:** solo anonimizada.
- **Cómo (mini):** los textos legales nuevos van en `messages`; `tenants.plan` limita los módulos de cada negocio. **Documentos:** `docs/02`, `docs/13` y `supabase/README.md` si cambia el esquema.
- **Depende de:** H39a y H39b.
- **Toca producción:** deploy y, si cambia el esquema, migración (orden seguro, regla 4).
- **Aporta el dueño:** la decisión comercial; el contador y un abogado.
- **Terminado cuando:** el contrato está revisado por el abogado y, si se vende, el registro como proveedor está hecho.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** obligaciones legales nuevas.

### Bloque 11b · RRHH y nómina, módulo vendible (R24–R28, R32; ~21 sesiones)

> Lo pidió el dueño pensando en vender el sistema a negocios con personal (R31). El Ojo del Amo no tiene empleados hoy, así que todo se prueba con datos sembrados en el Supabase local y casos de libro con resultado conocido (`docs/25` §5.3). El orden dentro del bloque es fijo: primero los parámetros legales y su vigilante, después la ficha, y recién entonces la nómina y las declaraciones.
>
> Puede subir antes del bloque 4 si el dueño lo pide: sus dependencias fuertes son G01–G04 y, para las declaraciones, H25 (establecimiento del SRI de cada sucursal).
>
> **Antes de encender `module_rrhh` en un negocio real:** evaluación de impacto (EIPD) por los datos de salud, acuerdos de confidencialidad firmados (LOPDP art. 47.10) y revisión de las fórmulas por un contador (`docs/25` §8).

*Prueba del dueño (P6), en local con datos sembrados:*
- Ver una alerta de prueba del vigilante en su correo y aprobar el cambio en la consola.
- Dar de alta un empleado de prueba con cargas y discapacidad, y ver qué cálculos cambian.
- Revisar un rol de pagos y una liquidación de libro contra los números de `docs/25` §5.3.
- Descargar el XML del RDEP y el CSV de décimos de prueba.

#### G07 · Parámetros legales con vigencia y consola del desarrollador (R28, R32)

- **Qué es:** el lugar donde vive cada valor que fija la ley (SBU, tasas del IESS, tabla del impuesto a la renta, canasta, IPCEG de Galápagos, feriados, topes de depreciación…), con desde cuándo rige, la norma y la evidencia. Cambiarlo no requiere tocar el código ni hacer un deploy.
- **Qué se hace:**
  - **Tablas globales de la plataforma** (sin `tenant_id`: la ley es la misma para todos los negocios):
    - `legal_parameters`: el catálogo, con la forma del valor y qué cálculos afecta;
    - `legal_parameter_versions`: valor, ámbito (nacional, región o cantón), `applies_from`, `applies_to`, base legal, URL, hash de la evidencia, estado (`draft`, `approved`, `rejected`, `superseded`) y marca `provisional`.
  - **Sin solapes:** una restricción impide dos versiones aprobadas de la misma clave y el mismo ámbito con fechas que se cruzan (`exclude using gist`).
  - **Lectura:** `legal_param(key, scope, on_date)`, que resuelve de lo particular a lo general (cantón → región → nacional).
  - **Escritura solo desde la consola del desarrollador**, por una RPC con el rol de plataforma; ningún negocio puede editar un parámetro.
  - **Consola del desarrollador** (`/plataforma`, fuera del panel de los negocios):
    - el desarrollador **teclea** el valor (nunca lo pone una IA);
    - el valor tiene que aparecer en el texto de la evidencia, o se exige una justificación escrita;
    - antes de aprobar se simula con los casos de libro y se ve la diferencia;
    - un cambio de más del 20 % pide una confirmación extra;
    - al aprobar, la versión anterior se cierra sola y se avisa a los negocios afectados.
  - **Nóminas cerradas inmutables:** guardan la versión de cada parámetro que usaron. Un cambio con efecto retroactivo se paga como ajuste en la nómina siguiente.
  - **Contacto del desarrollador (R32):** las alertas van a un contacto guardado solo como secreto del servidor; ninguna pantalla lo muestra ni lo edita, y nunca va al repositorio (regla 21).
  - **Valores de arranque:** los de 2026 verificados en `docs/25` §5, cada uno con su fuente y su estado. Lo que está DUDOSO entra como `provisional`.
- **Cómo (mini):**
  - Migración `…_parametros_legales.sql` con `btree_gist`; tabla `platform_admins` para el rol de plataforma, con RLS y sin acceso desde la API salvo por RPC.
  - Bucket privado `legal-evidence` para los PDF y XLSX descargados.
  - Los cálculos se versionan por fecha cuando cambia la **fórmula** (no solo el valor): `ir_withholding@2026`, `overtime@2026-03-10`.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G01 (bitácora) y G03 (roles).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4) y deploy. No cambia nada visible para los clientes.
- **Aporta el dueño:** cargar el contacto del desarrollador como secreto en Vercel y Supabase, él mismo (nunca por el chat).
- **Terminado cuando:**
  - `verify:schema` comprueba que un negocio no puede escribir parámetros, que dos versiones aprobadas no se solapan y que `legal_param` devuelve la versión correcta para una fecha pasada y una futura.
  - Una nómina de prueba cerrada sigue dando lo mismo después de aprobar un SBU nuevo.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** un valor mal tecleado afecta a todos los negocios a la vez. Se mitiga con la evidencia obligatoria, el umbral del 20 %, la confirmación de RRHH y contabilidad en cada negocio antes de cerrar la nómina y la corrección desde el mismo día (la simulación con los casos de libro está pendiente).

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013020000`.
  - **Catálogo:** 66 parámetros con sus versiones (41 de arranque, 13 de la primera revisión de G11/G12 y 12 de la segunda; 88 con los 4 de conservación de G10 y los 18 de G13), sin cruces (`btree_gist`). Ningún valor legal queda escrito en el código, ni en los mensajes: el pago de utilidades y los plazos de conservación también son parámetros.
  - **Lectura:** `legal_param`, `legal_param_full` y `legal_num` resuelven por fecha y de lo particular a lo general.
  - **Consola en `/admin/plataforma`:** 404 para quien no es el desarrollador. Pide evidencia o una justificación, confirmación si el cambio pasa del 20 %, y al aprobar cierra la versión anterior y avisa a cada negocio. Una corrección que empieza el mismo día reemplaza a la versión aprobada (`superseded`): así se confirma un valor provisional desde su primer día.
  - **Permisos para todo el negocio (D31):** los de RRHH y nómina valen solo si cubren todas las sucursales, y nadie da un permiso en un alcance mayor que el suyo (roles, asignaciones, cuentas nuevas y permisos temporales de caja).
  - **Feriados locales** por cantón (`local_holidays`, ámbito `EC-región-cantón`), con el de Quito 2026 como provisional.
  - **Valores de arranque:** los de `docs/25` §5, con lo dudoso marcado como provisional.
  - **Pruebas:** `verificar-rrhh.sql` (§1, §4i y §4j) y `verify:schema` §8q.
  - **Contacto del desarrollador (R32):** va con G08, como alerta en GitHub, que no se edita desde el sistema.
  - **Qué falta:** la simulación con los casos de libro antes de aprobar (`docs/10`).

#### G08 · Vigilante normativo y alertas al desarrollador (R28)

- **Qué es:** un trabajo programado que revisa las fuentes oficiales y avisa al desarrollador cuando cambia algo que afecta los cálculos: qué cambió, por qué, desde cuándo y a quién afecta.
- **Qué se hace:**
  - **Fuentes** (`docs/25` §5.6): el Registro Oficial (fuente maestra, con RSS y sumario en la página 1), el catastro de resoluciones del SRI, los acuerdos del Ministerio de Trabajo (hoy MTDH), las resoluciones del IESS y los boletines del INEC.
  - **Cadencia:**
    - diaria (lunes a viernes, liviana);
    - semanal (completa, con las validaciones);
    - del 1 de diciembre al 15 de enero, dos veces al día, porque el SBU y la tabla del impuesto a la renta salen en la segunda quincena de diciembre y rigen el 1 de enero.
  - **Eventos esperados:** también alerta si algo que debía salir **no** salió (por ejemplo, «SBU 2027 no detectado» el 26 de diciembre).
  - **Validaciones automáticas:**
    - recalcula lo que se puede deducir y lo compara con lo publicado. Hoy: la fracción básica de la tabla nueva frente a la del año anterior más el IPC de noviembre (12.081 × 1,0105 ≈ 12.208). Las del salario digno, las tasas del IESS y el tope de gastos personales están escritas y probadas (`lib/legal-watch-validate-pure.ts`), pero no se usan hasta tener sus datos en el contexto (pendiente);
    - corre cada semana los casos de libro contra una base nueva con las semillas: detecta un cambio del cálculo (código) o de una semilla. No compara contra las versiones aprobadas en producción.
  - **Bandeja de cambios detectados** en la consola: fuente, extracto, página, valor sugerido por una regla (nunca por una IA) y estado.
  - **Correo al desarrollador:** inmediato si es crítico o alto, y un resumen semanal para lo demás, con la plantilla «qué, por qué, cuándo, a quién y evidencia».
  - **Salud de las fuentes:** si una fuente deja de responder o cambia de forma, se crea una alerta. Ya pasó: el ministerio cambió de nombre en 2026.
  - **Cambio de fórmula:** si una norma cambia cómo se calcula (no solo un valor), la alerta abre una tarea de desarrollo; aprobar un parámetro no basta.
  - **IA opcional:** solo para resumir un extracto ya detectado, rotulado «no vinculante». Nunca fija valores.
- **Cómo (mini):**
  - **Dónde corre (DR36):** propuesta, GitHub Actions programado. Es gratis en el plan actual, trae `pdftotext` y OCR, y tolera descargas lentas. Escribe en Supabase solo por una RPC de detecciones. La clave vive en los secretos del repositorio privado.
  - Tablas `legal_sources`, `legal_source_snapshots` y `legal_change_detections` (deduplicadas por número de norma), con lectura solo para el rol de plataforma.
  - El texto de los PDF es dato no confiable: se procesa sin ejecutar nada, con límite de tamaño.
  - **Documentos:** `docs/02`, `docs/08` (el job y sus secretos) y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G07, DR25 (proveedor de correo) y DR36.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4) y un job nuevo con su secreto.
- **Aporta el dueño:** decidir DR36.
- **Terminado cuando:**
  - Con un Registro Oficial de prueba (un PDF guardado en `tests/fixtures`), el vigilante crea la detección correcta y no la duplica al correr dos veces.
  - El correo de prueba llega con las cinco partes.
  - Una fuente caída crea su alerta.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** falsos positivos (el SBU se nombra en muchas normas) y falsos negativos (PDF escaneados). Se mitiga con reglas que piden varias palabras juntas, OCR de respaldo, varias fuentes por parámetro y el calendario de eventos esperados.
- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013100000`; DR36 tomada como se recomendó (GitHub Actions + Edge Function `legal-watch` con token de Vault); los avisos son issues de GitHub (D40), así que ya no depende de DR25.
  - **Vigilante:** `scripts/vigilante.mjs` con sus reglas puras (`lib/legal-watch-*.ts`): el Registro Oficial (sumario y PDF), el SRI, el ministerio, el IESS y el INEC; huellas, deduplicación por número de norma, OCR de respaldo, hosts permitidos y extractos sin datos personales.
  - **La base sola:** lo que la nómina necesita y se acaba (45 días) y los eventos esperados que no llegaron, cada día con pg_cron.
  - **Consola:** la bandeja con «Pasar a borrador» (todo menos el valor), revisar, descartar con nota y la salud de las fuentes.
  - **Pruebas:** `verificar-vigilante.sql`, la corrida de la CI con un Registro Oficial sintético (la detección exacta, sin duplicar, la fuente caída), `verify:schema` §8x y unitarias.
  - **Pendiente al publicar:** el token en Vault y en GitHub, las variables y una corrida manual en modo prueba y otra en modo diario (`docs/08`).
  - **Revisión adversarial (2026-10-13):** 55 hallazgos confirmados (unos 35 distintos) y 14 del crítico, todos corregidos. Lo principal: la corrida semanal nunca corría (la regla de 50 minutos la saltaba); lo que no se pudo leer quedaba «visto»; las alertas de una fuente caída salían una sola vez en su vida; el token podía callar avisos (D40 corregida); el número de norma salía de una norma citada; «ya conocido» con el SBU vigente de otro año; los montos tecleados «como en la norma» (12.336) se guardaban mal; las copias de la plantilla no avisaban a nadie (ahora `VIGILANTE_SOLO_AVISOS` y el aviso en RRHH → Nómina). Pruebas nuevas en `verificar-vigilante.sql` (§1–§10), la corrida de la CI (señuelo de una tasa en SBU y una edición cuyo PDF no baja), `verify:schema` §8x (ahora corre de verdad) y `tests/unit/vigilante-revision.test.ts`.

#### G09 · Ficha del empleado (R24, R30)

- **Qué es:** todo lo que RRHH sabe de cada persona desde su ingreso y que cambia algún cálculo, con quién puede ver cada parte.
- **Qué se hace:**
  - **Tres niveles de datos, con permisos distintos** (`docs/25` §6.5):
    - `employees`: el registro que exige el Código del Trabajo (art. 42.7): nombre, fecha de nacimiento, procedencia, estado civil, cargo, sucursal, fechas de ingreso y salida, dirección y correo;
    - `employee_payroll`: sueldo, contrato, jornada, cuenta bancaria (enmascarada en pantalla), opciones de décimos y fondos de reserva, y datos del IESS y del SRI;
    - `employee_sensitive`: discapacidad, enfermedades catastróficas y lo demás de salud. Solo RRHH y el admin, y cada lectura deja huella.
  - **Lo que cambia los cálculos** (`docs/25` §5.4), entre otros:
    - edad (menores de 15 no se pueden contratar; de 15 a 17, jornada máxima de 6 horas y sin noche);
    - sucursal → región (Costa e Insular o Sierra y Amazonía) → calendario del décimo cuarto; Galápagos con su IPCEG;
    - tipo de contrato y jornada (completa, parcial con horas, jornada de 4 días de 10 horas con su registro);
    - discapacidad: condición, porcentaje y si es sustituto;
    - **cargas familiares, con dos definiciones distintas:** una para el SRI (incluye padres e hijos hasta 21 años) y otra para el 5 % de utilidades (sin padres, hijos menores de 18). Se guardan las dos;
    - opciones escritas del trabajador (décimos y fondos de reserva acumulados o mensuales), con su fecha y su archivo.
  - **Validaciones en Postgres:** el sueldo no puede ser menor que el SBU (o el sectorial) por la fracción de jornada; las reglas de adolescentes; la cuota del 4 % de discapacidad desde 25 trabajadores y la de mayores de 40, como avisos.
  - **No se guardan** el récord policial (solo «verificado sí/no», fecha y quién) ni datos biométricos.
  - **Acuerdo de confidencialidad:** quien vaya a ver datos de clientes o de otros empleados lo acepta antes; sin un acuerdo vigente, la base le niega el acceso (LOPDP art. 47.10).
  - **Autoservicio:** cada empleado ve sus propios datos, los descarga en un formato estructurado (portabilidad, hasta donde la ley lo permita: su alcance en lo laboral es dudoso, `docs/25` §5.7) y pide correcciones; las solicitudes se registran y se responden en 15 días.
  - **Plazos:** la ficha se conserva mientras dure la relación y 5 años después; luego se bloquea y se borra, salvo un historial mínimo para la jubilación patronal (`docs/25` §5.1).
  - **Catálogos con «crear nueva opción»** (R30): cargos y tipos de documento; los tipos de contrato y las regiones los fija la ley y no se amplían desde el panel (regla 19).
  - **Interruptor `module_rrhh`**, apagado por defecto.
- **Cómo (mini):**
  - Tres tablas con RLS separada, `tenant_id` y `retention_until`; el permiso `hr.sensitive` se pide para el tercer nivel y para el número completo de la cuenta.
  - Formulario por pasos en el panel, con los campos de `docs/25` §6.5.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G04 (cuentas), G02 (sucursal y región), G07 (SBU y demás límites) y H14 (interruptores).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4); el módulo queda apagado.
- **Aporta el dueño:** aprobar la EIPD antes de encenderlo en un negocio real.
- **Terminado cuando:**
  - `verify:schema` comprueba que un gerente de sucursal ve horarios y cargos pero no sueldos ni salud, que sin `hr.sensitive` no se lee el tercer nivel y que sin acuerdo de confidencialidad vigente no se leen datos de clientes.
  - Una e2e da de alta un empleado de prueba en Galápagos y otro en Quito, y cada uno queda con su calendario de décimo cuarto.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** juntar datos de salud de más. Se mitiga con el tercer nivel separado, el acceso con huella y los plazos de borrado.

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013030000`.
  - **Tres niveles con RLS distinta:** el tercero solo por `read_employee_sensitive`, con motivo y huella.
  - **Cargas:** con las dos definiciones de la ley, calculadas.
  - **Región laboral de la sucursal:** decide el décimo cuarto.
  - **Confidencialidad:** acuerdo obligatorio para el personal.
  - **Validaciones de la ley en la base:** cédula, SBU proporcional con el SBU que rige hoy, edad (un adolescente, con su edad de hoy), contrato juvenil, horas, teléfono, correo y valores del IR, con mensajes claros.
  - **Permisos de RRHH para todo el negocio (D31)** y **lo propio (D35):** nadie liga su propia cuenta, cambiar una ligada es de `staff.manage`, y nadie cambia lo que mueve su propio pago (ficha, cargas, datos sensibles), aunque la ficha no esté ligada (se reconoce por su cédula). La bitácora guarda el cambio de cuenta y el de sueldo.
  - **IR con otros empleadores** (lo ganado, su aporte al IESS y lo retenido, formulario 107) y el año de esos datos; una fecha de ingreso no entra a un mes revisado.
  - **El cantón de los feriados locales** de cada sucursal, junto a su región.
  - **La ficha del personal y la bitácora** no muestran datos de RRHH a quien no puede verlos.
  - **Autoservicio:** «Mi ficha», con descarga y pedido de corrección.
  - **Permiso nuevo `hr.manage`.**
  - **Pantallas:** RRHH → Personal y Mi ficha (enlace junto a la cuenta).
  - **Pruebas:** `verify:schema` §8r, `verificar-rrhh.sql` (§2, §4i y §4j) y e2e `rrhh.spec`.
  - **Qué falta:** el aviso de la cuota de mayores de 40 (falta el porcentaje, pregunta 33 de `docs/25` §8).

#### G10 · Documentos del empleado (R25)

- **Qué es:** guardar certificados médicos, el documento de discapacidad, el CV, el contrato y los demás papeles del empleado, de forma que solo RRHH y el admin los vean y cada apertura quede registrada.
- **Qué se hace:**
  - **Bucket privado** `employee-documents`, sin lectura pública; cada archivo se abre con una URL firmada de vida corta, que se pide por una RPC con el permiso dentro.
  - **Quién los ve** (decisión del dueño): solo RRHH y el admin. **Cada apertura deja huella**: quién, qué documento y cuándo.
  - **Tipos de documento** con su base legal, sensibilidad y plazo de conservación (`docs/25` §5.7): expediente, terminación + 5 años; archivos médicos y de discapacidad, relación + 3 años; el CV de quien no fue contratado se borra a los 90 días de cerrada la vacante (bolsa de talento solo con casilla aparte, 12 meses). Si hay un reclamo o una inspección en curso, el borrado se suspende (`legal_hold`).
  - **Del certificado médico no se guarda el diagnóstico** ni el código CIE-10: solo fechas, días y si el IESS lo validó. **De la cédula, solo el número:** sin imagen por defecto y nunca el código dactilar.
  - **Antivirus antes de liberar** (DR37): el archivo queda «en revisión» hasta que el servicio lo marque limpio; Supabase no escanea.
  - **Contratos, adendas y actas de finiquito firmados:** desde mayo de 2026 el ministerio ya no los custodia, así que el sistema guarda la copia firmada con respaldo (`docs/25` §5.5).
  - Cada documento queda ligado al empleado, con fecha de vigencia cuando la tenga (por ejemplo, una visa).
- **Cómo (mini):**
  - Bucket sin ninguna policy de lectura para el cliente: toda lectura pasa por una RPC que comprueba el permiso, pide un motivo, escribe la bitácora y recién entonces firma la URL (60 segundos).
  - Rutas sin datos personales (`<tenant>/<empleado>/<tipo>/<uuid>.pdf`); PDF, JPEG y PNG de hasta 10 MB, verificados por sus primeros bytes y no solo por la extensión; imágenes sin EXIF; hash SHA-256 al subir.
  - Tabla `employee_documents` con `doc_type`, `sensitivity`, `legal_basis`, `retention_until`, `legal_hold` y `status` (`pending_scan`, `clean`, `infected`, `deleted`); el job de H08 borra lo vencido sin retención legal y deja constancia.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G09, G01 y DR37.
- **Toca producción:** migración de Storage y policies (orden seguro, regla 4) y el servicio de antivirus con su secreto.
- **Aporta el dueño:** decidir DR37.
- **Terminado cuando:**
  - `verify:schema` comprueba que anon, un cliente y un empleado no pueden listar ni leer el bucket, que la URL firmada vence y que cada apertura deja su fila en la bitácora.
  - Una e2e sube y abre un documento de prueba.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** una URL firmada que se comparte (vida de un minuto y huella de quién la pidió); un archivo con malware (nada se libera sin el antivirus); guardar de más (nunca diagnósticos ni el código dactilar).

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013040000` y Edge Function `employee-documents`.
  - **Bucket privado sin policies:** subida firmada, tipo real por los primeros bytes, sin metadatos en las fotos y con huella SHA-256.
  - **Revisión antes de abrir:** el archivo queda en revisión hasta que el dueño lo libera (D30, interino hasta DR37).
  - **Abrir:** con motivo y huella, por 60 s.
  - **Retención legal** y borrado de lo vencido con `receipt-cleanup`.
  - **Pantalla:** RRHH → Documentos.
  - **Permisos para todo el negocio (D31):** `hr.manage` y `hr.sensitive` cubren todas las sucursales.
  - **Pruebas:** `verify:schema` §8r, unitarias `documentos-empleado` y e2e `rrhh.spec`.

#### G11 · Horarios, marcaciones y novedades (R24)

- **Qué es:** los turnos por sucursal y las horas trabajadas, separadas como pide la ley para pagarlas bien.
- **Qué se hace:**
  - **Horarios y turnos por sucursal**, con aviso si un turno necesita autorización del ministerio (horarios rotativos, más de 5 días seguidos).
  - **Horas trabajadas separadas:** ordinarias, nocturnas (19:00 a 06:00), suplementarias (hasta 4 al día y 12 a la semana, con aviso al pasarse), de 24:00 a 06:00, de fin de semana y de feriado.
  - **Feriados nacionales y locales** desde los parámetros (G07).
  - **Novedades:** vacaciones, permisos, maternidad, paternidad (15 días), lactancia (6 horas durante 15 meses), enfermedad (los días que paga el IESS y los que paga el empleador) y licencias sin sueldo.
  - **Marcación sin biometría:** se registra a mano o con un botón en el panel; la huella y el rostro quedan fuera del producto base (`docs/25` §5.1).
- **Cómo (mini):**
  - Tablas `shifts`, `time_entries` y `employee_leaves`, con RLS y `tenant_id`; la clasificación de las horas la hace una función en SQL.
  - **Documentos:** `docs/02` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G09 y G07.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4).
- **Aporta el dueño:** nada.
- **Terminado cuando:** pruebas unitarias de la clasificación de horas con casos de libro (una noche que cruza la medianoche, un sábado, un feriado) y `verify:schema` de permisos.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** reglas de jornada que cambian por acuerdo ministerial (ya pasó en 2026). Las fórmulas se versionan por fecha (G07).

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013050000`.
  - **Tablas** `work_shifts`, `time_entries` y `employee_leaves` (con RLS; nadie escribe por REST).
  - **Clasificación al minuto en hora de Ecuador** (`classify_interval` y `employee_hours_detail`): ordinarias, nocturnas, suplementarias, de madrugada y extraordinarias (los días de descanso de cada persona y los feriados nacionales y locales de su cantón). La jornada se cuenta por día (un turno partido suma) y por semana (la legal o las horas pactadas), con los topes de adolescentes y de la lactancia; todo desde G07; el cargo de confianza no genera extras.
  - **Marcaciones:** dos de la misma persona no se cruzan; una abierta impide revisar la nómina; una de más de 24 h no se cierra sola; marcar no depende de la nómina (si llega después de revisar, la nómina pide recalcular).
  - **Novedades:** quién paga depende del tipo (la lactancia, el empleador; la licencia sin sueldo, nadie); la enfermedad que paga el IESS se parte sola; la mixta pide la parte del empleador; no se cruzan (la lactancia sí); el documento de respaldo es de la misma persona; un mes con la nómina revisada no acepta cambios a mano; lo propio lo registra otra persona (D35).
  - **Bloquean la nómina:** marcaciones fuera de la relación laboral, en días de licencia, en un permiso sin sueldo, abiertas o que se cruzan.
  - **Avisos que no bloquean:** los topes de suplementarias al día y a la semana (con la semana entera), los días seguidos, la paternidad, la enfermedad que ya paga el IESS.
  - **Pantallas:** RRHH → Horarios (marcaciones, turnos y novedades por mes) y el botón de marcar en Mi ficha.
  - **Pruebas:** casos de libro en `verificar-rrhh.sql` §3 y §3b, `verify:schema` §8r y e2e `rrhh.spec`.

#### G12 · Nómina mensual (R26)

- **Qué es:** el rol de pagos de cada mes, calculado en Postgres con los parámetros vigentes, revisado por RRHH y aprobado por contabilidad.
- **Qué se hace:**
  - **Por empleado:** sueldo, horas extra y recargos, aporte personal al IESS (9,45 %), décimo tercero y décimo cuarto (mensuales por defecto, o acumulados si lo pidió por escrito), fondos de reserva desde el mes 13 (8,33 %), retención del impuesto a la renta según su proyección de gastos personales, anticipos y descuentos autorizados.
  - **Costo para el empleador:** aporte patronal (11,15 %), IECE y SECAP (0,5 % cada uno, marcados como provisionales hasta que el contador lo confirme), provisiones de décimos y vacaciones.
  - **10 % de servicio:** solo si el negocio lo cobra y el contador confirma que sigue vigente; se reparte por sucursal y nunca se mezcla entre locales (`docs/25` §5.3).
  - **Faltantes de caja:** no se descuentan solos; solo con un reglamento interno aprobado y hasta el 10 % (G05).
  - **Flujo:** `borrador` → `revisado por RRHH` → `aprobado por contabilidad` → `cerrado`. Quien revisa no aprueba. Al cerrar, la nómina guarda la versión de cada parámetro y ya no se recalcula.
  - **Roles de pago en PDF** para cada empleado, con los rubros como los nombra la ley («pago mensual de la decimotercera remuneración»).
- **Cómo (mini):**
  - Tablas `payroll_runs` y `payroll_lines` (un rubro por fila, con su base y su fórmula), con RLS y `tenant_id`.
  - `calculate_payroll(run_id)` en SQL, `SECURITY DEFINER`, que devuelve `{ok,error,message}`.
  - **Casos de libro como pruebas:** el mesero de `docs/25` §5.3 (neto 634,45 y costo 777,27) y el caso base con el SBU (neto 556,94 y costo 681,13).
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G07, G09 y G11.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4); el módulo sigue apagado.
- **Aporta el dueño:** que un contador revise los casos de libro y las preguntas de `docs/25` §8.
- **Terminado cuando:** los casos de libro dan exacto al centavo; una nómina cerrada no cambia aunque se apruebe un parámetro nuevo; `verify:schema` comprueba que un empleado solo ve su propio rol.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** un cálculo mal hecho es plata mal pagada. Por eso los casos de libro, la doble aprobación y la confirmación del contador antes de usarlo en un negocio real.

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013060000`.
  - **Tablas** `payroll_runs`, `payroll_slips` (con una copia de los datos de la persona), `payroll_lines` (un rubro por fila con su fórmula) y `payroll_adjustments`; un trigger impide tocar lo que salió del borrador.
  - **Cálculo en SQL** con los parámetros vigentes (G07) y las horas de G11 en minutos: días comerciales, novedades que paga el IESS, el mínimo legal (bloquea), el recargo de los contratos eventuales, horas extra y recargos, aporte personal, décimos y fondos de reserva (lo acumulado se paga en el último mes de su periodo aunque la persona pase a mensual, el D14 desde su último pago; quien sale lo cobra en su liquidación), costo patronal, multas y faltantes de caja solo con reglamento y con tope, y retención del IR por proyección (con lo ganado y retenido por otros empleadores del año, bonos que no se repiten y salidas).
  - **Flujo:** borrador → revisada (RRHH) → aprobada (contabilidad; quien revisó no aprueba) → cerrada (cuando el mes terminó). Al calcular se guarda la versión de cada parámetro y una huella de lo que mueve el mes (las personas que entran, las sucursales, las nóminas anteriores y las versiones legales de esos días): si algo cambia, se recalcula; los avisos legales sin confirmar frenan la aprobación. La que salió del borrador no se borra; la cerrada no cambia y su mes queda bloqueado. Nadie registra ni borra un ajuste de su propio pago (D35).
  - **Permisos de nómina para todo el negocio** (`has_tenant_permission`): un rol de una sola sucursal no la abre (D31).
  - **Pantallas:** RRHH → Nómina (meses, bloqueos, avisos legales para confirmar, reglamento interno, ajustes, roles con sus fórmulas), roles de pago para imprimir o guardar en PDF y «Mis roles de pago» en Mi ficha.
  - **Pendiente del contador:** el 10 % de servicio y el ajuste de Galápagos (IPCEG); los valores provisionales se marcan en pantalla (`docs/25` §8).
  - **Revisión:** tres rondas adversariales, cada hallazgo confirmado por un verificador independiente.
    - **Primera:** 60 problemas (turnos partidos, tope semanal, mínimo legal, días comerciales en las novedades, décimos acumulados sin pago, IR con otros empleadores, permisos por sucursal, datos de salud en avisos…).
    - **Segunda** (sobre esas correcciones): 45 hallazgos, 39 confirmados y 6 descartados por ser decisiones documentadas, más 16 de su crítico (marcar después de revisar, el D14 al cambiar de región, el IR del año anterior, la ficha propia sin ligar, la bitácora con sueldos, los faltantes de caja…).
    - **Tercera** (G07 a G13 completos): 51 confirmados y 1 dudoso, más 7 de su crítico. Entre ellos: quitar permisos y cuentas sin cubrir a la persona (D31), lo propio sin ficha del personal y la falla cerrada sin cédula (D35), los décimos pagados dos veces en una liquidación (D34), la consola que dejaba un valor a medias, las utilidades por el RUC de cada mes, la simulación del año en curso, el reingreso y la cuenta de quien sale.
    - Todo se corrigió, y cada corrección tiene la prueba que falla si se quita (§3b, §4g a §4j y §8a a §8f). Se comprobó con mutantes: 32 de 33 en la segunda y 47 de 48 en la tercera hacen fallar la suite. El que sobrevive en cada una lo cubre una segunda defensa.
  - **Pruebas:** casos de libro exactos en `verificar-rrhh.sql` §4a a §4j y §8, `verify:schema` §8r (1155/1155 en local) y e2e `rrhh.spec`.

#### G13 · Liquidaciones, vacaciones, utilidades y salario digno (R26)

- **Qué es:** lo que se calcula al salir un empleado y una vez al año.
- **Qué se hace:**
  - **Vacaciones:** 15 días al año, más un día por año desde el sexto (hasta 15 más); el saldo de cada empleado y su valor (1/24 de lo ganado en el año). Las no gozadas se pagan sin recargo, salvo el caso del art. 74.
  - **Liquidación** según la causa: renuncia con desahucio (25 % por año), despido intempestivo (3 sueldos hasta 3 años, o uno por año hasta 25), despido ineficaz (12 remuneraciones, CT art. 195.3) y discapacidad (18 × la mejor remuneración), cada uno más la indemnización general; con los proporcionales de décimos, vacaciones y fondos de reserva.
  - **Borrador del acta de finiquito** para firmar; la copia firmada va a G10.
  - **Utilidades:** el 15 % de la utilidad que da el contador; 10 % por días trabajados y 5 % por cargas (la definición de utilidades, no la del SRI); solo si el negocio está obligado a llevar contabilidad o es sociedad (el dato `keeps_books` de G02).
  - **Salario digno:** la compensación anual a quien no lo alcanzó, con el valor del año que publica el ministerio.
- **Cómo (mini):**
  - Funciones en SQL con las mismas reglas de G12, y tablas `employee_terminations` y `profit_sharing_runs`.
  - **Caso de libro como prueba:** la liquidación de `docs/25` §5.3 (2.470,25). La forma de contar la fracción de año en el desahucio queda como opción hasta que el contador la confirme.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G12 y G10.
- **Toca producción:** migración que solo agrega (orden seguro, regla 4).
- **Aporta el dueño:** el contador confirma la fracción del desahucio y el proporcional del décimo cuarto.
- **Terminado cuando:** los casos de libro dan exacto; las utilidades de un negocio no obligado a llevar contabilidad salen en 0 con su explicación.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** causas de salida con reglas especiales (embarazo, discapacidad, dirigente sindical). Cada una lleva su caso de libro.

- **Hecho (2026-10-13, rama `fase/rrhh`):** migración `20261013070000`.
  - **Salidas con su liquidación** según la causa, con cuatro ojos (borrador → revisada → aprobada → pagada, o cancelada): solo lo propio de la salida (D34), con la fórmula de cada rubro; registrar la salida cierra la ficha con su retención y cancelar la devuelve. Revisar y aprobar piden la huella al día.
  - **Saldo de vacaciones** por año de servicio (con «al día hasta» para lo de antes del sistema): los días con `hr.view`, el valor con permiso de nómina, y el propio en Mi ficha.
  - **Utilidades por RUC y ejercicio** (10 % por días y 5 % por cargas, solo si lleva contabilidad) con la compensación del salario digno y su tope.
  - **Acta:** la liquidación y el borrador del acta para imprimir; la copia firmada y el comprobante se suben a G10 (tipo nuevo `comprobante_finiquito`), con el plazo del SUT a la vista.
  - **Lo propio (D35):** nadie registra, recalcula ni aprueba su propia salida.
  - **Quien sale pierde el panel** al registrar la salida y lo recupera si se cancela; con la salida pagada puede reingresar (D34).
  - **Cambio frente al requisito:** el despido ineficaz paga 12 remuneraciones (CT art. 195.3) y no 18; las 18 son del despido de una persona con discapacidad, sobre la mejor remuneración de todo el tiempo de servicio (pregunta 38 de `docs/25` §8).
  - **Pantallas:** RRHH → Anual y salidas (salidas, vacaciones y utilidades), el acta para imprimir, «Registrar salida» en la ficha y «Mis vacaciones» en Mi ficha.
  - **Pruebas:** los casos de libro exactos (2.470,25 y los demás de `docs/25` §5.3) en `verificar-rrhh.sql` §5 a §8, la matriz de permisos y e2e `rrhh.spec`.
  - **Pendiente del contador:** la fracción de año del desahucio, el proporcional del décimo cuarto y la base del tope del salario digno (provisionales en G07).

#### G14 · Declaraciones y calendario de obligaciones (R27)

- **Qué es:** el sistema prepara todo lo que hay que presentar al IESS, al Ministerio de Trabajo y al SRI, recuerda las fechas y guarda la evidencia. Presentar, firmar y pagar lo hacen siempre las personas.
- **Qué se hace:**
  - **Ninguna de las tres entidades ofrece una API pública para esto** (`docs/25` §5.5). El sistema no guarda claves de portales ni usa robots que entren con ellas.
  - **Lo que se genera:**
    - SRI: el XML del anexo RDEP validado contra el esquema oficial y comprimido; el formulario 107 de cada trabajador en PDF; el resumen mensual de retenciones para el formulario 103;
    - Ministerio de Trabajo: el CSV de décimos y utilidades para Salarios en Línea, y el borrador del acta de finiquito;
    - IESS: la hoja de datos de cada aviso de entrada, salida y novedad, y el cuadre de la planilla contra el comprobante del IESS.
  - **Calendario por negocio:** las fechas salen del noveno dígito del RUC, la región de cada sucursal, Galápagos y el régimen (RIMPE declara las retenciones cada semestre). Recordatorios a 7, 3 y 1 días.
  - **Recordatorios por evento:** al ingresar un empleado (afiliación desde el primer día, aviso al IESS en 15 días, registro en el ministerio) y al salir (aviso en 3 días, finiquito).
  - **Flujo de aprobación:** `borrador` → `revisado por RRHH` → `aprobado por contabilidad` → `presentado` (con el número y el PDF del comprobante) → `cerrado`. Quien revisa no aprueba, y después de `presentado` no se cambia nada.
- **Cómo (mini):**
  - Tablas `compliance_obligations` y `compliance_filings`, con RLS y `tenant_id`; los archivos van a un bucket privado.
  - El XSD del RDEP se guarda en el repositorio por año fiscal; el vigilante (G08) avisa si sale una versión nueva.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G12, G13 y H25 (código de establecimiento de cada sucursal, que el RDEP pide por empleado).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4).
- **Aporta el dueño:** el contador baja de los portales los formatos que no son públicos (cargas batch del IESS y el encabezado vigente del CSV del ministerio).
- **Terminado cuando:** el XML del RDEP de prueba valida contra el XSD oficial; el CSV cumple las reglas del manual (sin tildes, punto decimal, sin celdas vacías); el calendario de prueba coincide con el del SRI 2026 para tres dígitos distintos.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** formatos que cambian sin aviso. Los vigila G08, y cada archivo se valida antes de entregarlo.

- **Hecho, parte a (2026-10-13, rama `fase/rrhh`):** migración `20261013080000`.
  - **Calendario por RUC** desde la fecha de inicio que fija el negocio (D36: lo de antes no se inventa). Las fechas salen de 16 parámetros nuevos de G07: el noveno dígito, los especiales, Galápagos, el RIMPE semestral, las ventanas del ministerio por región y el traslado por feriados nacionales y locales del domicilio.
  - **Obligaciones de los eventos:** ingreso, salida y cambio de sueldo nacen solos. Marcar el aviso de entrada o el registro en el SUT llena la fecha de la ficha, y al revés.
  - **«Hecho»** con fecha, referencia, nota y comprobante (obligatorio donde la ley lo pide); «no aplica» y «reabrir», con motivo.
  - **El 103 y el cuadre de la planilla del IESS** con las nóminas cerradas, con cuatro ojos: borrador → revisada → aprobada → presentada → cerrada. Presentada no cambia, y una corrección es otra versión.
  - **Comprobantes** en un bucket privado por la Edge Function `compliance-files` (el camino de G10, ahora compartido en `_shared/private-files.ts`).
  - **Recordatorios por correo** a 7, 3 y 1 días, sin datos personales (D37), con la Edge Function `compliance-reminders` y el job diario.
  - **Pantallas:** RRHH → Declaraciones (calendario, 103, planilla del IESS y ajustes) y la hoja de datos de cada aviso para el portal.
  - **Revisión adversarial** (cuatro revisores, un verificador independiente por dimensión y un crítico): 45 hallazgos confirmados, todos corregidos. Entre ellos: el régimen y «lleva contabilidad» por ejercicio (cambiarlos no rehace el pasado), el reingreso que borraba lo que se debía de la salida, los eventos que no se recalculaban, la regla de la fecha de inicio, el 103 marcado hecho sin los cuatro ojos, el RUC del rol copiado al calcularlo, la huella de la nómina por contenido, los comprobantes descartables, los avisos que no llegaban a quien tiene la nómina por sucursal y un correo por persona.
  - **Pruebas:** `verificar-rrhh.sql` §9 y §9b (la revisión), `verify:schema` §8r y la matriz §4b, unitarias y e2e `rrhh.spec` y `rutas-panel`.
  - **Queda para la parte b:** el XML del RDEP, el formulario 107 y el CSV de Salarios en Línea.

- **Hecho, parte b (2026-10-13, rama `fase/rrhh`):** migración `20261013090000`.
  - **Anexo RDEP** de cada RUC y año con cada casilla del esquema 2023, de los roles cerrados, la liquidación, las utilidades y lo de antes del sistema, con las mismas reglas del IR de la nómina (ahora compartidas: `ir_exemptions`, `ir_personal_expense_rebate`). El XML se valida contra el XSD oficial y se comprime.
  - **Formulario 107** de cada persona, de la misma fila del anexo aprobado: RRHH lo imprime y cada persona ve el suyo en Mi ficha.
  - **CSV de Salarios en Línea** (décimo tercero, décimo cuarto por región y utilidades) con el encabezado del archivo de ejemplo del portal, que sube el contador.
  - **Datos del IR por año:** el desglose del SRI-GP y lo de antes del sistema.
  - **El archivo** lo arma la Edge Function con los datos congelados; generarlo pide motivo y deja huella, y la base guarda su huella (D38).
  - **Pantallas:** Declaraciones → «Anexo RDEP y 107» y «Salarios en Línea», los encabezados en Ajustes, el 107 para imprimir y «Mis formularios 107».
  - **El crítico de la revisión de G14a** (D39): los traslados con fecha y el régimen por ejercicio con su corrección; lo retirado que revive; las novedades del IESS; pagar o consignar la liquidación; `verificar-rrhh.sql` §9c con mutantes.
  - **Pruebas:** `verificar-rrhh.sql` §10 y §10b (casos de libro de las casillas del rol y del D13), unitarias (XML contra el XSD, ZIP, CSV), `verify:schema` (matriz) y una prueba local de punta a punta del archivo.
  - **Revisión adversarial (2026-10-13):** 46 hallazgos confirmados (seguridad, Salarios en Línea, la historia y el anexo) y 7 de su crítico, todos corregidos con su prueba (`verificar-rrhh.sql` §9d, §10c y §10d, comprobadas con mutantes). Lo que el contador debe decidir quedó como las preguntas 44 y 45 de `docs/25` §8.

### Bloque 11d · Contabilidad: el libro diario (DR35, R43; ~6 sesiones)

> Base: `docs/36` y D41. Va después de G12 (hecho) y antes de G15, para que la depreciación genere asientos de verdad.

#### G16a · Contabilidad 1: el núcleo (R43)

- **Qué es:** el libro diario de partida doble por RUC: plan de cuentas, asientos manuales con cuatro ojos, meses que cierran en orden con números sin huecos, y el libro diario, el mayor y el balance de comprobación.
- **Qué se hace:** migración `20261013110000` (permisos `accounting.*`, `module_contabilidad`, roles del sistema, plan provisional, asientos y líneas inmutables al aprobarse, periodos y contadores); Contabilidad en el panel (Resumen, Asientos, Libro diario, Mayor, Balance, Plan de cuentas, Periodos).
- **Cómo (mini):** todo en Postgres (B14): triggers que impiden cambiar lo aprobado, RPC que deciden cuadrar, mes abierto y cuatro ojos; el panel solo ayuda a escribir.
- **Depende de:** G03 (permisos), G09 (confidencialidad), H14 (módulos).
- **Toca producción:** solo agrega (módulo apagado).
- **Aporta el dueño:** la fecha de inicio de los libros y el asiento de apertura; el contador valida el plan (preguntas 46 a 50 de `docs/25` §8).
- **Terminado cuando:** `verificar-contabilidad.sql` §1, la matriz §4b, las unitarias y la e2e pasan. **Hecho (2026-10-13).**
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** las formalidades del libro (Código de Comercio, catálogo de la Superintendencia) no están investigadas: el plan es provisional.

#### G16b · Contabilidad 2: los asientos automáticos (R43)

- **Qué es:** los asientos en borrador que nacen solos de las ventas cobradas (con el IVA por línea de la factura), los reembolsos y cambios de forma de pago (asientos de diferencia), la caja, las compras y los gastos del restaurante, los motorizados y la nómina cerrada; la simulación de un mes; los estados financieros y las conciliaciones.
- **Depende de:** G16a, G12.
- **Toca producción:** sí, con respaldo: `prepare_invoice` pasa a usar `order_tax_lines` (facturación apagada en producción).
- **Terminado cuando:** los casos de libro (nómina 777,27 y 681,13; ventas 17,00, 3,10 y 12,50; caja −1,50; gastos de octubre) son pruebas automáticas. **Hecho (2026-10-13):** migración `20261013120000`; `verificar-contabilidad.sql` §2–§10 con todos los casos de libro; también las salidas y las utilidades de G13, la simulación, clasificar, los estados, las conciliaciones y el cierre del ejercicio (`docs/36` §5 y §6).
- **Tamaño:** L · 3 sesiones.

### Bloque 11c · Activos fijos, módulo vendible (R29; ~4 sesiones)

> Base: `docs/25` §5.8. «Contabilidad completa para todos» (decisión del dueño): el módulo calcula como lo exige un negocio obligado a llevar contabilidad (NIIF para PYMES, sección 17) aunque el negocio no lo esté, y el dato `keeps_books` solo cambia lo que se declara. El libro diario lo lleva el bloque 11d (DR35 decidido): la depreciación y las bajas generan su asiento en borrador (G16).

*Prueba del dueño (P6), en local:* registrar la cocina y el POS del ejemplo y ver que la depreciación del mes y del año coincide con `docs/25` §5.8.

#### G15a · Activos fijos 1: registro y depreciación mensual (R29)

- **Qué es:** el registro de mesas, cocinas, computadoras y demás bienes de cada sucursal, con su depreciación de cada mes.
- **Qué se hace:**
  - **Categorías** con su clase fiscal y tope anual (inmuebles 5 %, instalaciones, maquinaria, equipos y muebles 10 %, vehículos 20 %, cómputo y software 33 %; terrenos no se deprecian). Los topes viven en los parámetros (G07). La depreciación acelerada ya no existe desde 2022.
  - **Cada activo:** sucursal, responsable, factura (con su clave de acceso del SRI), costo con instalación y transporte, valor residual, vida útil en meses, fecha en que quedó **disponible para uso** (desde ahí se deprecia) y componentes (por ejemplo, el compresor de un cuarto frío).
  - **Depreciación mensual** en línea recta, con dos columnas: la contable y la deducible (hasta el tope). La diferencia se marca como temporaria o permanente (vehículo con avalúo de más de USD 35 000, revalúo).
  - **Umbral de capitalización:** lo fija el contador en la política del negocio; el sistema no inventa un monto.
  - **Cierre del mes:** la corrida no se repite ni salta meses, y un mes cerrado no se recalcula.
  - **Catálogo de categorías** con «crear nueva opción» (R30), siempre ligadas a una clase fiscal de la ley.
  - **Interruptor `module_activos`.**
- **Cómo (mini):**
  - Tablas `asset_categories`, `fixed_assets`, `asset_events` (solo inserción), `depreciation_periods` y `asset_depreciation_lines`, con RLS y `tenant_id`.
  - `run_depreciation(period)` en SQL, `SECURITY DEFINER`, con `on conflict do nothing`.
  - **Caso de libro como prueba:** la cocina de `docs/25` §5.8 (56,25 contable y 47,50 deducible al mes) y el POS (33,33 y 33,00).
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G02 (sucursales y entidad legal), G03 (rol contabilidad) y G07 (topes).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4); el módulo queda apagado.
- **Aporta el dueño:** la política de capitalización y la lista de sus bienes, con el contador.
- **Terminado cuando:** los casos de libro dan exacto, incluido el último mes que absorbe el redondeo; correr dos veces el mismo mes no duplica nada. **Hecho (2026-10-13):** migración `20261013130000`; `verificar-activos.sql` §1; `docs/37`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** blogs de 2026 que aún describen reglas derogadas (depreciación acelerada). El sistema solo usa los parámetros verificados.

#### G15b · Activos fijos 2: bajas, impuesto diferido y reportes (R29)

- **Qué es:** vender o dar de baja un bien, llevar la diferencia con el SRI y entregar al contador lo que necesita para declarar.
- **Qué se hace:**
  - **Bajas:** venta (con factura), desecho, donación, robo o siniestro (con denuncia), con la ganancia o pérdida contable y la fiscal.
  - **Impuesto diferido:** cuando la depreciación contable supera el tope, el exceso se recupera después de que termina la vida contable (activos comprados desde 2023). El libro lleva la generación y la reversión por año.
  - **Documentos del activo** (factura, fotos, garantía, acta de baja, denuncia) en un bucket privado, conservados hasta 7 años después de terminar la deducción.
  - **Reportes para el contador:** movimiento de activos por clase, la conciliación (gastos no deducibles y diferencias temporarias), y la base de activos para el 1,5 por mil de Quito.
  - **Asiento de cada mes** en borrador en el libro diario (G16), agrupado por sucursal, categoría y centro de costo, que contabilidad aprueba.
  - **Toma física con código QR** en el cierre anual.
- **Cómo (mini):**
  - Tablas `asset_disposals`, `asset_documents` y `deferred_tax_ledger`, con RLS y `tenant_id`.
  - **Casos de libro:** el ciclo completo de la cocina (2026–2035) y la venta del POS en 2028 de `docs/25` §5.8.
  - **Documentos:** `docs/02`, `docs/25` y `supabase/README.md` en el mismo commit, y tipos regenerados.
- **Depende de:** G15a y G10 (el mismo patrón de bucket privado).
- **Toca producción:** migración que solo agrega (orden seguro, regla 4).
- **Aporta el dueño:** que el contador responda las preguntas de activos de `docs/25` §8.
- **Terminado cuando:** los casos de libro dan exacto y el reporte de conciliación cuadra con el ejemplo. **Hecho (2026-10-13):** migración `20261013140000`; `verificar-activos.sql` §2 (la venta del POS, el diferido 2025 al 25 %, la toma física y los tres asientos); `docs/37`.
- **Tamaño:** M · 2 sesiones.
- **Riesgos:** casos que la norma no aclara (el diferido de un bien vendido antes de tiempo). Quedan marcados para el contador y no se inventan.

### Bloque 12 · Cierre

*Prueba del dueño (P6):* ensayo de la demo con datos sembrados en local.

#### H40 · Tesis (Fase 7)

- **Qué es:** juntar en los artefactos que pide el jurado todo lo que cada fase fue produciendo.
- **Qué se hace:**
  - `docs/requisitos.md` (requisitos funcionales y no funcionales por actor) y glosario.
  - Diagramas C4 y de secuencia del pedido, en mermaid.
  - La matriz requisito → código → prueba, completa.
  - `CHANGELOG.md`, `LICENSE` (DR32) y `CONTRIBUTING.md`; `AI-USAGE.md` al día.
  - El capítulo de la IA con los resultados de la Fase F.
  - La conclusión sobre la región (DR10).
  - Ensayo de la demo con datos sembrados en local.
  - El 3D se presenta con el piloto de H29; los 7 modelos de H30 son opcionales para la defensa.
- **Cómo (mini):** se arma desde `docs/00` a `docs/22` (`docs/21` es esta hoja, que guarda H01; `docs/22` lo crea H25), los PR de cada fase, el CHANGELOG y la matriz que cada fase fue llenando (regla 16).
- **Depende de:** H33, H27, H29 (el piloto 3D) y la Fase F, que termina al menos 8 semanas después de H23. H30 es opcional. H36 y H39 solo si DR1 o DR31 los incluyen.
- **Toca producción:** no.
- **Aporta el dueño:** el formato de la universidad, la fecha de entrega y un ensayo con el tutor.
- **Terminado cuando:**
  - Cada requisito tiene su código y su prueba.
  - La demo corre de punta a punta sin tocar producción.
- **Tamaño:** L · 3 sesiones.
- **Riesgos:** quedarse sin tiempo si H23 sale tarde.

## 5. Tabla «Pedido → Fase»

| Id | Pedido | Fase(s) | Nota |
|---|---|---|---|
| R1 | SEO completo con informe de 7 partes | **H02** | El matcher va en H06; el `h1` y las animaciones, en H33; los datos del negocio pasan a la base en H07; el cambio de dominio, si lo hay, es un paso aparte tras el bloque 1 |
| R2 | Bolita de idioma con globo | **H03** | Se reescribe la e2e del combobox |
| R3 | Bolita de idioma y tema en el panel | **H03** | Traducción del panel por partes, si DR4 lo aprueba: H03, H10 y H31; completa en H39a |
| R4 | Listas ilegibles en modo oscuro | **H03** | Regla global en `globals.css` |
| R5 | Traducción gratuita a cualquier idioma, idioma nuevo sin trabajo manual y detección del navegador | **H03** (detección) + **H10** (motor) | Opus-MT en el navegador del admin y M2M100 en un script local, sin IA de pago; un idioma nuevo para la web es un comando, un commit y un deploy |
| R6 | Configuración con subpaneles | **H07** (estructura, Negocio, Pagos, Datos) | Operación en H11; Seguridad en H09; Idiomas en H10; Módulos en H14; Marketing en H16 y H21; Envíos en H17; Facturación en H25 |
| R7 | Qué pide cada cliente (por cédula) y consumidor final | **H11** (agregado y arreglo de atribución) + **H14** (modelo de consentimiento) + **H16** (registro) + **H18** (v2) + **H19** (análisis) | Solo con consentimiento y sin perfilamiento hacia atrás; nunca con la cédula de las facturas |
| R8 | Sectores: qué piden y cuánto deja cada uno | **H15a** + **H15b** (captura, encendida con la v1.1) + **H20** (análisis) | k ≥ 3 |
| R9 | Registro por día y patrones | **H11** (día y hora) + **H19** (por persona) | La sugerencia de preparación se calcula en SQL |
| R10 | Marketing ordenado, con filtros y consultas por código | **H11** + **H12** (día, plato, hora, categoría y canal) + **H19** (persona, solo con consentimiento, después de H18) + **H20** (sector) | El Explorador usa una lista blanca, sin IA ni `billing_*`; la prueba de aceptación completa de R10 va en H20 |
| R11 | Mapa con pin en el checkout | **H15a + H15b** | Antes va H13; se enciende con la v1.1, sin esperar a H18 |
| R12 | Mapa de sectores coloreado por filtro | **H20** | Un color suave por cada filtro activo (plato, día, segmento…), con la intensidad según la métrica elegida; paleta apta para daltonismo; leyenda; legible en claro y oscuro |
| R13 | Envíos asistidos (Maps, Waze, WhatsApp, quién entregó y cuánto costó) | **H17** | Sin plataformas de reparto; se enciende con la v1.1 |
| R14 | Facturación electrónica SRI | **H25 + H26 + H27** | Notas de crédito, cola de reintentos, 7 años de conservación y términos v3; registro como proveedor en H39c, solo si se vende |
| R15 | Plato en 3D con vista despiezada y personalización | **H28 + H29** (piloto) + **H30** (opcional) | Recorte explícito en DR29: el 3D es primero para las 7 hamburguesas; los otros 52 platos siguen con su foto |
| R16 | Compras del hogar | **H05** | También `delete_purchase`, que devuelve el stock |
| R17 | Cargar la imagen al crear un plato o un ingrediente | **H05b** | Bucket `menu-images`; las imágenes de ingredientes sirven después en H28 |
| R18 | Un solo inicio de sesión; el admin va al panel | **G01** | También cierra DR6 (enlace del footer) y DR7 (tema del celular) |
| R19 | Empleados creados por el admin, con sus datos | **G04** | Nadie ve contraseñas: temporal una vez, cambio obligatorio, restablecer con huella |
| R20 | El personal solo hace lo que su rol permite, bloqueado en la base | **G03** | `has_permission()` en las policies; permiso temporal de caja |
| R21 | Doble autenticación para admin y personal | **H09 + G03 + G04** | Sin `aal2` la base niega todo |
| R22 | Gerencia → Clientes y entrega a autoridades | **G06** | Después de H18 y H19; huella de cada ficha y requerimiento formal |
| R23 | Sucursales en árbol y caja con responsable | **G02 + G02b + G05** | H25 cuelga de ahí el establecimiento y el punto de emisión; G02b: cajas que se borran si nunca se usaron, bitácora con nombres y el árbol como bloques movibles |
| R24 | RRHH: ficha completa, roles y horarios | **G09 + G11** | Tres niveles de datos; cargas con dos definiciones |
| R25 | Documentos sensibles del empleado | **G10** | Bucket privado, URL firmada, huella de cada apertura |
| R26 | Nómina completa y correcta | **G12 + G13** | Casos de libro como pruebas; el contador valida |
| R27 | Declaraciones a IESS, ministerio y SRI con aprobación | **G14** | Archivos listos y calendario; presentar y pagar es humano |
| R28 | Vigilancia normativa y alerta al desarrollador | **G07 + G08** | Parámetros con vigencia, consola, vigilante en GitHub Actions (DR36) |
| R29 | Activos fijos con depreciación y vida útil | **G15a + G15b** | Topes del SRI como parámetros; impuesto diferido |
| R30 | «Crear nueva opción» en toda lista | **G03** y cada fase con catálogos | Regla 19 |
| R31 | Venta por módulos | **H14** y cada fase G | Interruptores por negocio, apagados por defecto |
| R32 | Contacto del desarrollador inmutable | **G07** | Solo como secreto del servidor (regla 21) |
| R33 | Módulo Gerencia con Personal y Clientes | **G01–G06** | Estructura en `docs/25` §2 |
| R34 | Sugerencia semanal de compras: con el consumo aproximado por insumo, la app dice qué materiales o comidas comprar esta semana y cuánto puede costar (pedido el 2026-10-10, «para después») | **H34–H36** (movimientos de inventario y costo promedio, proyecciones, pantallas) | Necesita H34 (consumo real por insumo) y las recetas cargadas; sin ellas la cifra sería inventada (regla E2 de `docs/00`) |
| R35 | **Por pulir.** Un pedido marcado «pagado» no se puede volver a «sin pagar» sin dejar rastro: quién lo revirtió y por qué (a petición del cliente, error propio u otra razón), para que nadie cobre, marque, desmarque y se quede con el dinero (pedido el 2026-10-10) | **G01** (bitácora de acciones sensibles) y **G03/G05** (quién puede revertir; cuadre de caja) | Hoy el admin puede cambiar `payment_status` libremente (`trg_orders_payment_timestamps` solo fija las fechas). Diseño propuesto: la reversión exige un motivo de una lista cerrada que queda en `order_events` con el actor y, cuando exista Gerencia, un permiso aparte; el cuadre de caja (G05) muestra las reversiones del turno. Pendiente de decidir con el dueño si el admin también necesita motivo y si el cliente recibe aviso |
| R36 | Pulido para teléfono y tableta: letras algo más grandes y flujo propio en pantallas chicas | **H31** | El dueño lo detalla al terminar; se mide que no rompa el diseño (anotado 2026-10-10) |
| R38 | Respaldo de la base que se pueda recuperar (el dueño eligió el 2026-10-12 la opción A: gratis, cada noche, 30 días) | **Hecho** (2026-10-12) | `.github/workflows/respaldo.yml` + `npm run respaldo:llave`/`respaldo:abrir`; cifrado con age, llave privada en manos del dueño; restauración ensayada (`docs/08`). Falta copiar los archivos de Storage si crecen |
| R39 | Lista de pagos y obligaciones mes a mes y del año (sueldos, IESS, décimos, utilidades, formularios), con casilla «hecho» (pedido el 2026-10-12) | **G14** | Ya estaba contemplado como el calendario de obligaciones; queda descrito en el documento de nómina entregado al dueño |
| R40 | Importar los comprobantes electrónicos recibidos (facturas de proveedores) para registrar solas las compras de stock y del restaurante con su IVA (idea del 2026-10-12, «para después») | Después de **H27** | Se apoya en las compras ya registradas (H34) |
| R41 | Panel central para encender o apagar módulos por cliente y una tienda donde los restaurantes los compren (2026-10-12, «mini-proyecto aparte, después») | Fuera de esta hoja | Cada copia de la plantilla ya trae sus interruptores (H14); el panel central solo los movería a distancia |
| R42 | Pantalla de facturas enviadas al SRI con su estado, el PDF y el XML, y forma de validar sin emitir (2026-10-12) | **H27** (pantalla) y **H26** (validación con el XSD y el ambiente de pruebas) | Explicado en el documento del SRI entregado al dueño |
| R43 | Contabilidad completa: libro diario, mayor y balances con los ingresos, los gastos y la nómina (2026-10-12) | **G16a** (núcleo, hecho) y **G16b** (asientos automáticos) | DR35 decidido: D41 y `docs/36` |
| R37 | Semilla de datos simulados (unos meses de pedidos variados) para ver cálculos y pantallas con volumen | **Hecho** (2026-10-11, antes de H12); desde el 23-oct lo cumple **B5** | Desde el 23-oct lo cumple B5 (`npm run demo:operacion`, solo local, `docs/08`): meses de operación en todos los módulos. El primer sembrador (`npm run demo:sembrar` / `demo:borrar`, 11-oct: mismas RPC que el panel, marcas para borrar, probado en local y sembrado en producción a pedido del dueño, «como si fueran reales») se retiró el 28-oct con F-18, junto con la exención de su marca en la base (migración `20261028017000`); su generador puro (`lib/demo/`) sigue con sus pruebas |
| P1 | Fase 5 de `docs/12` | H01 (tipos y `npm audit` en CI), H04 (env, páginas de error, Sentry, Dialog base, `max-lines`), H05, H13a, H13b, H16, H17 y H28 (archivos grandes al tocarlos, según la tabla de la sección 2), H06 (`lib/csp.ts`), H08 (pg_cron), H31a y H31b (resto), H32 (nonces) | Regla del boy scout |
| P1 | Fase 6 de `docs/12` | **H33** | El Dialog base ya se hace en H04 |
| P1 | Fase 7 de `docs/12` | **H40** | Documentación continua desde H01; bucket privado en H14; variantes en H28; región en DR10 |
| P2 | Next 16 (postcss) | **H06** | DR9 |
| P2 | Contraseña mínima en el dashboard | **H01** | La hace el dueño; «Confirm email» queda activo con SMTP propio (DR21, H04) |
| P2 | MFA | **H09** | DR14 |
| P2 | `show_holder_id` | **H07** | DR11 |
| P2 | Región de Supabase | DR10 | Se mide en H02, se decide antes de H07 y se concluye en H40 |
| P3 | CI: actions a v5 | **H01** | Además: CLI fijada, `supabase/config.toml` versionado, `permissions`, `timeout` y `npm audit`; `edge-runtime` en H26 y `mailpit` en H27 |
| P4 | Razón social, RUC, correo y año en `lib/legal.ts` | **H07** | Se cargan desde el panel |
| P4 | Revisión LOPDP (la hace Claude con lista de control; el dueño aprueba) | Ya pendiente (textos actuales y v1.1, que se publica en H07) y **H14** (v2, que se publica en H18) | La v3 (factura) se revisa antes de H27 |
| P4 | «Aplicar ahora» cada mes | **H08** | Automático con pg_cron, con una función interna sin `is_admin()` y registro de ejecuciones |
| P5 | Multi-tenant (`docs/13`) | **H37a, H37b, H38, H39a, H39b y H39c** | Base mínima en H07 (DR12): las tablas nuevas nacen con `tenant_id` y policies por negocio; condicional según DR1 y DR31 |
| P5 | Finanzas avanzadas (`docs/17`) | **H34–H36** | Condicional según DR1 y DR31 |
| P5 | Geoanalítica (`docs/15`) | **H15a + H15b + H20** | — |
| P5 | 3D (`docs/14`) | **H28 + H29**, y **H30** opcional | — |
| P5 | IA de marketing (`docs/16`), Fases B–F | **H21–H24**, más la Fase F en paralelo | El lote semanal sigue; las consultas sueltas son sin IA |
| P6 | Prueba del dueño al final de cada bloque | Regla 17 | Una línea «Prueba del dueño» en cada bloque; en producción, salvo el bloque 11 (local) y el 12 (demo en local) |

**Otros pendientes del inventario que también quedan cubiertos**

| Pendiente | Fase |
|---|---|
| `customer_id` del admin en los pedidos del local | H11 |
| **Urgente (hallazgo del 2026-10-09):** `is_valid_billing_id` y `isValidCedulaOrRuc` exigen el módulo 11 a los RUC de sociedades, pero el SRI dice que esos RUC «no tienen una validación con un algoritmo específico» y que «ningún establecimiento está autorizado a desconocer la validez del RUC» (`docs/22` §2.4). Un cliente con un RUC de empresa válido puede quedar sin factura. Arreglo: al RUC solo se le valida el formato (13 dígitos, establecimiento distinto de `000`); la cédula sigue con su módulo 10 | ✅ Hecho el 2026-10-09 (migración `20261009200000`, D23) |
| Borrar un plato quita primero sus recetas y después el plato en dos llamadas desde el navegador (`MenuItemRow.tsx`), y los alérgenos se guardan borrando e insertando: si la segunda llamada falla, se pierden datos. Pasa a una RPC atómica | H28 (al partir `MenuItemForm`) |
| `customer_name` guardado para siempre en `order_events.note` | H11 |
| Conteos de invitados en `/admin/datos` | H11 |
| e2e de pedido de invitado y de pedido del admin | H04 |
| `delivery_fee` sin calcular | Hecho con DR22 (2026-10-12) |
| Bucket `payment-receipts` público | H14 |
| Cédulas sin cifrar | H16: la del programa de clientes frecuentes se guarda como HMAC y enmascarada; la de facturación queda limitada a facturar (regla 8) |
| Fecha de `PurchaseForm` en UTC | H05 |
| Borrar una compra no descuenta el inventario | H05 (`delete_purchase`) |
| `anonymize_old_orders` devuelve `forbidden` bajo pg_cron | H08 |
| Cinco `eslint-disable` en `components` y `app` | H13a (cuatro) y H31b (uno) |
| Lectura de `billing_id` desde marketing | H11, H12, H16 y H38 |
| Incoherencias de `docs/00`, `docs/08`, `docs/10`, `docs/12`, `docs/16` y `docs/20` | H01 (`docs/20:24,33-37,93-94` en H03; la recomendación de «Confirm email» de `docs/08` en H04) |
| Reglas F1, F2 y T7 de la revisión del estándar | F1 en H03, T7 en H04, F2 en H33 |
| Inglés de los 59 platos | H10 |
| Normalizar `variants` | H28 (DR27) |
| `ai_weekly_budget_usd` definido en dos lugares | H21 |
| Prueba manual pendiente de la F2 (compra → inventario, receta → stock, comprobante rechazado) | Prueba del dueño del bloque 1 |

## 6. Decisiones pendientes del dueño

*Se numeran DR1–DR32 para no chocar con las decisiones D1–D21 de `docs/09`. Cuando el texto dice «D20 de `docs/09`», se refiere a esa otra lista.*

| # | Decisión | Recomendación | Antes de |
|---|---|---|---|
| DR1 | Fecha de la defensa y alcance mínimo de la tesis | Dar la fecha ya. Este plan propone como camino de tesis los bloques 1 a 10 más H40 (sin H30) y deja el bloque 11 como trabajo futuro. **Pero** `docs/18` y `docs/19`, ya presentados al tutor, ponen la plataforma replicable (multi-tenant) y las finanzas avanzadas entre los objetivos y en el alcance mínimo defendible. Si el tutor los mantiene, el bloque 11 deja de ser condicional y hay que volver a contar las sesiones (unas 107,5). Si el alcance cambia, `docs/18` y `docs/19` se actualizan en el mismo commit. Mitigación ya incluida: desde H07, toda tabla nueva nace con `tenant_id default current_tenant_id()` y policies con `tenant_id = current_tenant_id()`, así que H37 solo migra las tablas viejas. Si no alcanzan las 8 semanas de evaluación de la IA, el bloque 7 sube justo después de H12 | H01 |
| DR2 | ¿Dominio propio o `ojo-del-amo.vercel.app`? | H02 publica con `NEXT_PUBLIC_SITE_URL` apuntando al host de producción de ese momento. Si `elojodelamo.com` es del negocio, el cambio va en el paso aparte «Cambio de dominio», justo después del bloque 1 y con permiso, porque toca la configuración de Auth (Site URL y Redirect URLs). Si no, se queda vercel.app y no se pone ese dominio en ningún lado. Los subdominios por negocio (H39a) solo existen con dominio propio | H02 |
| DR3 | ¿Google indexa solo el español, o también el inglés con URLs `/en`? | Solo el español por ahora. Más adelante, `/en` con `localePrefix: "as-needed"` y `localeDetection: false`, después de H10, si el turismo extranjero es un objetivo | H02 |
| DR4 | ¿Se traduce el panel? | Por partes: el menú lateral en H03, las pantallas nuevas nacen con `admin.*` y las viejas se traducen al partirlas. Cambia la regla «El panel sigue en español» de `CLAUDE.md` y `docs/00` | H03 |
| DR5 | Detección del idioma del navegador: ¿sugerir o cambiar solo? | Sugerir con un clic. Google puede ejecutar la página con un navegador en inglés, y un cambio automático lo llevaría a indexar el inglés | H03 |
| DR6 | ¿Quitar el enlace a `/admin/login` del footer público? | Sí. Es un cambio visual pequeño; el admin entra directamente por la URL | H03 | **Decidido por el dueño el 2026-10-09: sí, con el login único de G01.**
| DR7 | Si el visitante no eligió tema, ¿usar el del sistema? | Sí. Es coherente con `themeColor`, que ya sigue al sistema | H03 | **Decidido por el dueño el 2026-10-09: sí; se hace en G01.**
| DR8 | ¿Sentry gratuito? (un tercero recibe los errores) | Sí, sin datos personales y con filtro `beforeSend`. Se nombra en la v1.1 y su endpoint de seguridad sirve de colector de la CSP en H32 | H04 |
| DR9 | ¿Subir a Next 16 o posterior? | Sí, ahora (H06), antes de configurar la traducción, los mapas y los nonces | H06 |
| DR10 | ¿Región `ca-central-1` o `us-east-1`? | Medir el TTFB en H02. Mudarse solo si la base es el cuello de botella. **Decidido 2026-10-10 (H07): se queda `ca-central-1`.** Superada el 4-nov-2026 por D122 (`docs/09`): la producción pasa a `pbfzrteqrbbbzzordvgp`, en `us-east-1`, porque es el proyecto que el dueño administra, no por la latencia | H07 |
| DR11 | ¿Cuenta bancaria a nombre del negocio? ¿Mostrar la cédula del titular? | Cuenta del negocio con RUC, y `show_holder_id = false` si la cuenta es personal. **Hecho en H07:** se edita en Configuración → Pagos; la casilla explica por qué conviene apagarla con cuenta personal | H07 |
| DR12 | ¿Dejar lista desde ya una base mínima para varios negocios? | Sí: una tabla `tenants` con una fila; las tablas nuevas nacen con `tenant_id default current_tenant_id()` y con policies que ya incluyen `tenant_id = current_tenant_id()` (regla 13). **Hecho en H07** (`business_profile` y `business_hours` ya nacen así) | H07 |
| DR13 | ¿pg_cron o ejecución manual? (D20 de `docs/09` contradice a `docs/12`) | pg_cron, actualizando D20 de `docs/09`. **Hecho en H08** (2026-10-10): job mensual + botón manual; D20 y `docs/12` actualizados | H08 |
| DR14 | ¿MFA para el admin? | Sí, con interruptor y plan de recuperación. **Decidido 2026-10-10 («sí, hagámoslo») y hecho en H09**; la exigencia la enciende el dueño cuando registre su app | H09 |
| DR15 | ¿Qué idiomas activar primero? | **Decidido 2026-10-10 y hecho en H10:** inglés (ya existía), francés, italiano, alemán, portugués y chino, con Opus-MT en el navegador del admin (chino y portugués por pivote es→en); todos los nuevos marcados «revisar». Los nombres comunes se traducen («Oveja Negra» → «Black Sheep») y los platos típicos conservan su nombre («Yaguarlocro»). **Japonés pendiente:** ningún modelo gratuito usable en este runtime (probados M2M100, mBART-50, `opus-mt-en-jap` y una conversión de `opus-tatoeba-en-ja`); entra cuando exista uno | H10 |
| DR16 | ¿Encender mapa, clientes y envíos juntos, con una sola política v2? | No. El mapa (H15b) y los envíos (H17) se encienden al cerrar su fase, con la v1.1 (H07), porque su base legal es cumplir el pedido; así los datos por sector empiezan antes. La v2 (H18) es solo para el consentimiento opcional de clientes frecuentes, y la v3 (H27) para la factura. Cada versión usa el flujo de reaceptación que ya existe | H14 |
| DR17 | ¿Proveedor de mapas y buscador? | MapLibre con OpenFreeMap (sin clave ni costo). Pin y GPS, con Photon opcional. Plan B: mosaicos propios en PMTiles. Nada de Google Maps de pago | H15 |
| DR18 | ¿Sectores = parroquias, o sectores propios? | Parroquias urbanas (OSM o Municipio) ahora. Más adelante, sectores propios que unan parroquias | H15 |
| DR19 | ¿Cómo se identifica al cliente frecuente? | Por su cuenta web y por un programa con cédula y consentimiento en el local; las dos opcionales y sin marcar. Consumidor final solo agregado. Nunca perfilar a invitados ni usar la cédula de las facturas: la del programa se guarda aparte, como HMAC, y se muestra enmascarada | H14 |
| DR20 | ¿Qué se guarda de cada motorizado? | Solo alias y teléfono, con su permiso. Se borran al desactivarlo, en el plazo que fije la revisión LOPDP | H14 |
| DR21 | ¿«Confirm email» activo o no? | Activo: comprueba que el correo es de quien se registra, y el registro ya maneja `pendingConfirm`. Configurar un SMTP propio (el proveedor de DR25) en H04 y activarlo al publicar la v1.1, porque el correo por defecto de Supabase tiene un límite bajo de envíos y es solo para pruebas. Desactivarlo solo si no hay SMTP. Se corrige la recomendación de desactivarlo en `docs/08` (tabla «Configuración pendiente en Supabase») | H04 |
| DR22 | ¿La tarifa de envío entra en el total del pedido? | Sí: por sector, calculada en el servidor y mostrada antes de pagar, como línea aparte en finanzas. El costo del motorizado se registra aparte para medir el margen | H17 **Decidido por el dueño el 2026-10-12 y hecho (migración `20261012100000`):** por **distancia en línea recta** desde el pin del local, no por sector; tramos que el dueño edita en Configuración → Envíos (100 m $0, 300 m $1, 400 m $2 por defecto); más allá del último, «se acuerda por WhatsApp» o «no se entrega». La tarifa se suma al total en `create_order`; el admin puede fijarla a mano. |
| DR23 | ¿Cuánto tiempo se analiza a un cliente frecuente, y desde cuántos pedidos se le considera «frecuente»? | Ventana de 24 meses y un umbral configurable en Configuración → Marketing. Pasados los 24 meses, el perfil se desvincula o se agrega. Solo cuentan los pedidos posteriores al consentimiento. Todo va en el texto de la v2 | H14 |
| DR24 | Ajustes de la IA semanal | Clasificar con el formulario y con reglas, sin Haiku. El porqué de las compras con una plantilla. Ningún endpoint de «pregúntale a la IA». Tope semanal y por llamada, y cupo para «pedir variante» **Nota del 2026-10-15 (Fase 2 · arreglo de la IA, rama `fase/ia-arreglo`):** Claude Opus 5.5 rechaza la herramienta forzada, así que se pide por su nombre en modo estricto y la respuesta se valida contra el esquema (un reintento si no llega o no lo cumple). El tope semanal pasa a cuidarse en la base (migración `20261015040000`): va de 0 a 1,50 USD, cuenta lo gastado en la semana real de Quito y cada llamada reserva su peor caso (un solo intento, al precio de su modelo, con la herramienta y la escritura de caché) bajo un candado antes de hacerse. El respaldo ante negativas es otra llamada con su propio tope, y cada llamada (reintentos y respaldo incluidos) se cobra y cuenta para el tope semanal (`docs/16` §8 y §11) | H21 |
| DR25 | ¿Proveedor de correo? (correos de la cuenta, avisos de la IA y RIDE) | Un proveedor con plan gratuito y dominio verificado (SPF y DKIM), que se configura en H04 y pasa a ser el SMTP de Supabase Auth al publicar la v1.1, que lo nombra (DR21). Mientras tanto, el correo por defecto de Supabase | H04 |
| DR26 | SRI: ¿sistema propio? ¿Régimen? ¿Precios con IVA incluido? | Sistema propio, como pidió el dueño, con ambiente de pruebas primero y el contador. Confirmar si es RIMPE. Base = precio / (1 + tarifa), redondeada por línea | H25 |
| DR27 | Alcance final de la carta y de las variantes | Definirlo antes de H25. Un código SRI por plato. Las variantes pasan a modificadores en H28 y van en la descripción de la línea de factura | H25 |
| DR28 | ¿Dónde se firma la factura? | En una Edge Function de Supabase, si el spike funciona. Si no, en una ruta Node en Vercel | H26 |
| DR29 | ¿Cómo se hacen los modelos 3D, y para qué platos? | **Recorte de alcance que el dueño debe aceptar:** R15 pide que cualquier plato salga en 3D, pero el 3D y la personalización despiezada son primero para las 7 hamburguesas, con una sola como piloto (H29). Los otros 52 platos siguen con su foto (y con la personalización 2D donde tenga sentido), salvo que el dueño mande más imágenes y haya quién modele. Los modelos se hacen en Blender, con capas reutilizables a partir de fotos; pasar de imagen a 3D con IA abierta queda solo como experimento **Ajuste del 2026-10-09:** los modelos los hace el dueño con herramientas de GPT, con el formato de H29 (una malla por ingrediente); si entrega más platos con ese formato, entran sin cambiar el código | H28 |
| DR30 | ¿Hacer visible el `h1` sin JavaScript y los ajustes visuales de accesibilidad? | Sí, mostrándole los cambios antes. **Aprobados los cinco (Q-B9.5) y aplicados el 25-oct (B9.4):** axe sin excepciones, con WCAG 2.2 AA | H33 |
| DR31 | ¿Se vende la plataforma? ¿Se hacen finanzas avanzadas? | Multi-tenant solo si se va a vender o si el tutor mantiene ese objetivo (DR1). Finanzas avanzadas si el tutor o el dueño lo piden | H34 | **Decidido por el dueño el 2026-10-09: sí se vende («como esto es para vender»), así que el multi-tenant deja de ser condicional; las finanzas avanzadas siguen según DR1.** **Aclarado por el dueño el 2026-10-12:** no un multi-tenant en una sola base, sino una **plantilla**: cada restaurante es una copia del repositorio con su propia base, y se rediseña solo lo visual. El panel central para encender o apagar módulos por cliente y la tienda de módulos son un mini-proyecto aparte, para después (R41). **Hecho el 2026-10-12:** `lib/brand.ts`, regla C13, `npm run plantilla:revisar` y la guía `docs/34`.
| DR32 | ¿Licencia del repositorio? | Propietaria («todos los derechos reservados») si se piensa vender. Confirmar con la universidad | H40 |
| DR33 | ¿Dónde se crean las cuentas del personal? (hace falta la clave secreta de Supabase, que hoy la app no usa) | Una Edge Function de Supabase (`staff-accounts`) con la clave solo en los secretos de Supabase, que comprueba `has_permission('staff.manage')` y `aal2` antes de tocar nada; nunca en Vercel ni en el repo. Alternativa: una ruta Node en Vercel con la clave como variable, menos aislada | G04 |
| DR34 | ¿Qué puede hacer cada rol en detalle? (por ejemplo, si la cocina marca «en preparación» y «listo») | La tabla de `docs/25` §6.2: solo el encargado de caja crea y cobra; el empleado ve; permisos temporales con vigencia. Cada negocio arma roles propios con esos permisos. **Confirmada (Q-B9.1, 23-oct).** B9.1: Finanzas e Inventario ya se abren con permisos (migración `20261027120000`), y la Carta y los Gastos del local para roles propios (`20261027130000`); el hogar y Marketing siguen del dueño | G03 |
| DR35 | ¿El sistema lleva el libro diario completo (asientos de partida doble) o entrega al contador los asientos sugeridos? | **Decidido (2026-10-12/13):** libro diario completo, con los asientos automáticos en borrador que contabilidad aprueba (D41, `docs/36`) | G16a |
| DR36 | ¿Dónde corre el vigilante normativo? | GitHub Actions programado en el repositorio privado: gratis en el plan actual, trae `pdftotext` y OCR, tolera descargas lentas; escribe en Supabase por una RPC con una clave en los secretos del repo. Alternativa: Edge Function + pg_cron, más limitada para PDF grandes | G08 |
| DR37 | ¿Qué antivirus revisa los documentos del personal antes de liberarlos? (Supabase no escanea archivos) | Un servicio aparte (ClamAV en un contenedor pequeño o una API de escaneo) que avisa por webhook a una Edge Function; el archivo queda «en revisión» hasta el resultado y los infectados van a cuarentena. Sin ese servicio, G10 no se enciende | G10 |
| DR38 | Si alguien abre una URL que no existe, ¿se redirige al inicio o se muestra una página 404? | **Página 404 propia** con un botón grande «Ir al inicio» en la web pública: redirigir todo al inicio es lo que Google llama *soft 404* (lo penaliza y esconde los enlaces rotos). En `/admin`, una ruta desconocida muestra la 404 del panel con el menú visible y un botón al inicio del panel. Regla S11 de `docs/00`. **Decidido con la recomendación («apruebo todo», 2026-10-10) y hecho en H06d** | H06d |
| DR39 | Pedidos abandonados (nadie los cerró): ¿se cancelan solos y se anonimizan? | Sí: cancelar (devuelve stock) a los 3 días los `nueva` sin pagar y a los 7 el resto; anonimizar a los 90 como los demás. Si no, al menos fijar y documentar el plazo | H06b |
| DR40 | ¿Se cifran `profiles.cedula` y `orders.billing_id` en reposo? | Sí, en H16, con Vault y lectura solo por RPC de admin; si se decide que no, se escribe el riesgo aceptado con fecha en `docs/00` y se corrige la fila de `docs/10` | H16 |
| DR41 | Permiso para una RPC temporal de admin que lea `request.headers` en producción y se borre al terminar | Sí: es la única forma de saber qué cabecera trae la IP real antes de cambiar `client_ip()`; dura una conversación y queda registrada en `docs/10` **Hecho el 2026-10-10:** una sola llamada con la sesión del admin; llega `cf-connecting-ip` (Cloudflare delante de Supabase) y coincide con el único valor de `x-forwarded-for`; `x-real-ip` no llega. La RPC queda como diagnóstico solo del admin, documentada en `docs/02` | H06b |
| DR42 | ¿El pedido idempotente (`client_ref`) se hace en el bloque 2c o en H13a? | En 2c (H06b): toca stock y dinero, y el arreglo es una columna y tres líneas en `create_order` | H06b |
| DR43 | Al quitar `BUSINESS` de `lib/legal.ts` (H31b), ¿qué muestran la web, las páginas legales y los datos para Google si la base no responde? | Un respaldo mínimo y fijo (nombre comercial y WhatsApp, sin horario ni dirección) que no se desactualiza; la ficha completa solo sale de la base. La alternativa es dejar el respaldo completo y actualizarlo a mano cada vez que cambie. **Decidido «mínimo fijo» (Q-B9.6) y hecho el 25-oct (B9)** | H31b |

## 7. Datos y cuentas que debe entregar el dueño

**Empezar ya (tardan semanas)**

| Trámite | Lo necesita | Por qué empezar hoy |
|---|---|---|
| Fecha de la defensa y requisitos del tutor | DR1 y el orden del bloque 7 | Define si la IA sube de posición |
| Consulta al contador, con la investigación y las preguntas ya preparadas en `docs/22`: régimen del RUC (si es RIMPE negocio popular, se emiten notas de venta), IVA incluido, propina, tarjeta de débito o de crédito, tope de consumidor final, qué RUC de proveedor va en la factura con sistema propio y registro como proveedor si se vende | H25 (y H39) | Sin esas respuestas, el SRI no puede empezar |
| Comprar el certificado `.p12` (BCE, Security Data u otra entidad) y habilitar el ambiente de pruebas del SRI | H26 | Tiene costo y tarda días |
| Revisión de los textos legales con lista de control contra la LOPDP (la hace Claude y el dueño aprueba): los actuales y la v1.1; después la v2 y la v3 | Ya (v1.1, para H07), H14 (v2, para H18) y antes de H27 (v3) | La v1.1 desbloquea el mapa y los envíos; la misma persona puede revisar las tres |
| Decidir el dominio | H02 y el paso «Cambio de dominio» | Del dominio dependen el canonical, el sitemap, el correo y los subdominios de H39a |
| App de Meta (Instagram Business), clave de YouTube Data API y solicitud académica a TikTok | H24 | Las aprobaciones tardan semanas |
| Cargar las recetas (hoy `recipes` está vacía) | Inventario hoy; H21, H28, H34 | Sin recetas no hay stock real, cobertura ni costo por plato |
| Conseguir quién modele en 3D (él mismo o un freelancer), con fotos por capa | H29, H30 | Las fotos no son modelos 3D |

**Por fase**

| Dato o cuenta | Para qué | Fase |
|---|---|---|
| Ajuste del dashboard de Supabase: contraseña mínima de 10 caracteres («Confirm email» sigue activo, DR21) | Seguridad | H01 |
| Confirmar que el proyecto anterior de Supabase sigue eliminado; si existiera, rotar su `sb_secret_` | Seguridad | H01 |
| Acceso al DNS del dominio y aprobación del cambio | Cambio de dominio (si DR2 = dominio propio) | Paso aparte tras el bloque 1 |
| Acceso a Vercel (variable `NEXT_PUBLIC_SITE_URL`) y a Google Search Console | Sitemap e indexación | H02 |
| Enlace, categoría y nombre exacto de Google Business Profile | JSON-LD | H02 |
| Horarios día por día, feriados y excepciones | JSON-LD y Configuración | H02, H07 |
| Pin o coordenadas del local | JSON-LD, distancias y zonas | H02, H07, H15 |
| Logo en SVG y en PNG de 512 px o más | Logo, imagen para compartir e iconos | H02 |
| Fotos reales del local y de los platos, o aprobar la imagen provisional | Imagen para compartir, carta y 3D | H02, H28–H30 |
| Rango de precios y enlace de Uber Eats, si sigue vigente | JSON-LD | H02 |
| Probar en su celular y su PC, en claro y en oscuro | Validar el globo, el tema y las listas | H03 |
| Cuenta gratuita de Sentry | Avisos de errores | H04 |
| Cuenta del proveedor de correo con dominio verificado (DR25) | SMTP de Supabase Auth, avisos de la IA y RIDE | H04 |
| Confirmar que una compra mixta se registra como dos compras | Compras del hogar | H05 |
| Razón social, RUC, correo de privacidad y año de apertura | Configuración → Negocio (P4) | H07 |
| Datos de la cuenta bancaria del negocio | Configuración → Pagos | H07 |
| App autenticadora; un segundo admin o acceso al SQL Editor | MFA y recuperación | H09 |
| Lista de idiomas; revisar los nombres propios de los platos | Traducción | H10 |
| Sus 5 preguntas y 5 consultas reales de marketing | Casos de prueba y demo | H11, H12 |
| Aprobar la v1.1, la v2 y la EIPD; decidir cómo y quién pide el consentimiento en el local, y dónde se archiva el formulario firmado | Lote LOPDP | H07, H14, H16 |
| Zona de cobertura y radio máximo de entrega | Mapa | H15 |
| Motorizados (alias y teléfono, con su permiso) y tarifas por sector | Envíos | H17 |
| Tiempo para las pruebas del mapa, de los envíos y del lanzamiento de la v2 | Lote LOPDP | H15b, H17, H18 |
| Competidores, cuentas propias y revisar `ai/business-profile.md` | IA | H21 |
| Clave de la API de IA con límite de gasto puesto en la consola, y presupuesto semanal | IA | H22 |
| Tiempo semanal para aprobar o descartar propuestas; correo para los avisos | IA y evaluación de la tesis | H23 |
| Códigos de establecimiento y del punto de emisión de la web; cómo distinguir débito de crédito al cobrar | SRI | H25 |
| El `.p12` y su contraseña, cargados por él mismo en Configuración → Facturación, **nunca por el chat**; acceso al SRI en línea | Firma | H25, H26 |
| Correo remitente con dominio; visto bueno del contador para producción; aprobar la v3 | RIDE, términos y producción | H27 |
| Componentes y precios extra de las 7 hamburguesas | Personalización | H28 |
| Fotos de referencia (de frente, de costado y capas sueltas); visto bueno de cada modelo | 3D | H29, H30 |
| Aprobar los cambios visuales mínimos | Accesibilidad | H33 |
| Conteo físico inicial del inventario; presupuestos mensuales | Finanzas | H34, H35 |
| Decisión comercial de vender; contador y abogado (contrato de encargo y registro como proveedor) | Multi-tenant | H37–H39 |
| Formato de la universidad y ensayo con el tutor | Tesis | H40 |
| Responder DR38–DR42; dar el permiso de DR41 en la conversación en que se use; probar los casos de `docs/26` en producción al cerrar el bloque | Bloque 2c | H06b–H06d |
| Nombre de la sucursal y de la caja; respuestas del contador sobre establecimientos (`docs/25` §8) | Sucursales y cajas | G02 |
| Confirmar la tabla de permisos por rol (DR34) y decidir DR33 | Roles y cuentas del personal | G03, G04 |
| App autenticadora para cada persona del panel; probar con un empleado de prueba que luego se borra | MFA del personal | G04 |
| Umbral de diferencia de caja y fondo inicial habitual | Turnos de caja | G05 |
| Cargar el contacto del desarrollador como secreto en Vercel, Supabase y el runner, él mismo | Alertas de la plataforma (R32) | G07, G08 |
| Decidir DR36 | Vigilante normativo | G08 |
| Contador: las preguntas de nómina, declaraciones y activos de `docs/25` §8; bajar del portal los formatos que no son públicos (cargas batch del IESS, CSV del ministerio) | RRHH, nómina y activos | G12–G15 |
| Abogado: contrato de encargo, consulta a la SPDP sobre «gran escala» y acuerdos de confidencialidad (`docs/25` §8) | Antes de encender RRHH o de vender | G09, H39c |
| Aprobar la EIPD de RRHH y la política de capitalización de activos | Antes de encender `module_rrhh` y `module_activos` en un negocio real | G09, G15a |
| Su tiempo para la prueba manual en producción al final de cada bloque | P6 | Todos los bloques |

## 8. Decisiones de orden (desacuerdos resueltos)

- **Numeración:** A usaba H01–H23 y B usaba H00–H36 → se usa **H01–H40**, nueva, y no «Fase 5, 6…», porque `docs/12` ya usa esos números para otra cosa. Sus tareas quedan repartidas aquí.
- **Tipos regenerados en CI:** A los ponía en H01 y B en H06 → **H01**, porque es un paso de la CI y protege todas las migraciones que vienen.
- **Ajustes del dashboard** (contraseña y confirmar que el proyecto anterior sigue eliminado): A los ponía en H01 y B con el MFA → **H01**, porque no necesitan código y conviene hacerlos cuanto antes. «Confirm email» ya no se desactiva: pasa a DR21.
- **Regla de idioma del servidor:** A la ponía en la SEO y B en la fase de interfaz → **H02**, porque R1 exige un `html lang` determinista. H02 y H03 se publican juntas para que nadie pierda la sugerencia.
- **Matcher del middleware:** B lo ponía en la SEO y A al final → **H06**, cuando el archivo pasa a `proxy.ts`. Así la SEO no toca la sesión, como pide la restricción «no auth» de R1.
- **`robots.txt`:** B proponía `Disallow: /admin` con `Allow: /admin/login`, y A, ningún Disallow más una cabecera `X-Robots-Tag` → **se queda lo de A**, porque Disallow ocultaría el noindex a Google y el propio dueño escribió que Disallow no es noindex.
- **Panel traducido:** A decía «no hasta el multi-tenant» y B «por partes» → **por partes, si DR4 lo aprueba**. R3 pide la bolita en el panel, que sin traducción no haría nada visible, y el motor de H10 abarata el resto.
- **Red de pruebas:** A hacía un refactor grande al principio (4 sesiones) y B partía cada archivo junto con la función que lo usa → **las e2e, la robustez y el Dialog base van temprano (H04), sin refactor**. Cada archivo grande se parte en la fase que lo necesita, y lo que sobra en H31.
- **Dialog base:** A lo ponía temprano y B en la fase de accesibilidad → **H04**, para que los modales nuevos (Configuración, Marketing, despacho) nazcan accesibles.
- **Compras del hogar:** A las ponía después del refactor grande y B pronto y por separado → **H05, justo después de la red de pruebas**. Es la primera migración que toca dinero y ya está protegida por las pruebas.
- **Actualizar Next:** A la ponía temprano y B tarde → **H06, temprano**. Así la traducción (worker), los mapas y los nonces se configuran una sola vez y la alerta de postcss se cierra antes.
- **Configuración frente a robustez:** B ponía Configuración antes que la robustez y A al revés → **pruebas primero (H04) y Configuración en H07**, porque cambia de dónde leen sus datos el Footer, el Hero y el JSON-LD, y es mejor con Sentry y las páginas de error ya puestos.
- **Tabla `tenants` mínima:** A no la creaba (solo una función de lectura) y B sí → **sí, mínima, si DR12 = sí**: una fila, y las tablas nuevas nacen con `tenant_id` por defecto y con policies que ya incluyen `tenant_id = current_tenant_id()`. H37 cambia esa función para que lea el JWT y solo migra las tablas viejas.
- **pg_cron:** A lo ponía tarde («para que nazca completo») y B temprano → **H08**. El dueño deja de ejecutar «Aplicar ahora» a mano, y cada fase agrega su propio job con un `cron.schedule` idempotente.
- **MFA:** A lo ponía antes del SRI y B temprano → **H09**, antes del lote de datos personales y no solo antes de facturar.
- **Arreglo de `customer_id` y de `log_order_delete`:** A los ponía en el lote LOPDP y B en Marketing I → **primer PR de H11**. Corrige datos sin agregar una finalidad nueva, y Marketing necesita los segmentos bien contados. Lo protege la e2e de H04.
- **Explorador de consultas:** A no lo tenía (solo filtros fijos) y B le daba una fase propia → **H12**, con lista blanca y `/security-review`. Responde a las «consultas complejas con código» de R10.
- **Lote LOPDP:** A proponía «desarrollar por separado y publicar junto», y B interruptores con un lanzamiento → **interruptores sí, lanzamiento único no**. H14 prepara los textos y los interruptores y todo se despliega apagado, pero cada módulo se enciende cuando su texto ya está publicado: el mapa y los envíos con la v1.1 y los clientes frecuentes con la v2 (H18). Ver «Versiones de la política» más abajo.
- **Orden dentro del lote:** A hacía clientes → mapa → envíos, y B mapa → clientes → envíos → mapa de sectores → **mapa → clientes → envíos**, porque PostGIS en la CI es la mayor incógnita y conviene que falle pronto. El análisis de clientes va después de H18 (H19) y el de sectores después de H19 (H20, que cierra R10), cuando ya hay datos.
- **`NewOrderModal`:** A lo partía en el refactor temprano y B al final → **H13b, justo después del flujo público (H13a)**. Al reutilizar sus hooks, el mapa (H15b) y el campo de cliente frecuente (H16) se escriben una sola vez.
- **Bucket privado de comprobantes:** A lo ponía al final y B con el checkout → **H14**. Son datos personales y deben quedar cerrados antes de juntar datos nuevos; la subida ya vive en `lib/services` desde H13a.
- **Marketing II:** A lo hacía en una sola fase grande y B lo repartía → **dos fases pequeñas, H19 (clientes) y H20 (sectores y mapa)**.
- **IA antes del SRI:** los dos borradores ponían el SRI primero → **la IA B–D (H21–H23) va antes**. La evaluación de la tesis necesita 8 semanas reales, y los trámites del SRI (contador, `.p12`, ambiente de pruebas) tardan semanas. Si todo eso está listo y la defensa queda lejos, se puede invertir el orden, porque son independientes.
- **IA-E:** A la incluía en la fase de IA y B le daba una fase propia → **H24, una fase propia flotante** que entra cuando lleguen las aprobaciones de Meta, YouTube y TikTok.
- **SRI:** A lo hacía en una sola fase grande y B en tres → **tres fases (H25–H27)**, con el spike de A (Edge Function o ruta Node) al empezar H26.
- **3D:** A lo hacía en una fase con piloto y B en tres, con la personalización 2D primero → **tres fases (H28–H30)**. La personalización 2D da valor sin modelos, y el piloto de A es la primera hamburguesa de H29. H40 depende del piloto (H29), no de H30, que queda opcional para la tesis porque depende de imágenes y de quién modele.
- **Finanzas antes o después de la personalización:** A las ponía antes y B después → **después (H34)**, porque los modificadores cambian el consumo de ingredientes y el costo por plato.
- **Calidad antes o después de los módulos condicionales:** A la ponía después y B antes → **antes (H31–H33)**, porque finanzas y multi-tenant son condicionales y el camino de la tesis no debe depender de ellos. Los nonces (H32) ya no esperan al 3D: dependen de H06, H10 y H15, y H29 suma sus fuentes a `lib/csp.ts` cuando llegue, para que la seguridad no quede bloqueada por contenido.
- **Región:** A la decidía antes de Configuración y B antes del mapa → **antes de H07**, porque desde ahí entran extensiones, jobs, factores MFA y secretos que habría que recrear al mudarse.
- **Documentación de la tesis:** A la dejaba para el final y B la hacía continua → **continua (regla 16)**. H40 solo junta y completa.

**Cambios de orden de esta revisión** (después de la crítica del borrador y de las indicaciones del dueño):

- **Numeración de decisiones:** D1–D32 chocaba con D1–D21 de `docs/09` → **DR1–DR32**. DR21, que estaba reservado, pasa a ser «Confirm email».
- **«Confirm email» y correo:** el borrador lo desactivaba en H01 → **activo (DR21), con el SMTP del proveedor de DR25 configurado en H04 y activado al publicar la v1.1**, porque ese proveedor recibe el correo de cada registro y tiene que estar nombrado en la política. Por eso DR25 se decide antes de H04 y no antes de H23.
- **Versiones de la política:** el borrador hacía una sola subida en H18 → **v1.1 en H07, v2 en H18 y v3 en H27**. El mapa (H15b) y los envíos (H17) se encienden con la v1.1 sin esperar a los clientes frecuentes, y los datos por sector empiezan a juntarse antes. H15 y H17 ya no alimentan a H18; solo H16 lo hace.
- **Dimensión «persona» de R10:** el borrador la dejaba en H12 → **H19**, solo con clientes que dieron su consentimiento y después de H18. «Sector» va en H20, que hace la prueba completa de R10. Por eso H20 depende de H19.
- **Borrar una compra:** el borrador lo dejaba en H34, que es condicional → **H05, con la RPC `delete_purchase`**. H34 solo le agrega el movimiento inverso.
- **CSP central:** el borrador creaba `lib/csp.ts` en H10 → **H06, junto con Next, sin cambiar la política**. Así H10, H15 y H29 solo agregan lo suyo.
- **Nonces y 3D:** H32 dependía de H29 → **depende de H06, H10 y H15**; el 3D se suma después.
- **H40 y los modelos 3D:** H40 dependía de H30 → **depende de H29 (el piloto)**; H30 es opcional para la tesis (DR29 deja explícito el recorte a las 7 hamburguesas).
- **CI para lo que viene:** `supabase/config.toml` versionado y CLI fijada en **H01**; `edge-runtime` al empezar **H26** y `mailpit` al empezar **H27**, para probar la firma y el correo del RIDE.
- **Archivos grandes:** el borrador dejaba casi todo para H31 → **cada archivo se parte en la fase que lo toca** (tabla de la sección 2): `MenuItemForm` en H28, `registro/page.tsx` en H16, `OrderCard` en H17, y lo demás en H31a y H31b.
- **Fases demasiado grandes:** con S = 1, M = 2 y L = 3 sesiones, lo que pasaba de 3 se parte → **H13a/H13b, H15a/H15b, H31a/H31b, H37a/H37b y H39a/H39b/H39c**, sin cambiar los demás números.
- **Cambio de dominio:** el borrador lo hacía dentro de H02 → **paso aparte tras el bloque 1, con permiso**, porque toca la configuración de Auth de Supabase, que R1 prohíbe tocar.
- **Alcance de la tesis:** el borrador dejaba el bloque 11 como trabajo futuro sin más → **DR1 avisa que `docs/18` y `docs/19` lo incluyen** y que, si el tutor lo mantiene, se vuelven a contar las sesiones. Las tablas nuevas nacen desde H07 con policies por negocio para que esa decisión no obligue a rehacerlas.

**Cambios de orden de la revisión de Gerencia (2026-10-09, `docs/25`):**

- **Numeración propia G01–G15:** meter 16 fases nuevas entre las H obligaba a renumerar todo lo que ya se cita en commits, PR y documentos. Las G se intercalan como bloques (3b, 11b, 11c) y una fase en el bloque 6, y las H no cambian.
- **Gerencia básica antes que Marketing, el lote LOPDP y el SRI:** G02 marca cada venta con su sucursal (lo usan H11 y H20), G03 decide quién crea y cobra pedidos desde el panel (lo usa H13b) y H25 cuelga el establecimiento y el punto de emisión de `branches` y `cash_registers`. Hacerlo después obligaría a rehacer esas fases.
- **Bitácora y login único primero (G01):** la bitácora la usan todas las G, y el login único cierra DR6 y DR7, que el dueño ya decidió.
- **MFA:** H09 se queda donde está (el admin); G03 lo extiende al personal con otro interruptor, para no mezclar el riesgo de dejar al dueño fuera con el alta del personal.
- **Interruptores por negocio desde H14:** con `tenants` creada en H07 (DR12), los interruptores nacen con `tenant_id` en vez de ser globales y migrarse en H39a.
- **Clientes (G06) después de H19:** la ficha por persona solo existe con el consentimiento de H16 y H18 y con el análisis de H19; antes solo habría agregados.
- **Parámetros legales y vigilante antes que la nómina (G07 y G08 → G12):** ningún porcentaje vive en el código, así que la tabla de parámetros tiene que existir antes del primer cálculo.
- **RRHH y activos como bloques finales vendibles:** El Ojo del Amo no tiene empleados; se prueban con datos sembrados y casos de libro, y suben de posición solo si el dueño lo pide.
- **Multi-tenant ya no es condicional:** el dueño decidió vender (DR31). El conteo de sesiones del camino de la tesis se vuelve a hacer cuando el tutor confirme el alcance (DR1).

**Cambios de orden de la auditoría 2 (2026-10-09, `docs/26`):**

- **Bloque 2c antes del bloque 3:** H07–H10 construyen encima de `verificar-esquema.mjs`, de los límites por IP y de las pruebas de privilegios; arreglar eso después obligaría a repetir trabajo. Son ~7 sesiones y ninguna migración destructiva.
- **Lo que ya tenía fase se queda en su fase** (57 hallazgos): se anota en la tabla del bloque 2c para que cada fase lo lea al abrirse, sin reescribir 19 fases ahora.
- **Se adelantan de H33 solo los badges de estado** (i18n-a11y-perf-1): afectan al camino del dinero en el tema por defecto y el arreglo es acotado; el resto de accesibilidad sigue en H33.
- **Idempotencia del pedido en 2c y no en H13a** (DR42): toca stock y dinero.
- **Las reglas nuevas de `docs/00` entran en 🟡**, no en ✅: una regla sin verificación automática no se marca cumplida (T2).
