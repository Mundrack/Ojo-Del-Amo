# Decisiones y cambios · 29 y 30 de octubre de 2026

Lo que se decidió y se hizo mientras dormías, con el porqué y cómo se deshace.
Todo es **local**: nada se subió a GitHub ni a producción. Se actualiza en cada
reporte; la versión en PDF está en tu escritorio.

## 1. Las ramas en una sola (E1, 29-oct 01:35)

| Qué | Por qué | Cómo se deshace |
| --- | --- | --- |
| Rama única `integracion/2026-10-29` = lo publicado (`origin/main`) + los 10 commits que no están en producción | Pediste «todas las ramas en una sola, en local». Solo una rama tenía trabajo sin publicar | Borrar la rama; nada más depende de ella |
| Las **5 ramas del 15-oct no se fusionan** | Son copias de antes de PR ya publicados: cada commit tiene su gemelo en producción (verificado uno por uno, `ramas.md`). Fusionarlas duplicaría migraciones | No hay nada que deshacer; siguen ahí |
| `main` local puesto al día con `origin/main` (estaba 173 commits atrás) | Es solo mover una etiqueta local (avance rápido); así `main` es lo publicado | `git branch -f main respaldo/2026-10-29/main-local` |
| 11 etiquetas `respaldo/2026-10-29/*` y una copia completa del repositorio (`herramientas-claude/respaldos-git/2026-10-29.bundle`, 21 MB, verificada) | Antes de mover nada, un respaldo de todo | Son copias; se borran cuando quieras |

## 2. La corrida completa sobre una base nueva (E2, 29-oct 01:38)

| Qué | Por qué | Cómo se deshace |
| --- | --- | --- |
| Se pararon tu app local (`localhost:3000`) y tu ventana de funciones con el SRI de pruebas mientras corrían las pruebas; **volvieron a las 02:17**, en dos ventanas minimizadas («funciones locales (SRI de pruebas)» y «app local») | Las pruebas de punta a punta usan el puerto 3000 y necesitan las funciones en modo simulado, no con el SRI de pruebas de verdad | Ya están como estaban |
| La corrida completa: **11 de 12 pasos en verde** (las 371 pruebas de punta a punta y las 2 749 del esquema); la suite SQL dio 92 de 93 por F-252 | Es la prueba completa que pide la publicación (B10) | — |
| **Tu base restaurada a las 02:16** desde `2026-10-29-0140`: las 158 tablas con las mismas filas, tus 20 cuentas, tus módulos y el host de tus fotos | Es lo que exige el ciclo: tu base nunca se usa para la suite completa (F-106) | — |
| Se aplicó a tu base la **séptima migración** (`20261028021000`, «Agregar platos») a las 01:39, **con respaldo antes** | La restauración exige que tu respaldo y la base nueva tengan las mismas migraciones; el orden que fijaste para estas corridas (respaldo → base nueva → pruebas → restaurar → migraciones) termina igual: con todas aplicadas. Ya estaba ensayada en tu base con todas las pruebas en verde | No tiene «deshacer»: se restauraría el respaldo `2026-10-28-2240` (de antes de las 7 migraciones) |
| Dos respaldos verificados de tu base (`2026-10-29-0139` y `2026-10-29-0140`: 158 tablas, 58 963 filas, 190 migraciones) | El primero de la noche (con 189) quedó pisado por el segundo porque se tomaron en el mismo minuto (falla F-251, ya arreglada); por eso se tomó otro independiente | Son copias |

## 3. Arreglos de esta noche

| Falla | Qué pasaba | Qué se hizo |
| --- | --- | --- |
| **F-251** (Baja) | Dos respaldos de tu base tomados en el mismo minuto se pisaban sin aviso | La herramienta ahora agrega `-2`, `-3`… y nunca pisa una carpeta; con su prueba |
| **F-252** (Media) | «Agotado» (F-244) contaba como «se puede quitar» un ingrediente aunque Personalización estuviera apagada; apagada, nadie puede pedir «sin …», así que el plato salía disponible y al guardar fallaba. En tu base no pasaba (la tienes encendida); lo encontró la corrida sobre la base nueva | Migración nueva `20261029100000`: lo que se puede quitar solo cuenta con Personalización encendida, igual que al guardar; la prueba cubre los dos casos. Ensayada en la base nueva y en la tuya; **aplicada a tu base a las 02:20** con respaldo antes (`2026-10-29-0220`). Para ti no cambia nada (tienes Personalización encendida) |

