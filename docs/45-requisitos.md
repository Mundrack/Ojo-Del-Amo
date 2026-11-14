# 45 · Requisitos con la numeración del anteproyecto

**Estado:** revisado fila por fila el 25-oct-2026 (B9.5 del plan de cierre);
la base es del 23-oct (B4.6). Los requisitos funcionales (RF-01 a RF-06) y no
funcionales (RNF-01 a RNF-08) llevan la numeración del anteproyecto entregado el
22-oct-2026 (Q-B4.3): son seis RF, los que siguen el recorrido del dinero de
punta a punta. Cada uno apunta a las filas de `docs/23` que lo cumplen (con su
código y su prueba) y a las pruebas principales. Las 203 filas de `docs/23`
tienen requisito, salvo las de marketing y analítica (abajo).

## Requisitos funcionales

| Id | Requisito | Filas de `docs/23` | Pruebas principales |
| --- | --- | --- | --- |
| RF-01 | Gestionar pedidos del cliente | N1, N2, N5, N14, N17, N21, N22, N25, N35, N67, N68, N70, N90, N91, N105, N106, N109, N110, N115, N116, N117, N118, N119, N151; R11, R15 | `verify:schema` §5 y §6, `verificar-pedido-guiado.sql`, `pedido-guiado.spec.ts`, `tarifa-envio.spec.ts`, `visor-3d.spec.ts` |
| RF-02 | Operar las órdenes y la cocina en el panel | N6, N9, N53, N76, N93, N97, N98, N99, N108, N121, N122, N124, N152, N153, N154; R13, R20 | `verificar-ordenes-historial.sql`, `verificar-cancelar.sql`, `ordenes.spec.ts`, `nueva-orden-guiada.spec.ts` |
| RF-03 | Emitir comprobantes electrónicos al SRI | N8, N24, N34, N66, N104, N155; R14, R35 | `verificar-sri.sql`, `verify:schema` (facturación), las e2e de facturas y de Gerencia → Facturación |
| RF-04 | Gestionar reservas por cuentas con anticipo | N91, N92, N107, N125, N126, N127, N128, N162 | `verificar-reservas.sql`, `reservas-cuentas.spec.ts`, `reservas-panel.spec.ts` |
| RF-05 | Controlar inventario, compras y gastos | N2, N6, N33, N35, N83, N160, N164, N166; R16, R17, R34 | `verify:schema` §6, `verificar-inventario.sql`, `verificar-finanzas.sql`, `verificar-produccion-posible.sql` |
| RF-06 | Registrar contabilidad, finanzas y nómina de forma automática | N114, N123, N139, N162, N163, N165, N167; R19, R24, R25, R26, R27, R29, R33, R43 | `verificar-contabilidad.sql`, `verificar-activos.sql`, `verificar-rrhh.sql`, `verificar-sembrador-contabilidad.sql`, `-finanzas.sql` y `-activos.sql` (con la operación de seis semanas) |

## Requisitos no funcionales

