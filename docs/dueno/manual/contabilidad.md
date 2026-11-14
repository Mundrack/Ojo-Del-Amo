# Contabilidad · Manual del dueño

Los libros de partida doble: las ventas cobradas, la caja, las compras, los
gastos fijos, los motorizados, la nómina cerrada y lo demás que pasa en el
panel nacen como borradores, y cada mes se cierra en orden. Esos borradores
los aprueba cualquiera con permiso para aprobar asientos, también quien los
generó; un asiento manual lo aprueba otra persona (salvo el dueño). Se enciende en
Configuración → Módulos («Contabilidad»).

![Contabilidad con el módulo apagado: sus pestañas](capturas/contabilidad.jpg)

## Las pestañas

Resumen, **Asientos**, Libro diario, Mayor, Balance de comprobación,
Estados financieros, Conciliaciones, Plan de cuentas y **Periodos**.

## Lo que haces

1. **Una sola vez:** el contador revisa el plan de cuentas; tú pones la
   fecha de inicio de los libros y el método de inventario (Periodos) y
   armas el asiento de apertura. Después del primer asiento aprobado, ni la
   fecha ni el método cambian.
2. **Cada día, a las 04:15,** lo del día anterior pasa solo a borradores.
   También puedes pulsar «Generar borradores».
3. **Clasificar** (Plan de cuentas → Clasificar) los gastos fijos, los
   movimientos de caja y las compras que no son alimentos. Lo que no tiene
   cuenta sale primero en cada lista. El Resumen avisa «Hay 2 movimientos de
   caja sin cuenta…»: son orígenes que todavía no tienen asiento. La tarjeta
   «Por clasificar en los libros» es otra cosa: el saldo de las cuentas «por
   clasificar» en lo ya aprobado. Las dos cosas no dejan cerrar el mes.
4. **Aprobar** los borradores, de a uno o varios.
   **Estados financieros** muestra el resultado del rango y la situación
   financiera al último día, con el activo y el pasivo separados en
   corriente y no corriente («Activo corriente», «Pasivo corriente»…), como
   pide la NIIF para las PYMES; el CSV lleva los mismos nombres.
5. **Conciliaciones:** que ventas, caja, IVA y nómina cuadren. Cada fila
   compara lo mismo de los dos lados: en ventas, el dinero de los asientos
   de ventas frente a lo cobrado (lo devuelto por la caja, aparte); en
   nómina, los sueldos y sus cargas de los asientos de la nómina frente al
   costo del empleador (las salidas y las utilidades, aparte). Aquí no se
   corrige nada: la pantalla explica la diferencia, que casi siempre es lo
   que falta aprobar.
6. **Periodos → «Cerrar el mes»**, cuando el mes terminó. Sus asientos
   quedan numerados. Antes, la **nómina del mes** tiene que estar cerrada
   (RRHH → Nómina) y sus **salidas** aprobadas o canceladas (RRHH → Anual y
   salidas → Salidas): si no, su asiento caería en el mes siguiente.
7. **Cada año, en enero:**
   1. aprueba todo lo de diciembre;
   2. si tu RUC lleva contabilidad y hubo nómina en el año, **RRHH → Anual y
      salidas → Utilidades**: la utilidad líquida es el resultado del
      ejercicio de Estados financieros, antes de las utilidades (con
      pérdida, 0); se revisa y la aprueba otra persona;
   3. **Periodos → Cierre del ejercicio → «Armar el cierre»** y apruébalo.
      Si después entra algo más de diciembre, vuelve a armarlo: nace un
      complemento solo con lo que faltaba;
   4. **cierra diciembre**. Mientras diciembre no cierre, enero tampoco.

   El resultado del año queda en 3.3 «Resultado del ejercicio». Pasarlo a
   3.2 «Resultados acumulados» lo hace tu contador con un asiento manual
   del 1 de enero.

**Para practicar, «Simular»** (en Resumen): muestra cómo quedarían los
asientos sin escribir nada. Un asiento aprobado ya no se borra.

## Lo que el sistema no registra solo: los pagos

Los libros anotan solos **lo que se debe**:

- los gastos fijos van a «Gastos por pagar»;
- las compras, a «Compras por conciliar»;
- la nómina, a sueldos, IESS, retenciones, décimos y utilidades por pagar;
- el IVA de las ventas, a «IVA en ventas por pagar».

En cambio, **el día que pagas** (por el banco o en efectivo), el pago no se
registra solo. El contador lo anota de una de dos formas:

- **Si sale de la caja del local:** el retiro de caja ya está en los libros.
  En Plan de cuentas → Clasificar se elige a qué deuda corresponde; por
  ejemplo, «Gastos por pagar» para el arriendo.
- **Si sale del banco:** con un asiento manual (Asientos → Nuevo). Al debe
  va la deuda que se paga; al haber, «Bancos». Lo aprueba otra persona.

Tampoco se registran solos:

- las comisiones de la tarjeta y del banco;
- los préstamos;
- lo que tú aportas o retiras del negocio;
- el impuesto a la renta del negocio.

Esos los anota el contador con asientos manuales. Hasta que se anoten, el
balance muestra más deudas y más dinero en el banco de lo que hay de verdad
(F-216). Las preguntas para el contador están en el informe del 25-oct
(`docs/dueno/informes/revision-2026-10-25/`, §6).

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «El módulo de Contabilidad está apagado (Configuración → Módulos).» | Enciéndelo ahí |
| «Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).» | Ponla: el primer día de un mes |
| «Un asiento manual lo aprueba otra persona que quien lo armó.» | Que lo apruebe otra persona (el dueño sí puede aprobar lo suyo) |
| «No cuadra: el debe suma … y el haber …» | Revisa sus líneas: el debe y el haber tienen que sumar lo mismo |
| «Los meses se cierran en orden: primero el anterior.» | Cierra antes el mes anterior |
| «Quedan … asientos en borrador de ese mes: apruébalos o bórralos.» | Apruébalos o bórralos, y vuelve a cerrar |
| «Hay saldo por clasificar en: … Clasifícalo antes de cerrar.» | Plan de cuentas → Clasificar |
| «Solo se reabre el último mes cerrado.» | Corrige con una reversión fechada en un mes abierto |
| «Ya hay asientos aprobados: el método de inventario no cambia.…» | Déjalo así; si tu contador lo necesita, se cambia al empezar un ejercicio con un asiento de ajuste |
| «La nómina de MM/AAAA todavía no está cerrada (…)…» | Ciérrala en RRHH → Nómina (o bórrala si era una prueba) y vuelve a cerrar el mes |
| «Hay una salida de ese mes sin aprobar…» (o «Hay N salidas…») | En RRHH → Anual y salidas → Salidas, apruébala o cancélala, y vuelve a cerrar el mes |
| «Antes de cerrar diciembre, liquida y aprueba las utilidades de AAAA…» | RRHH → Anual y salidas → Utilidades: créalas con la utilidad líquida del año (con pérdida, 0), que las revise RRHH y las apruebe otra persona; después aprueba su asiento |
| «Arma y aprueba el cierre del ejercicio AAAA antes de cerrar diciembre…» | Periodos → Cierre del ejercicio → «Armar el cierre» y apruébalo; si ya lo habías aprobado, el nuevo es el complemento con lo que entró después |
| «El cierre del ejercicio AAAA ya está completo…» | No falta nada: cierra diciembre |
| En un asiento: «Este origen es del …, pero ese mes ya está cerrado en los libros: su asiento va el …» | Algo de un mes ya cerrado (una nómina, una salida) se cerró tarde. Si ese mes es el último cerrado y quieres que quede en su fecha, reábrelo (Periodos, con el motivo) antes de aprobar ese asiento y vuelve a generar ese mes: el asiento pasa a su fecha. Si no, apruébalo así: queda el primer día abierto |

**Un asiento aprobado no se edita ni se borra.** Uno manual se revierte con
otro, con su motivo y en un mes abierto. Uno automático se corrige en su
origen: un reembolso, otra forma de pago o un plato quitado nacen como
asiento nuevo el día del cambio.

## Más detalle

- [RRHH y Contabilidad](../guias/rrhh-y-contabilidad.md) (§3: el orden para
  empezar los libros, el de cada mes y qué hacer si algo salió mal)