## 4. Herramientas

- `herramientas-claude/sonda-rollback.mjs`: corre una consulta de prueba sobre
  tu base dentro de una transacción que **siempre** se deshace (se niega si la
  consulta intenta guardar). Es lo que usan los revisores para reproducir un
  hallazgo sin dejar nada.
- Las herramientas de PDF y de memoria pasaron del espacio temporal a
  `herramientas-claude/` (antes se perdían al cerrar la sesión).

## 5. La revisión de Órdenes, Contabilidad y nómina (E3 y E4a, 29-oct 02:18–03:20)

| Qué | Por qué | Resultado |
| --- | --- | --- |
| Tres revisores Opus para Órdenes (dinero y stock; estados y concurrencia; permisos y datos) y tres para Contabilidad, nómina y el Excel; **cada hallazgo lo intentó refutar otro agente (Fable)** con el código y con pruebas sobre tu base que siempre se deshacen | Tu regla: «no puedes inventarte nada, tienes que verificar todo» | 49 fallas nuevas en el registro (`docs/41`, F-253 a F-301), todas confirmadas salvo una que quedó como «plausible» (F-266); una se refutó y no entró. Informes: `ordenes.md`, `contabilidad.md`, `nomina.md`, `excel-del-contador.md` |
| **La nómina, rubro por rubro:** los casos N-1 a N-11 (mesero, solo SBU, impuesto a la renta, despido, jornada parcial, eventual, ingreso a mitad de mes, fondos en el aniversario, nocturno y feriado, multa, discapacidad) se calcularon a mano y se compararon con el sistema | Pediste que «todas y cada una» de las nóminas estén verificadas con los cálculos oficiales. En tu base no hay nóminas guardadas, así que se usaron personas sintéticas | **Coinciden al centavo.** El caso N-12 (enfermedad) destapó que el formulario trae por omisión «Paga el empleador» (F-293) |
| El Excel de tu contador se leyó **solo por su estructura y sus fórmulas** (nunca las filas de personas) | Es de otra empresa y tiene nombres y cédulas reales | Sus tasas son las mismas del sistema; tiene errores probables (viáticos en la base del IESS, un borde de 31 días) y no calcula el impuesto a la renta ni el nocturno. Ningún dato personal salió del archivo |
| Los parámetros oficiales de 2026, verificados en línea en las páginas del SRI, el IESS y el Ministerio del Trabajo | Pediste la documentación oficial | 20 de 23 con el texto oficial; faltan en el sistema las **suspensiones de jornada de 2026** (la próxima, el **20 de noviembre**, F-294) |

**Lo más grave que se encontró (se arregla esta noche, antes de la corrida de la madrugada):**

- Con tu sesión, un acceso directo a la base podía cambiar el turno de caja, la
  sucursal, el tipo, el cliente o el consentimiento de un pedido sin dejar
  rastro (F-264). Ninguna pantalla lo hace, pero la regla del proyecto es que
  la seguridad vive en la base: se bloquea para todos.
- Una reserva podía llegar a la cocina sin descontar sus insumos (F-255, F-265).
- Las alergias de un plato podían pasar a una cuenta de reserva sin el permiso
  de salud (F-272).

**Lo que decides tú o tu contador** está en el PDF de preguntas, con la opción
que recomiendo.

## 6. Los arreglos de esta noche (E6a, desde las 04:20)

Cada arreglo va en su propia rama, en una copia aparte del repositorio
(`../ojo-arreglos`), con su prueba, un ensayo sobre tu base que se deshace,
una «mutación» (la prueba nueva tiene que fallar sin el arreglo) y
`npm run check` en verde. Después se aplica a tu base **con un respaldo
antes** y se fusiona en la rama única. Lo valida todo junto la corrida
completa de la madrugada del 30-oct.