| Id | Requisito (ISO/IEC 25010:2023) | Filas de `docs/23` | Cómo se mide (`docs/44`) |
| --- | --- | --- | --- |
| RNF-01 | Seguridad (confidencialidad, integridad y autenticidad) | N3, N4, N9, N10, N12, N18, N20, N26, N29, N45, N46, N47, N50, N55, N56, N63, N64, N65, N66, N80, N88, N96, N101, N102, N103, N146, N147, N148, N149, N150; R18, R21, R32 | `medir-calidad --db`, `verify:privileges`, `verify:schema` §2 y §4b |
| RNF-02 | Fiabilidad (disponibilidad y tolerancia a fallos) | N17, N19, N22, N24, N30, N42, N43, N62, N85, N87, N94, N95, N100, N142, N157 | `/api/health` y el monitor; respaldo nocturno ensayado |
| RNF-03 | Eficiencia de desempeño | N2, N49, N71, N159 | `rendimiento.spec.ts`, `verify:schema` §6, la carga (`scripts/carga/create-order.mjs`: p95 de a uno y 100 pedidos a la vez) y Lighthouse en local (`scripts/medir-lighthouse.mjs`) |
| RNF-04 | Capacidad de interacción | N15, N16, N28, N31, N32, N59, N120, N129, N130, N140, N158, N159; R3, R4, R30, R36 | `accesibilidad.spec.ts`, `celular-tableta.spec.ts` (también en WebKit con la pantalla de un iPhone 13), `teclado.spec.ts`, `rutas.spec.ts` |
| RNF-05 | Compatibilidad y flexibilidad (adaptabilidad) | N11, N13, N37, N48, N51, N52, N61, N111, N131, N132, N133, N134, N135, N136, N137, N138; R1, R2, R5, R14 | `i18n:check`, `i18n:revisar`, `i18n:completar`, `idiomas.spec.ts`, `idiomas-panel.spec.ts`, `traducir-textos.test.ts`, `completar-i18n.test.ts` |
| RNF-06 | Mantenibilidad | N27, N36, N55, N112, N113, N141, N161; R37 | `npm run check`, `test:coverage`, `medir-calidad`, el sembrador (datos de prueba reproducibles) |
| RNF-07 | Flexibilidad (escalabilidad y adaptabilidad) | N38, N39, N41, N60, N65, N109; R6, R23, R31 | `verificar-domicilio-cercano.sql`, la plantilla de `docs/34` |
| RNF-08 | Seguridad (responsabilidad) y protección de datos personales (LOPDP) | N7, N13, N21, N23, N40, N42, N44, N54, N58, N69, N72, N73, N74, N75, N77, N78, N79, N81, N84, N119, N124, N139, N156, N161; R7, R22, R25, R28, R33 | `verify:schema` (derechos y conservación), escaneo de secretos |

## Lo que no es un RF numerado

El anteproyecto deja en el alcance el módulo de marketing (produce guiones y
propuestas de texto, sin el video) pero no lo numera como RF: los seis siguen
el recorrido del dinero. Sus filas de `docs/23` (N57, N81, N82, N86, N89, N143, N144, N145, N168, N169, R8, R9, R10, R12)
quedan aquí, cubiertas por los RNF que les tocan: la seguridad de sus tablas y
funciones (RNF-01), sus topes de gasto de la IA (RNF-02) y la analítica sin
identificar a nadie, con k ≥ 3 (RNF-08).

## Actores

Los del diagrama de casos de uso del anteproyecto (Figura 8).

| Actor | Quién es | Qué hace en el sistema |
| --- | --- | --- |
| Cliente | Visitante, invitado o registrado | Ve la carta con el visor 3D y los alérgenos, personaliza el plato, arma el pedido guiado, paga y sube el comprobante, sigue su pedido y reserva; con cuenta, guarda sus alergias y ejerce sus derechos sobre sus datos |
| Dueño o gerente | El administrador, con segundo factor | Todo el panel; autoriza las devoluciones (el segundo paso), decide los ajustes sensibles con reautenticación fuerte y aprueba lo que pide cuatro ojos |
| Encargado de caja | Personal con el rol de caja | Cobra, verifica el comprobante, abre y cierra su turno y pide las devoluciones (el primer paso) |
| Empleado de cocina y atención | Personal con su rol | Registra la nueva orden, avanza el estado y corrige o quita un plato, en su sucursal |
| RRHH y Contabilidad | Roles del panel | El personal y la nómina; los libros contables, con los asientos manuales aprobados por otra persona |
| Motorizado | Quien lleva el domicilio | No entra al sistema: recibe el pedido por un enlace de WhatsApp ya escrito |
| Contador externo | Quien presenta las declaraciones | Consulta los reportes del periodo ya armados |
| SRI | El Servicio de Rentas Internas | Autoriza los comprobantes electrónicos (hoy, en el ambiente de pruebas) |
| Pasarela de pago | PayPhone | Cobra con tarjeta en línea; construida y apagada |

