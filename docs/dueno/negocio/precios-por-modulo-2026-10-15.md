# Precios por módulo · El Ojo del Amo como plataforma

15 de octubre de 2026 · investigación de precios de Ecuador y Latinoamérica (páginas oficiales consultadas hoy), con una propuesta y la revisión de un crítico. Es una opinión para decidir, no una oferta: los precios se ajustan cuando midas tus horas reales con los primeros clientes.

**Nota del 15-oct, 09:00:** en producción los 11 módulos están encendidos, Caja incluida, así que el error de Caja (el cajero no puede cobrar en efectivo desde la tarjeta) sí afecta: lo arreglo esta mañana.

---

# Revisión de la propuesta de precios (15-oct-2026)

**Veredicto en tres líneas**
- La estructura sirve (planes, módulos sueltos e implementación) y las cuentas de la propuesta cuadran entre sí.
- El problema es que pone precio a cosas que todavía no han funcionado con nadie. Hoy la base de producción tiene datos de demostración y el sistema «todavía no se entrega» (`docs/10`). La factura SRI todavía no envía de verdad (falta tu firma .p12), ningún contador ha revisado la nómina ni la contabilidad, y la IA corre de verdad por primera vez el 19-oct.
- En Quito asustan dos cobros: el plan Completo (171,35 con IVA) y la implementación (200–400). Lo demás pide ajustes chicos.

## 1. Precios fuera de mercado
- **Profesional (102,35 con IVA) queda por encima de Restaurant.pe Regular (89 con IVA)**, que es su rival más parecido. La propuesta no lo ve porque compara el «núcleo» sin IVA contra Restaurant.pe con IVA. Se sostiene con la comparación correcta: Regular más fidelidad (38) más costos (28) da ≈ 155 con IVA. **Se queda en 89**, pero hay que venderlo con esa cuenta.
- **Completo (149) está alto.**
  - Con IVA es el 36 % de un sueldo básico (482).
  - En un local que vende 10.000 al mes con 5–15 % de margen, se lleva entre el 11 y el 34 % de su ganancia.
  - Restaurant.pe Regular más Contífico con nómina de 15 personas suman ≈ 131–146 con IVA.
  - **Baja a 129.**
- **Esencial (59) está bien, pero en el techo.** Compite con OlaClick Elite (59–70, con factura) y Restaurant.pe Basic (69 con IVA), no con Supay. No puede bajar mientras cada cliente tenga su propia copia.
- **RRHH a 15 con 5 empleados, más 2 por cada uno:** Contífico trae nómina de 15 personas dentro del plan. **Pasa a 25 con 15 empleados incluidos.**
- **Activos fijos (5) y Declaraciones (10) sueltos:** en Ecuador nadie los vende aparte. Activos va dentro de Contabilidad y Declaraciones dentro de RRHH.

## 2. Módulos mal agrupados
- **Personalización 2D cobrada aparte (10):** quitar o agregar ingredientes es básico en estos sistemas (Poster lo incluye) y los alérgenos son seguridad. **Pasa a la base.** El 3D sí va aparte, como servicio por plato, y todavía no hay ni un modelo hecho.
- **Marketing con IA solo dentro de Completo:** lo quiere quien busca vender más (el cliente de Profesional), no quien busca nómina. **Se vende suelto en cualquier plan (25) y va de regalo en Completo.**
- **El núcleo tiene precio (49) pero no se vende solo:** confunde. Sale de la tabla.
- **El plan Cadenas** es Completo más locales y empleados con otro nombre. Además promete soporte «el mismo día», que una persona sola no puede cumplir. **Pasa a fórmula: el plan más 30 por local.**
- **Finanzas avanzadas y Marketing no tienen interruptor** (no están entre los 11 de `lib/modules-pure.ts`). Sin interruptor no se pueden cobrar aparte, porque todo cliente los vería.