| Arreglo | Qué cambia para ti | Decisión | Aplicado a tu base |
| --- | --- | --- | --- |
| **A1** | Nada visible: tres avisos de calidad del código corregidos (el tope baja de 5 a 2, como pide la regla D25) | — | (sin base) |
| **A2** | Por un acceso directo a la base, a un pedido **solo se le cambia el estado**: nadie, ni tu sesión, mueve el turno de caja, la sucursal, el tipo, el cliente o el consentimiento sin pasar por una acción con su regla. La web sin sesión ya no puede ni leer pedidos. Una reserva no puede nacer ya «en la cocina» | **D51** | 04:47 (respaldo `2026-10-29-0447`) |
| **A3** | La cabecera de Órdenes muestra **«Ventas de hoy»** (la misma cifra de Finanzas, sin el 10 %) y **«Cobrado hoy»** (lo que entró hoy, con el 10 % y los anticipos), solo a quien ve Finanzas; la caja sigue viendo «Pagadas hoy». Con los datos del 28-oct: 134,35 de ventas y 933,50 cobrados, igual que Finanzas y su flujo | **D50** | 05:11 (respaldo `2026-10-29-0511`) |
| **A4** | Una reserva descuenta sus insumos al empezar en la cocina **aunque la receta del plato se haya cargado después de reservar** (antes no descontaba nunca) | **D53** | 05:31 (respaldo `2026-10-29-0531`) |
| **A6** | Los archivos CSV que descargas (Contabilidad, Finanzas, Marketing, Inventario) ya no pueden traer una «fórmula» escondida: una celda que empieza con `=`, `+`, `-`, `@` lleva un apóstrofo delante (regla S17). Importa porque el CSV de clientes lleva nombres escritos por los clientes en la web | S17 | (sin base) |
| **A7** | Al pasar un plato con alergias de una cuenta de reserva a otra, el permiso de salud pasa con él (antes la alergia quedaba en una cuenta sin permiso y nunca se borraba). Y la corrida de pruebas devuelve la tarea «Pedidos sin pagar vencidos» a como estaba | — | 06:07 (respaldo `2026-10-29-0607`) |
| **B1** | La configuración (`app_settings`, la cuenta bancaria) **solo se cambia por las acciones del panel**, que validan el valor, piden reautenticación donde toca y dejan rastro; un acceso directo a la base, ni con tu sesión, ya no puede. La web sin sesión no escribe en ninguna tabla, tampoco en las que se creen después. Tres revisiones automáticas nuevas lo vigilan. El README ya no nombra el correo de la cuenta de administración | **D55** | 06:37 (respaldo `2026-10-29-0637`) |
| **B2** | **Apagar** la exigencia del código de la app y **cambiar la cuenta bancaria ya guardada** piden tu contraseña, el código y un motivo; la bitácora guarda el cambio de cuenta con solo los últimos 4 dígitos. Encender la exigencia y cargar la primera cuenta no lo piden (pregunta 37) | **D56** | 07:00 (respaldo `2026-10-29-0700`) |

**«Producción posible»** (tu pedido de llevar «Con el stock actual podrías
generar…» a Inventario) entró el 29-oct por la noche (A8, D48), aplicada a tu
base a las 22:50 (respaldo `2026-10-29-2249`).

**Un incidente, sin efecto:** a las ~06:00, mientras el ejecutor de A7 probaba
las sentencias que pausan y devuelven la tarea «Pedidos sin pagar vencidos», un
comando mal escrito corrió fuera de la transacción que se deshace: la tarea
quedó **activa unos milisegundos** en tu base y volvió a pausada. Lo comprobé
después: no corrió ninguna vez (0 ejecuciones en las últimas 3 horas), no se
anuló ningún pedido y la tarea sigue pausada como antes.

## 7. Términos y condiciones (E10, adelantado)

| Qué | Por qué | Estado |
| --- | --- | --- |
| Borrador nuevo de los términos y de la política de privacidad en `docs/48-borrador-terminos-v2.md` | El texto vigente decía cosas que el sistema ya no hace (reservas «por WhatsApp», envío «no incluido», nada del 10 % ni del plazo de la captura) y callaba otras que sí hace | **No se publicó.** Cada afirmación está alineada con el sistema; otro agente (Fable) lo verificó y se corrigieron seis frases. Lo que decides tú o tu abogado lleva la marca TC-1 a TC-31 (preguntas 28 a 36). La prueba automática de los textos legales pasa contra el borrador |

## 8. Más arreglos de la mañana (B3 a B5)

| Arreglo | Qué cambia para ti | Decisión | Aplicado a tu base |
| --- | --- | --- | --- |
| **B3** | La bitácora decide si un gasto o una compra es **del hogar** por el registro mismo, así que Contabilidad ya no ve tus gastos del hogar en Gerencia → Bitácora (tampoco los registros viejos). Los cambios de rubro de un gasto quedan en la bitácora de Finanzas | **D60** | 07:21 (respaldo `2026-10-29-0721`) |
| **B4** | **Anular una compra** devuelve también el costo promedio del insumo al de antes (antes quedaba inflado y el costo de ventas subía) | **D58** | 07:32 (respaldo `2026-10-29-0732`) |
| **B5** | Un **plato nuevo nace oculto** y se muestra en la carta recién cuando sus alérgenos quedaron guardados; si algo falla, queda oculto y el editor no lo duplica al reintentar | **D59** | (sin base) |