## Glosario

| Término | Qué quiere decir aquí |
| --- | --- |
| Pedido | Lo que el cliente arma y envía (en el local, para llevar, a domicilio o como reserva) |
| Orden | El mismo pedido visto desde el panel, con su estado de cocina y su estado de pago |
| Pedido guiado | El pedido en pasos a pantalla completa: qué pide, cómo lo quiere, dónde lo recibe, cómo paga y confirmar |
| Cuenta (de una reserva) | Cada grupo que paga por separado dentro de una reserva; reparte el anticipo |
| Anticipo | El 50 % de una reserva que se paga por transferencia para confirmarla |
| Comprobante de transferencia | La captura del pago que el cliente sube; sin ella la cocina no empieza |
| Factura electrónica | El comprobante tributario en XML firmado que autoriza el SRI |
| RIDE | La representación impresa (PDF) de una factura electrónica |
| Clave de acceso | Los 49 dígitos que identifican un comprobante ante el SRI |
| Nota de crédito | El comprobante que anula o corrige una factura ya autorizada |
| Punto de emisión y secuencial | De dónde sale cada factura y su número, sin huecos, que asigna la base |
| Consumidor final | La factura sin datos del comprador, con un tope de monto que fija el SRI |
| Insumo, receta y merma | Lo que se compra, lo que lleva cada plato y lo que se pierde (con motivo) |
| Variante, combo y personalización | Tamaños con su precio, el plato con acompañantes y los ingredientes que se quitan o se agregan |
| Turno de caja | El periodo entre abrir y cerrar una caja, con su fondo, sus movimientos y su conteo |
| Sucursal y entidad legal | El local donde se opera y la empresa (RUC) que factura por él |
| Módulo | Una parte del sistema que el dueño enciende o apaga sin desplegar (Caja, Envíos, Contabilidad…) |
| RLS y policy | La seguridad por fila de Postgres y cada regla que dice quién ve o cambia qué fila |
| RPC | Una función de la base que la app llama por la API; ahí viven las reglas de dinero, stock y permisos |
| `SECURITY DEFINER` | Una función que corre con los permisos de su dueño; por eso fija `search_path` y valida antes de actuar |
| Lista blanca | `scripts/funciones-publicas.json`: qué función ejecuta cada rol por la API |
| Migración | Un archivo SQL versionado que cambia el esquema; idempotente y sin borrar datos |
| Edge Function | Un programa que corre en Supabase cerca de la base (SRI, PayPhone, avisos, IA) |
| Idempotente | Que repetirlo no cambia el resultado (un cobro o una factura no se duplican) |
| Reautenticación fuerte | Contraseña, código de la app y motivo, pedidos por la base para un ajuste sensible |
| Cuatro ojos | Quien registra un asiento manual no lo puede aprobar |
| Asiento y periodo cerrado | Una línea del libro contable; un mes cerrado ya no admite cambios |
| Conservación | El plazo por el que se guarda cada dato personal antes de borrarlo o anonimizarlo |
| Anonimizar | Quitar lo que identifica a una persona y conservar el resto del registro |
| k-anonimato (k ≥ 3) | La analítica solo muestra grupos de al menos tres personas |
| LOPDP | La Ley Orgánica de Protección de Datos Personales del Ecuador (2021) |
| EIPD | La evaluación de impacto de un tratamiento de datos personales (`docs/31`, `docs/47`) |
| CSP y nonce | La política que dice qué scripts puede correr una página; el nonce es la marca de los propios |
| MFA y aal2 | El segundo factor (la app autenticadora) y el nivel de sesión que lo prueba |
| Hidratación | El momento en que React toma la página que llegó del servidor y la vuelve interactiva |
| `ci:local` | La revisión pesada en la laptop, contra un Supabase local, con su resumen guardado |
| Base sembrada | La base local del dueño con meses de operación de prueba (el sembrador de B5) |