## 3. Lo que espantaría al primer cliente
- **Implementación de 200 a 400:** es dos o tres veces lo que cobran los sistemas ecuatorianos (WooRestaurante 60–120, Ciro 50–150), y Fudo, Poster y Supay no cobran nada. Con la propuesta, un Profesional empezaría pagando ≈ 447 con IVA. **Pasa a 150, 200 o 300, en 2 cuotas.** Las recetas las carga el restaurante con tu plantilla: son sus gramos, y ahí es donde se te van las horas.
- **Cobrar el SRI sin poder darlo:** la factura todavía no se envía de verdad al SRI (faltan tu firma .p12 y el visto del contador), y sin tu registro J62021002 no lo puedes vender. **Mientras no esté listo, el plan cuesta 10 menos.**
- **Muchos cobros chicos:** salen las facturas por volumen y las recargas de IA. Además, el tope de 6 USD está fijo en la base (`ai_monthly_cap_max`), así que vender recargas obliga a cambiar el código de cada copia.
- **Soporte «en horario de oficina»:** un restaurante falla el sábado a las 8 de la noche. Hay que decir qué pasa en ese caso.

## 4. Supuestos de costo dudosos
- **2 h de soporte al mes por cliente es optimista.** Cada arreglo de la plantilla hay que llevarlo a cada copia (merge, migración con respaldo, deploy y pruebas con su marca). Cada valor legal nuevo se repite a mano en cada copia (`docs/34` §6). Al principio serán 3–4 h. Cada hora extra cuesta 12 por cliente, y con 3 h el Esencial ya pierde plata.
- **Con 5 clientes, cada uno te cuesta ≈ 75, no 46–54**, porque tus 10 h fijas se reparten entre pocos. La columna de 100 clientes supone 210 h al mes, y eso ya no lo hace una persona.
- **Falta en el costo:**
  - vender: visitas, demos y pruebas, unas 5–10 h por cliente cerrado (estimación);
  - los clientes que no pagan o que cierran;
  - tu contador, el abogado y el registro en el SRI;
  - tus impuestos.
- **La IA (2–4 al mes) es una estimación:** la primera corrida real es el lunes 19-oct. El tope de 6 sí limita la pérdida.
- **Congelar el precio 2 años** antes de medir tus horas es un riesgo. **Mejor 12 meses.**

## 5. Lo que falta
- **Qué está listo para cobrar.**
  - Hoy no hay «números reales» que mostrar: El Ojo del Amo todavía no usa el sistema de verdad.
  - La Caja tiene un error conocido: con un turno abierto, el encargado no puede cobrar en efectivo.
  - Nómina, contabilidad y declaraciones tienen 54 preguntas abiertas para el contador y el abogado (`docs/25` §8).
  - Clientes frecuentes espera la política de privacidad nueva.
  - El 3D no tiene modelos y PayPhone todavía no existe.
- **Lo que no hace y te van a preguntar:**
  - no imprime comandas ni tirillas en impresora térmica (los sistemas ecuatorianos sí);
  - no se conecta con Uber Eats, Rappi ni PedidosYa (Restaurant.pe y Fudo sí);
  - sin internet no funciona.
- **Condiciones de la suscripción:** cobro por adelantado, qué pasa si el cliente no paga, sin permanencia, usuarios ilimitados, y que los datos son del restaurante y se los lleva si se va.
- **Cambios a medida:** con copias, cada cambio especial deja una copia distinta que tienes que mantener. Ponles precio o di que no.
- **La política de privacidad de cada restaurante** la tiene que revisar un abogado (`docs/34` §3). Eso lo paga el restaurante.
- **El argumento del ahorro** no dice quién le paga al motorizado. Funciona si el cliente paga el envío con la tarifa por distancia.

---

# Cuánto cobrar por el sistema (versión final)

Los precios van en **USD al mes, sin IVA**. Al cliente se le suma el 15 % (por ejemplo, 89 → 102,35). Si el restaurante declara IVA, puede usar ese IVA como crédito tributario; que lo confirme su contador.

## En corto
- **Tres planes:** Esencial 59, Profesional 89 (el que más vas a vender) y Completo 129. Para cadenas: el plan más 30 por cada local extra.
- **Implementación:** 150, 200 o 300, una sola vez y en 2 cuotas. **Pago anual:** 2 meses gratis (en Esencial, 1).
- **El piso:** con una copia por restaurante, cada cliente te cuesta entre 47 y 75 al mes contando tus horas. Por eso ningún plan baja de 59.
- **No cobres nada antes de que El Ojo del Amo use el sistema de verdad 1–2 meses.** Cada módulo tiene además sus propias condiciones (tabla 1).

## 1. Precio por módulo