## 9. El rol general para tu contador (A9, 08:17)

| Qué | Por qué | Cómo se usa |
| --- | --- | --- |
| **RRHH → Nómina → «Descargar el rol general (CSV)»**: una fila por persona y **52 columnas** (identificación, cargo, días, sueldo, cada tipo de horas con su cantidad y su valor, bono, décimos en el rol y acumulados, fondos, total de ingresos, aporte personal, base y retención del IR, anticipos, descuentos, multas, faltantes, neto, aporte patronal, IECE, SECAP, provisiones, vacaciones, el gasto del mes de cada décimo y el costo), con totales por RUC y uno general | Pediste que las nóminas se puedan descargar como guía para el contador; es lo que hace su hoja «ROL GRAL.». El gasto del mes de los décimos sale de **una sola función** que usa también el asiento de la nómina, así que el CSV y los libros nunca difieren (D54) | Pide un motivo (lleva cédulas y sueldos de todos) y queda en la bitácora. Se abre en Excel en español (separador «;» y coma decimal), sin fórmulas escondidas. Aplicado a tu base a las 08:17 (respaldo `2026-10-29-0817`). Falta probar en un Excel real cómo toma la cédula (pregunta para tu contador) |

## 10. Lo que salió mal: la laptop se suspendió (08:36–21:55)

| Qué pasó | Por qué | Qué se hizo |
| --- | --- | --- |
| A las 08:36 la laptop entró en **suspensión** (espera moderna de Windows) y volvió a las 21:55. Los dos agentes que trabajaban («Producción posible» y las correcciones de documentación) se colgaron, y los reportes de las 10:00, 15:00 y 20:00 no salieron a su hora. **Se perdieron unas 13 horas** | El programa que la mantenía despierta pedía solo «sistema activo»; en esta laptop, al apagarse la pantalla, Windows se suspende igual | El programa ahora pide también la **pantalla encendida** y lo renueva cada minuto. Los dos trabajos se relanzaron a las 22:00. Lo hecho antes de las 08:36 (revisión, 11 arreglos, rol general, términos) está guardado y aplicado; **no se perdió nada de eso**. Las correcciones de documentación del agente colgado quedaron sin guardar: otro agente las revisa una por una antes de guardarlas |

## 11. Tus respuestas del 29-oct (22:15) y lo que hice con ellas

| Tu respuesta | Qué se hizo |
| --- | --- |
| **Nómina: «todo como diga la ley»**, y los décimos mensuales o acumulados según lo que elija cada empleado en su ficha | El frente de nómina del lote de esta noche busca la fuente oficial de cada regla (la enfermedad, las suspensiones de jornada como el 20-nov, la enfermedad catastrófica de una carga, el salario digno) y la aplica citándola; y comprueba que los décimos se eligen por persona en su ficha, como dice el Código del Trabajo. Contabilidad sigue la norma contable (las vacaciones gozadas consumen su provisión) |
| **Orden registrada por error:** solo el admin la cancela y los ingredientes vuelven al stock, porque nunca se cocinó | Es el frente 1 del lote de esta noche; lo mismo para un plato agregado por error a una orden sin cobrar |
| **Las pruebas del SRI en local terminaron bien**; revisar todo el flujo y que el correo le llegue al cliente | A las 23:11 se borró tu firma electrónica de la base local (con respaldo antes, `2026-10-29-2311`, y su registro en la bitácora), se cerró tu ventana de funciones del SRI de pruebas y la app local (vuelve mañana con todo lo nuevo). El frente 7 revisa el flujo completo y el correo al cliente. **Tú:** vuelve a encender el análisis HTTPS de Avast cuando puedas |
| **Dos corridas completas el 30-oct** (~03:30 y ~17:00) | La de la madrugada se corre apenas se integre el lote de esta noche; la de la tarde valida lo del día |
| Tu pregunta: **¿hay que configurar algo para enviar las facturas por correo?** | Sí, una vez: la cuenta que **envía**, en Configuración → Integraciones → Correo. Con un Gmail del restaurante: «correo propio (SMTP)», `smtp.gmail.com` 465 y una **contraseña de aplicación** de Google (myaccount.google.com/apppasswords, con la verificación en dos pasos activa), no la contraseña normal. O Resend, con un dominio propio y su clave. Del cliente solo hace falta su correo en «Factura con datos». Sin esa configuración, en producción la factura se emite pero el correo no sale (queda anotado el motivo) |