| Módulo | USD/mes | Viene en | Antes de cobrarlo falta | La competencia cobra |
|---|---|---|---|---|
| **Base:** web con carta y pedidos (mesa, para llevar, domicilio, reservas), pagos, seguimiento, órdenes en vivo, inventario y recetas, gastos, finanzas básicas, 7 idiomas, roles, bitácora, Gerencia, automatizaciones y respaldo | 59 (es el Esencial) | Todos | Usarlo de verdad en El Ojo del Amo | Restaurant.pe Basic 69 con IVA; OlaClick Elite 59–70; CocinaTec 49 |
| Caja (turnos, arqueo, alertas) | Incluida | Todos | Arreglar el cobro en efectivo con turno abierto | Supay, Wanqara y CocinaTec la incluyen |
| Mapa de entrega | Incluido | Todos | Nada | EcuaVPS lo trae en su plan de 39 |
| Personalización 2D (ingredientes y alérgenos) | Incluida | Todos | Cargar los ingredientes y encenderla | Poster la incluye |
| Facturación SRI (factura desde el pedido, RIDE, notas de crédito) | Incluida (vale 10) | Todos | Tu registro J62021002 y 1–2 meses facturando en El Ojo del Amo | El Facturador del SRI es gratis; otros, 2–10 |
| Envíos (motorizados, tarifa por distancia, WhatsApp) | 20 | Profesional y Completo | Unas semanas de uso real | Fudo 30; Poster 19; Restaurant.pe 49 |
| Clientes frecuentes (fidelidad con consentimiento) | 15 | Profesional y Completo | Política nueva revisada por el abogado | Restaurant.pe 38; Loopy 25; Loyverse gratis |
| Finanzas avanzadas (margen por plato, resultados, flujo, presupuesto) | 15 | Profesional y Completo | Su interruptor | Restaurant.pe: costos 28, BI 49 |
| Marketing con IA (resumen semanal de la competencia, ideas y guiones) | 25 | Completo; suelto en cualquier plan | Su interruptor y 4–8 semanas de corridas reales | Metricool 20–25; Predis 19–32 |
| Contabilidad con activos fijos | 15 | Completo | Que el contador la valide | iConta 15–35 + IVA; Contífico 26–33 |
| RRHH con declaraciones (hasta 15 empleados) | 25 | Completo | Contador, abogado y evaluación de impacto (EIPD) | Contífico: nómina de 15 en planes de 37–49 |
| Sucursal extra | 30 por local | Cualquier plan | Nada | Bsale 35–43 |
| Visor 3D | Por plato (tabla 3) | Extra | Hacer el primer modelo y medir cuánto tarda | ARmenu ≈ £49 por plato (no confirmado) |

Cualquier módulo con precio se puede sumar suelto a un plan menor.

## 2. Planes

| Plan | Qué trae | Al mes | Con IVA | Al año | Para quién |
|---|---|---|---|---|---|
| **Esencial** | Base, Caja, Mapa, Personalización 2D y factura SRI, para 1 local | 59 | 67,85 | 649 (paga 11 meses) | Local sin domicilio propio que vende desde ≈ 7.000 al mes |
| **Profesional** (recomendado) | Esencial + Envíos, Clientes frecuentes y Finanzas avanzadas | 89 | 102,35 | 890 (paga 10) | Restaurante con domicilio propio que paga 23–30 % a las apps; vende desde ≈ 10.000 al mes |
| **Completo** | Profesional + Marketing con IA, Contabilidad y RRHH (15 empleados) | 129 | 148,35 | 1.290 (paga 10) | Restaurante con personal en nómina y contador; vende desde ≈ 15.000 al mes. Se vende cuando el contador lo valide |
| **Cadenas y empresas** | Cualquier plan + 30 por cada local extra + 2 por empleado desde el 16 | Ejemplo: Completo con 3 locales, 189 | 217,35 | 1.890 | De 2 a 5 locales; con más, se cotiza |

- **Frente a comprar los módulos sueltos:** el Profesional cuesta 89 en vez de 109 (18 % menos) y el Completo 129 en vez de 174 (26 % menos).
- **Frente a la competencia, con IVA:**
  - Esencial (67,85): casi igual que Restaurant.pe Basic (69) y OlaClick Elite (59–70).
  - Profesional (102,35): más que Restaurant.pe Regular (89), pero allá, sumando fidelidad y costos, se paga ≈ 155.
  - Completo (148,35): lo mismo que Restaurant.pe Regular más Contífico con nómina (≈ 131–146), pero aquí todo está conectado y trae IA.
- **Mientras la factura SRI no esté habilitada,** el plan cuesta 10 menos al mes y el local sigue con su facturador actual.
- **Todos los planes traen:**
  - usuarios ilimitados, respaldo diario y valores legales al día (SBU, IVA);
  - soporte por WhatsApp: si no entran pedidos o no se puede cobrar, respuesta en 2 h, todos los días de 11:00 a 21:00; las dudas de uso, de lunes a viernes.
- **Regla práctica (mi opinión, no un dato):** el sistema no debería costar más del 1 % de lo que vende el local. De ahí salen los «vende desde ≈ X al mes».

## 3. Extras

| Extra | Precio sin IVA | Nota |
|---|---|---|
| Implementación (una vez) | Esencial 150, Profesional 200, Completo 300; +50 por local extra | En 2 cuotas. Incluye su copia con logo y colores, la carta de hasta 60 platos desde su Excel (cada plato extra, 2), los pagos, 2 h de capacitación y un pedido de prueba. Las recetas las carga el restaurante con tu plantilla y tú las revisas en 1 h |
| Capacitación extra | 15 la hora | Remota |
| Cambio a medida | 20 la hora | Solo si no aparta su copia de la plantilla |
| Modelo 3D de un plato | A cotizar | Cuando hayas hecho el primero y sepas cuántas horas toma |
| Cobro con tarjeta en línea (PayPhone) | 50, una vez | Cuando exista |

- **Lo paga el restaurante aparte:**
  - su firma .p12 (≈ 20–36 por 1 o 2 años);
  - su dominio (.com ≈ 10,46 al año; .ec ≈ 35,70–91,69);
  - la comisión de PayPhone (5 % + IVA por cada cobro);
  - su contador y el abogado que revisa su política de privacidad;
  - sus equipos (celular, tablet o computadora).
- **No incluye, y hay que decirlo antes de vender:** comandas en impresora térmica, conexión con Uber Eats, Rappi o PedidosYa, ni funcionar sin internet.

## 4. Margen: cuánto te queda por cliente

El costo de cada cliente suma:
- su proyecto de Supabase y su parte de Vercel, el correo y GitHub;
- la copia demo;
- tus horas a 12 USD: 2 h al mes por cliente y 10 h fijas para mantener la plantilla.

| USD al mes, por cliente | Con 5 clientes | Con 10 clientes | Con 30 clientes |
|---|---|---|---|
| Te cuesta un Esencial o Profesional | 75 | 55 | 47 |
| Te cuesta un Completo (+3 de IA y +1 h de nómina) | 90 | 70 | 62 |
| Te queda con Esencial (59) | −16 | 4 (7 %) | 12 (20 %) |
| Te queda con Profesional (89) | 14 (16 %) | 34 (38 %) | 42 (47 %) |
| Te queda con Completo (129) | 39 (30 %) | 59 (46 %) | 67 (52 %) |

- «Te queda» es ganancia **además** de tus horas pagadas a 12. Si el soporte te toma 3 h y no 2, réstale 12 a cada fila: con eso el Esencial queda en pérdida. Es la puerta de entrada, no el negocio.
- **Con 10 clientes** (2 Esencial, 6 Profesional y 2 Completo): ≈ 330 de ganancia más 32 h tuyas (≈ 384) dan **≈ 714 al mes**, antes de impuestos.
- **Con 30 clientes** (6, 18 y 6): ≈ 1.230 más 76 h (≈ 912) dan **≈ 2.140 al mes**. Pero 76 h al mes es media jornada mientras estudias.
- **Costos fijos** (≈ 166 al mes: tus 10 h, Supabase, Vercel y la demo): se cubren con 4 o 5 clientes, casi todos Profesional.
- **Antes de llegar a 10 clientes, retoma el panel central o el multi-tenant** (R41, H37–H39). La infraestructura baja a ≈ 5–10 por cliente y dejas de repetir cada arreglo en cada copia. Con 100 clientes en copias serían 210 h al mes.
- **El IVA no es tuyo:** lo cobras y se lo pagas al SRI. Cobra por transferencia o débito, porque con PayPhone pierdes 5,75 %.