## 12. Tus respuestas del 30-oct (08:50) y lo que hice con ellas

Me diste **autorización completa** hasta terminar: lo técnico lo decido yo con
la opción recomendada, registrada en `docs/09` y reversible; a ti solo te
llega lo realmente crítico (lo del contador y los términos).

| Tu respuesta | Qué se hace |
| --- | --- |
| **1 · Orden registrada por error:** solo el admin, desde su cuenta y con sus credenciales, la cancela diciendo que no se cocinó, y solo así los insumos vuelven al stock | Lote 1, frente 1 |
| **2 · Plato agregado por error:** si no entró a la cocina, se edita sin problema; si ya entró y el cliente quiere el suyo, se agrega el correcto y el equivocado se marca «dado por error» (merma), con historial que ve el admin | Lote 1, frente 1 |
| **3 · Corregir un cobro con factura:** como diga la ley, fácil de usar, explicado con casos, y la seguridad sobre todo | Lote 3, con la norma del SRI citada y un manual de casos |
| **4 y 5 · Lo recomendado** | La mesa abierta al cambio de turno pasa al turno siguiente (lote 2b). El contacto y las alergias de un pedido cobrado que nadie cierra se borran igual al plazo (lote 1, frente 2) |
| **6 · Un domicilio despachado no vuelve a la cocina** | Lote 2b: la base lo impide; se entrega lo que se pidió |
| **7 · Contabilidad:** «lo que diga la ley… revisado, contrastado y recontra revisado» | Lote 1 (frentes 4 y 5) y, en el lote 3, una segunda revisión independiente de toda la contabilidad |
| **8 · La cédula:** buscar en todas las sucursales está bien; al ponerla deben salir nombre, correo y lo demás | Los datos de la factura se guardan 7 años (lo pide el SRI) y de ahí sale esa búsqueda. Los 90 días son solo del contacto de cada pedido (teléfono, dirección, notas, alergias y captura), no de la cuenta: **ninguna cuenta se borra por estar inactiva**. Las alergias guardadas en la cuenta y la fidelidad se borran tras 24 meses sin pedidos |
| **9 · Borrar lo que ya no se necesita** | Las ramas viejas se borraron (estaban publicadas o guardadas en etiquetas). Los restos de pruebas de tu base se borran con un script ensayado y un respaldo antes |
| **10 · La corrida extra** | Dos corridas completas hoy, después de integrar cada lote |
| **14 · Que no se duplique: información conectada** | Los sueldos salen solo de la nómina de RRHH, y Contabilidad y Finanzas leen ese mismo dato. Se quita el gasto de prueba «PRUEBA · Sueldos del personal» (2 100 al mes) de tu base y del sembrador |
| **El juego, si hace falta espacio** | No hizo falta: hay 66 GB libres |
| **SRI: ¿cómo funciona el ambiente de pruebas?** | No hay app que descargar: es un servidor real del SRI (`celcer.sri.gob.ec`) que recibe la misma factura firmada que producción y la revisa con las mismas reglas, pero sin valor tributario. Tus pruebas sí fueron ahí: el 22-oct 8 autorizadas, el 25-oct 9 y el 28-oct 33, más 3 rechazadas («El contribuyente no es Agente de Retención», ver preguntas) y 2 pendientes. Las otras ~1 200 facturas de julio a octubre de tu base son del sembrador. La prueba final real necesita tu firma: la subes tú al final, emitimos una o dos y se vuelve a quitar |

## 13. Lo que decidí con tu autorización (opciones recomendadas)

Cada una queda en `docs/09` con su número y se puede revertir. Los números son
los del PDF de preguntas.

| Pregunta | Qué se decidió | Dónde |
| --- | --- | --- |
| 13 (F-255) | Las cinco cuentas de las reservas de prueba se quedan como datos de prueba (no se ajusta el inventario) | — |
| 37 (F-334, F-335) | La primera cuenta bancaria también pedirá contraseña, código y motivo | Lote 2b |
| 38 (F-317) | La fecha de una compra nunca es futura; hacia atrás, solo dentro del mes abierto o 7 días. Lo demás, con un ajuste | Lote 2a |
| 39 (F-318) | Una compra va en la unidad del insumo hasta que existan conversiones | Lote 2a |
| 40 (F-326) | Todo ajuste que baja el stock lleva motivo, como la merma | Lote 2a |
| 41 (F-324) | El último día de un gasto no puede ser anterior al primer mes abierto de Contabilidad | Lote 2a |
| 42 (F-325) | Solo quien maneja el inventario cambia el objetivo de producción de un plato | Lote 2a |
| 43 (F-327) | Archivar un insumo pide stock 0 | Lote 2a |
| 44 (F-321) | La baja de un bien con fecha de un mes cerrado se rechaza; lo anterior, con un asiento del contador | Lote 2a |
| 45 a 48 (F-303 a F-306) | El Inicio y Finanzas dan la misma utilidad, sin IVA y restando la nómina; «Salud financiera» se renombra y se explica | Lote 1, frente 5 |
| 50 (F-312) | Copia de la factura al correo del restaurante, con su campo en Configuración → Facturación | Lote 1, frente 7 |
| 51 (F-331) | Los datos de las pruebas automáticas de tu base se borran, con respaldo antes | Script ensayado, lote 2b |
| 52 (F-336) | Tus pruebas del SRI ya terminaron, pero el «despertador» sigue sin crearse en tu base local, porque haría que las tareas llamen de verdad a servicios externos (SRI, IA, correo); Automatizaciones avisará que en esta base no hace nada | Lote 1, frente 7 |
| 53 (F-342) | Marketing → Platos cuenta por fecha de venta, como Finanzas | Lote 2a |
| 54 (F-340) | Los días de la compra sugerida pasan a Configuración → Operación | Lote 2b |
| 55 (F-349) | La web no ofrece transferencia si no hay cuenta bancaria, y Configuración → Pagos lo avisa | Lote 1, frente 9 |
| 57 (F-355, F-356) | El código que solo usan las pruebas se mueve a `tests/` | Lote 3 (limpieza) |
| 58 (F-345) | Lo publicado y los videos se conservan 365 días | Lote 2a |
| Marketing (§9.4 del plan) | Lo que se manda y lo que vuelve de la IA se guarda 180 días y se ve en el panel; Facebook entra en las redes que eliges en tu perfil | Lote 2a |

## 14. Lo que salió mal el 30-oct

| Qué pasó | Qué se hizo |
| --- | --- |
| Hacia las 00:25 la laptop se apagó sin cargador, a mitad del lote 1: estaban la auditoría del registro de fallas y los nueve planes; los nueve ejecutores quedaron a medias | Se retomó a las 09:26 con lo ya hecho guardado; cada ejecutor revisa primero su trabajo a medias antes de seguir |
| **Error mío (09:23):** al retirar dos copias de trabajo terminadas se vació la carpeta de dependencias del proyecto (`node_modules`), porque esas copias tenían un enlace a ella | No se perdió código ni datos: se reinstaló con las mismas versiones en 41 s y `npm run check` volvió a dar lo mismo (1 615 pruebas). Quedó escrita la forma segura de retirar una copia (quitar el enlace y comprobarlo antes) |

## 15. 3-nov: el lote 1 integrado y aplicado

Los nueve frentes del lote 1 (trabajados el 30-oct) se juntaron el 3-nov en la
rama única `integracion/2026-10-29`, uno por uno y en orden, con
`npm run check` en verde al terminar (1 892 pruebas). **Sus 16 migraciones se
aplicaron a tu base local el 3-nov a las 14:48**, con el respaldo
`2026-11-03-1448` tomado justo antes; tu base queda con 217 migraciones. Nada
se subió a GitHub ni a producción.