## 5. Lanzamiento

| Paso | Qué hacer | Sirve para |
|---|---|---|
| 1 | Que El Ojo del Amo use el sistema de verdad 1–2 meses, sin datos de demostración | Tener números reales y medir tus horas |
| 2 | Pasar a Vercel Pro (20 al mes) y Supabase Pro (25) | Poder cobrar: Hobby prohíbe el uso comercial, y Free pausa los proyectos y no respalda |
| 3 | Arreglar la Caja y programar los interruptores de Finanzas avanzadas y Marketing | Vender planes distintos |
| 4 | Contrato hecho por un abogado (encargo LOPDP, límite de responsabilidad, salida con sus datos) y permiso de la universidad para vender el código (DR32) | Firmar con el primer cliente |
| 5 | Preguntar al contador por tu RUC, tu régimen y si la suscripción lleva IVA | Emitir tu primera factura |
| 6 | Facturar 1–2 meses en El Ojo del Amo y registrarte como proveedor (J62021002) | Encender la factura SRI a los clientes |
| 7 | Que el contador valide nómina, contabilidad y declaraciones con un piloto | Vender el Completo |
| 8 | Preparar una demo con datos de ejemplo (`npm run demo:operacion`, que solo siembra la base local de la laptop; el `demo:sembrar` de antes se retiró el 28-oct) y una prueba de 14 días | Mostrar el sistema sin montar una copia (16–30 h) |
| 9 | Buscar 5 fundadores en Quito, de preferencia para Profesional con domicilio propio | Empezar |
| 10 | Medir tus horas por cliente durante 3 meses | Ajustar los precios desde el cliente 6 |

- **Primera venta realista:** en 2 o 3 meses (estimación).
- **Oferta de fundador:** implementación a mitad de precio, primer mes gratis y precio congelado 12 meses. A cambio pides un testimonio, permiso para contar su caso sin datos personales y 30 minutos al mes para decirte qué falla. No bajes la mensualidad: después cuesta subirla.
- **El argumento de venta:** un restaurante que vende 3.000 al mes por apps paga ≈ 690–900 de comisión (Uber Eats 23–29 %, Rappi 30 %). Si pasa el 20 % de esos pedidos a su web, ahorra ≈ 138–180 al mes, más de lo que cuesta el Profesional con IVA (102,35). Esto vale si el cliente paga el envío con la tarifa por distancia.
- **Tres riesgos:**
  1. Tus horas: con el modelo de copias, cada arreglo se repite en cada copia.
  2. La responsabilidad legal: una factura que no se envía puede costarle al restaurante hasta 4.820 (10 RBU), y un error de nómina termina en un reclamo laboral.
  3. La competencia barata: Supay (15–50 + IVA), Wanqara (6–34) y OlaClick (25–70). Vende por el ahorro frente a las apps y por tenerlo todo conectado, nunca contabilidad suelta a precio alto.

## Fuentes
- **Precios consultados el 15-oct-2026 en las páginas oficiales de:** Restaurant.pe (precios de Ecuador, leídos del código de su sitio), Fudo, OlaClick, CocinaTec, Supay, WooRestaurante, Wanqara, Siigo Contífico, iConta, Ciro, Bsale (México y Perú), Poster, Loyverse, Loopy Loyalty, Metricool, Predis.ai, Uber Eats Ecuador, la guía de Rappi, Supabase, Vercel, Resend y PayPhone.
- **Sin confirmar:** la comisión de PedidosYa en Ecuador, si Restaurant.pe factura con el SRI, si los precios de CocinaTec y OlaClick incluyen IVA, el precio de ARmenu, los precios de Runa y el costo del registro J62021002.
- **Del repositorio** (`C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo`):
  - `docs/10`: estado de cada módulo, datos de demostración y el error de la Caja;
  - `docs/16`: costo y topes de la IA;
  - `docs/22` §2.12: registro de proveedores;
  - `docs/25` §8: preguntas al contador;
  - `docs/34`: una copia por restaurante;
  - `lib/modules-pure.ts`: los 11 interruptores.
- **Estimaciones mías, no medidas:** tus horas, el costo por cliente, el tiempo de vender, la fecha de la primera venta y la regla del 1 %.