| Frente | Qué cambia para ti | Decisiones |
| --- | --- | --- |
| **1 · Orden o plato registrados por error** | Una orden registrada por error la anulas tú, desde tu cuenta y con tu contraseña, y sus ingredientes vuelven al stock sin merma. En una mesa sin cobrar, «Más» → «Quitar un plato sin cobrar»: el registrado por error sale sin merma (con la cocina empezada, solo tú) y el que salió equivocado sale como merma, con su historial. El aviso de «Revertir pago» con factura ya no manda a «cancelar» | D61, D62 |
| **2 · Datos personales** | El teléfono, la dirección, las notas y las alergias de un pedido se borran a los 90 días aunque nadie lo haya cerrado, cada madrugada a las 03:15, con un aviso de los cobrados que nadie marcó «Entregado». La cédula en «Cobrar» trae el nombre, el correo y la dirección de la última factura (7 años, cualquier sucursal) o, si no hay, el nombre y el correo de la cuenta del cliente | D63, D64 |
| **3 · Nómina como dice la ley** | La enfermedad se registra repartida: los 3 primeros días los paga el restaurante, al 100 %, y desde el 4.º el IESS. Lo trabajado en las suspensiones de jornada (2-ene, 26-jun y 20-nov-2026) va con el 100 %, como un feriado. El salario digno cuenta las utilidades del año anterior y te recuerda el 31 de marzo. La nómina avisa si una sucursal no tiene su cantón de feriados | D65, D66, D67 (provisionales: las confirma tu contador) |
| **4 · Contabilidad según la norma** | Las vacaciones gozadas salen de su provisión y no se cuentan dos veces; un décimo acumulado deja su provisión en cero al pagarlo; las conciliaciones comparan lo mismo; un gasto anulado sale también de los libros; el método de inventario ya no cambia con asientos aprobados; el CSV de los estados trae sus totales | D68, D69, D70 |
| **5 · Finanzas e Inicio** | El Inicio y Finanzas dan la misma «Utilidad del mes», sin IVA y restando la nómina; un gasto terminado o que empieza después ya no cuenta; «Salud financiera» se llama ahora «Meses de costos cubiertos»; el flujo de caja muestra cada devolución el día que se hace y resta la nómina cerrada; Resultados resta «Salidas y utilidades» | D57, D71, D72, D73 |
| **6 · Cobro, servicio y avisos** | «Cobrar» cobra el total que viste: el 10 % lo calcula la base, el servicio de un ticket es el de todos sus platos y, si el total cambia con el cuadro abierto, te avisa y no cobra hasta que uses el total nuevo. El panel en vivo se entera de los pagos del anticipo y al motorizado, y el cliente ya no ve lo interno de su pedido | D74, D75, D76 |
| **7 · Facturación y el correo al cliente** | Configuración → Facturación muestra el ambiente real, deja fijar el primer número de cada punto (mientras no haya emitido), guarda el correo que envía y una copia para el restaurante, y revisa las tarifas de IVA con la tabla del SRI. Cambiar el RUC del proveedor pide tu contraseña, el código y un motivo. Si una tarea no puede despertar su función, Automatizaciones lo avisa | D77, D78 |
| **8 · Seguridad** | Apagar los límites de intentos del público pide tu contraseña, el código y un motivo; Contabilidad ya no muestra mensajes técnicos de la base; el escáner de secretos reconoce más llaves; en esta laptop el build se arma con `ci:local` | D79, D80, D83 |
| **9 · La web pública** | La carta del pedido marca «Agotado»; el permiso de salud dice el plazo real; el paso «Dirección» dice lo que pasará con el envío; el pedido solo acepta la versión vigente de los términos; sin cuenta bancaria guardada, la web no ofrece transferencia | D81, D82 |

**Al juntarlos (D83 y D84):** dos parejas de frentes cambiaban la misma función
de la base (una de Finanzas y la que crea los pedidos) y la segunda borraba en
silencio lo de la primera; cinco pruebas lo atraparon y se armaron en cadena.
Al ensayar, la regla nueva para leer los ajustes de un pedido pasó a mirar
también el negocio. Queda una pregunta para tu contador (F-366): la parte de
los décimos y las vacaciones de una salida que la provisión no cubre va al
gasto en los libros, pero «Salidas y utilidades» de Finanzas no la resta. En
tu base no cambia ninguna cifra: tus 4 liquidaciones están anuladas.

Las decisiones D61 a D84 están en `docs/09`, cada una con cómo se deshace.

**Cómo se probó:** cada frente con su prueba nueva (que falla sin el arreglo),
ensayos sobre tu base que siempre se deshacen, «mutaciones» (cada regla rota a
propósito, para ver que la prueba la atrapa) y otro agente (Fable) que intentó
refutar el trabajo. Al juntarlos, las 16 migraciones se ensayaron juntas sobre
tu base: con tu base como estaba el 30-oct, 89 de 91 suites en verde y las
otras dos con sus diferencias conocidas. El 3-nov tu base cambió (se
encendieron nueve módulos, la sucursal pasó a Quito y se cargó una firma del
SRI) y por eso algunas pruebas que usan tu base fallan, con el lote y sin él:
no es del lote (F-365).

**Lo que tienes que saber ahora:**

- **Transferencias:** tu base local no tiene cuenta bancaria guardada, así que
  la web ya no ofrece transferencia y, por eso, domicilio y reservas salen
  apagados hasta que la guardes en Configuración → Pagos (D82). Antes de
  publicar hay que confirmar la cuenta real de producción.
- **Datos personales:** la tarea diaria «Contacto de los pedidos vencido» corre
  por primera vez el 4-nov a las 03:15.
- **RRHH y Contabilidad:** hay dos avisos legales nuevos por confirmar (las
  suspensiones de jornada de 2026 y el plazo del salario digno) antes de
  aprobar una nómina de 2026 o unas utilidades.

**Lo que falta:**

- La corrida completa sobre una base nueva (E11): todas las pruebas de punta a
  punta y del esquema, con tu base respaldada antes y restaurada después.
  Hasta entonces, las fallas del lote 1 siguen «abiertas» en el registro.
- Reiniciar las funciones locales y ver llegar la copia del correo de una
  factura de prueba (frente 7).
- Al publicar: desplegar las funciones `compliance-reminders` y
  `sri-invoices`.

**El registro de fallas, al día (3-nov):** sus filas ya dicen que el lote 1
está aplicado, lleva las correcciones de la auditoría del 29-oct que seguían
vigentes y suma 20 fallas: 9 de la revisión de Datos personales (F-367 a
F-375) y 11 que dejó el lote 1 (F-376 a F-386). Casi todas son de gravedad
baja; una es media (F-370: no hay cómo atender en el panel una solicitud de
datos de alguien sin cuenta) y una es alta pero no ocurre hoy (F-380: «Borrar
mi cuenta» y las alergias de una línea sin permiso; en tu base no hay ninguna
así). Ninguna fila lleva datos personales.

## 16. 4-nov: los lotes 2a, 2b, 3, 4 y 5 integrados, tu local limpio y las corridas completas

Con tu permiso para decidir sin preguntarte («no me preguntes nada, sigue
hasta terminar», 3-nov) y tu pedido del 4-nov («COMIENZA»), todo quedó
integrado en `integracion/2026-10-29` y aplicado a tu base local, con un
respaldo antes de cada paso. Sin push y sin tocar producción.

| Lote | Qué entró | Decisiones (`docs/09`) | Migraciones |
| --- | --- | --- | ---: |
| 2a | «Cuándo vendo» en Finanzas; Marketing a fondo (lo que se manda a la IA y lo que vuelve, red, formato y hashtags, perfil de marca, competencia, video subido); Gastos, Inventario y Activos | D49, D85 a D92 | 9 |
| 2b | Caja (la mesa al turno siguiente), el domicilio que no vuelve a la cocina, el orden de la cocina en la base, corregir un cobro con factura según el SRI, la segunda revisión de la contabilidad, índices y rangos, la limpieza de restos de pruebas | D52, D93 a D106 | 11 |
| 4 | El pulido de la revisión visual (102 hallazgos): formatos en español, bitácora legible, una proyección, celular | D109 a D113 | 6 |
| 5 | La nómina confirmada con la ley (dos investigaciones separadas con fuentes oficiales) y las sucursales revisadas | D114 a D116 | 3 |
| 3 | El código muerto fuera, una sola puerta tipada para la base y la documentación al día | D107, D108 | 0 |

- **Tu base local**: 246 migraciones, vaciada de la operación de prueba y
  cargada con tu recetario (60 platos con sus fotos y 3D), stock de prueba
  sin costo, un solo administrador (el tuyo) y los 11 módulos encendidos.
  Respaldos de esta noche en `herramientas-claude/respaldos-local/`
  (2026-11-03-2355 a 2026-11-04-0528).
- **Nómina**: solo se cambió el cálculo donde las dos investigaciones
  coinciden con fuente oficial (D114, D115). Lo que no coincide o no tiene
  fuente quedó en la sección H de `preguntas.md`, para tu contador y tu
  abogado.
- **Sucursales (D116)**: cada cosa queda en su sucursal, desde «Nueva orden»
  hasta los libros. Falta que decidas si el stock va por sucursal o
  compartido antes de abrir una segunda.
- **Lo que te toca** está en la bitácora del 4-nov («Lo que te toca revisar o
  decidir»).
