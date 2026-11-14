# El Excel del contador y lo que el contador puede descargar (E4a, 29-oct-2026)

> Lente «El Excel del contador y lo descargable» del plan maestro
> (`docs/dueno/planes/plan-maestro-2026-10-29.md` §6.5 y §6.6). Solo lectura:
> no se cambió código ni documentación del sistema. **Aquí no hay ningún dato
> personal**: ni nombres, ni cédulas, ni sueldos de las personas del Excel
> (que es la nómina de otra empresa), ni de las fichas de la base del dueño.
> Todos los números son del caso sintético «solo SBU» (482) o de personas
> «PRUEBA …» creadas dentro de una transacción que se deshizo.

**Cómo se verificó cada cosa** (la marca va entre corchetes en el texto):

- **[Excel]**: leído con `python -I` y un script propio,
  `…\scratchpad\excel-contador\scripts\lente_excel.py`, que solo imprime
  rótulos filtrados por un vocabulario contable, fórmulas (con toda constante
  ≥ 50 que no sea un parámetro conocido tapada como `<K>`), constantes de
  parámetros, formatos y validaciones. De las filas de personas («ROL GRAL.»
  13-41 y 85-87) solo salieron fórmulas; de las filas 91-92, que copian filas
  de personas, tampoco salió ningún valor.
- **[código]**: el SQL vigente (`npm run sql:vigente -- <función>`) o el
  TS/TSX del árbol, con archivo y línea. Las Edge Functions, con
  `git show HEAD:supabase/functions/…`.
- **[sonda]**: `sondas/excel-descargables-1.sql` y `-2.sql`, corridas con
  `node ../herramientas-claude/sonda-rollback.mjs` sobre la base local del
  dueño (transacción deshecha; personas «PRUEBA …»).
- **[aritmética]**: `…\scratchpad\lente-excel\caso_sbu.py`, con decimales
  exactos, que aplica a mano las fórmulas del Excel y las del sistema (no lee
  el Excel).
- **[norma]**: lo verificado hoy en línea en `parametros-2026.md` (se cita su
  fila P-n). Lo que no tiene fuente oficial leída va como **criterio del
  contador**.

Escala de gravedad de `docs/41`. Los hallazgos del sistema llevan el id
provisional `excel-descargables-n`.

---

## 1. En corto

- El Excel es una nómina mensual **de otra empresa** con tres hojas: rol
  general, asiento contable con reparto por proyectos y comprobante
  individual. Sus tasas son las del sistema (9,45 %; 12,15 % = 11,15 + 0,5 +
  0,5; 21,6 % en total; SBU 482; hora = sueldo / 240; × 1,5 y × 2) [Excel].
- **Caso «solo SBU»:** el sistema da **556,94 de neto y 681,13 de costo**; el
  Excel, 556,957667 y 681,153 (en pantalla **556,96 y 681,15**). Los 0,02 del
  neto salen de los fondos de reserva (1/12 en el Excel, 8,33 % en el
  sistema) y del aporte personal sin redondear; los 0,02 del costo, de los
  fondos, del patronal y de la provisión de vacaciones sin redondear (§5).
  En fondos manda la norma, y el sistema la sigue (8,33 %, P4).
- Con un **bono** o un **aniversario a mitad de mes**, la diferencia ya no es
  de centavos: 2,08 de costo con un bono de 50 (el Excel no provisiona
  vacaciones sobre el bono) y 13,40 de neto con el aniversario el día 11 (el
  Excel paga el mes entero de fondos) [aritmética].
- El sistema **no tiene** lo que el Excel sí: IESS asumido, viáticos,
  transporte y otros ingresos que no aportan, préstamos del IESS y de la
  empresa en cuotas, anticipo de quincena aparte, descuento a favor de la
  propia empresa con su cuenta de activo, gasto por tipo (horas, bonos) y **un
  rol general descargable** (§8).
- **El rol general CSV** se puede armar con lo que ya devuelve
  `payroll_run_detail` (trae los 26 rubros, sus cantidades y los totales de
  cada rol) [sonda], **salvo un dato**: el gasto del mes de un décimo
  acumulado en el mes en que se paga. Sin él, las columnas no suman el costo
  del empleador; calcularlo en el navegador duplicaría la regla de
  `acct_payroll_target`. Hace falta ampliar la RPC (§10).
- **Hallazgos nuevos del sistema** (todos Baja): un residuo de 0,04 al año por
  persona en 2.1.09 y 2.1.10 al pagar los décimos acumulados; la tabla de la
  nómina en la que «Ganado − Descuentos» no da el «Neto»; los CSV del panel
  sin protección contra fórmulas; Finanzas e Inventario con punto decimal y
  Contabilidad con coma; el rol impreso sin las horas (§12).

---

## 2. La forma del Excel [Excel]

| Hoja | Tamaño | Área de impresión | Lo demás |
| --- | --- | --- | --- |
| «ROL GRAL.» | 92 × 67 (hasta BO) | D1:AM43 | Paneles fijos en E4; **columna Y oculta**; 376 fórmulas; 12 rangos combinados |
| «ASIETO CONT.» | 45 × 26 (hasta Z) | C3:N41 | 165 fórmulas |
| «COMPROBANTE INDIVIDUAL» | 95 × 9 | A3:F94 | 59 fórmulas; dos copias del comprobante (filas 3-47 y 51-93) |

- **Encabezados:** fila 9 numera las columnas (E = 2 … AS = 42); filas 10-11
  los rótulos. **Constantes:** `E3` = fecha de corte, **30-ago-2026**;
  `X12` = **482** (SBU); `AC11` = **9,45 %**; `AS12` = **12,15 %**.
- **Filas de personas:** el rango va de la 13 a la 41, pero **solo las filas 13
  y 14 tienen fórmulas** de K a AT; en la 14, la de días (C) está **escrita a
  mano** en vez de la fórmula. De la 15 a la 41 no hay fórmulas de cálculo
  (solo `AU`, `BB` y `BD`–`BJ`, hasta la 40). Una tercera persona obliga a
  copiar las fórmulas hacia abajo.
- **Validación de las marcas SI/NO** (lista `$H$1:$H$2`): `H13:H41` completa;
  la de «asumimos IESS» (I) solo en I13, I14 e I16; la de fondos (J) en J13 a
  J15 y J17 a J40. Las demás celdas aceptan cualquier texto.
- **Nombre definido «Comprobantes»** → `[1]Parametros!$B$46:$B$67`: apunta a
  otro libro que no viene con el archivo (vínculo roto).
- **Formato** `#,##0.00` en los montos: los valores se guardan sin redondear y
  solo se **ven** con dos decimales.
- Fuera del área de impresión: dos sumas auxiliares sin rótulo
  (`R44 =K42+R42+U42-AC42+S42+T42` y `U51 =U42+R42+K42-AC42+S42`, la segunda
  sin viáticos), un bloque de firmas («GERENTE GENERAL», «CONTADOR» y un
  nombre que no se copió) y las filas 85-92, que repiten datos de una persona
  (la 87 es una plantilla con fórmulas).

---

## 3. Concepto por concepto: Excel frente al sistema

Fórmulas del Excel de la fila 13 [Excel]. Rubros y fórmulas del sistema en
`payroll_calculate_slip` (`20261013060000_g12_nomina_mensual.sql`; línea entre
paréntesis) [código]. Cuentas del sistema: rol del asiento
(`acct_payroll_target`, `20261013120000_g16b_asientos_automaticos.sql:921`) y su
cuenta en el plan sembrado de la base local (`ledger_role_accounts`) [consulta
de solo lectura].

| Concepto | Col. Excel | Fórmula del Excel | Rubro del sistema | Cuenta del Excel | Cuenta del sistema |
| --- | --- | --- | --- | --- | --- |
| Días trabajados | C | `=IF(($E$3-G13)>30,30,($E$3-G13)+1)-A13` (A = días no trabajados por salida, a mano) | `paid_days` y la cantidad de `salary`: mes comercial de 30 (`payroll_day_units`) menos las novedades que no paga el empleador | — | — |
| Sueldo del mes | K | `=+(B13/30)*C13` | `salary` = sueldo × días / 30, a centavos (736) | 510101 Sueldos (`=ROUND('ROL GRAL.'!K42,2)`) | `payroll_salaries` → **5.2.01** Sueldos y salarios |
| Horas extra 50 % | L × M = N | valor de la hora **escrito a mano**; la plantilla de la fila 87 trae `=+(B87/240)*50%+(B87/240)` | `supplementary` = sueldo × h × 1,5 / (240 × jornada/40); de 24:00 a 06:00, `late_supplementary` × 2 | 510108 Horas extras (= R42) | 5.2.01 |
| Horas extra 100 % | O × P = Q | ídem, plantilla `=+(B87/240)*100%+(B87/240)` | `extraordinary` × 2 (descanso y feriado) | 510108 | 5.2.01 |
| Recargo nocturno | — | no existe | `night_surcharge` = 25 % sobre la hora | — | 5.2.01 |
| Recargo de eventual u ocasional | — | no existe | `temporary_surcharge` = SBU × jornada × días/30 × 35 % | — | 5.2.01 |
| Bono | S | a mano | `bonus` (ajuste del mes) | 510107 | 5.2.01 |
| Viáticos | T | a mano | **no existe** (hoy solo entraría como bono, que sí aporta) | 510107 (el **mismo código** que el bono) | — |
| Otros ingresos | U | a mano | no existe | 510109 | — |
| Transporte | Y (**oculta**) | a mano; suma en Z y en el asiento | no existe | 510109 (el **mismo código** que otros ingresos) | — |
| Fondos de reserva en el rol | V | `=IF(J13="si",IF(($E$3-G13)>365,(K13+R13+S13+T13+U13)/12,0),0)` | `reserve_fund_monthly` = ganado × 8,33 % × días desde el aniversario / días pagados (921) | 510202 Gasto fondos (= V42 + AP42) | `payroll_reserve_fund` → **5.2.06** |
| Décimo tercero en el rol | W | `=ROUND(+IF(H13="SI",(K13+R13+U13+S13+T13)/12,0),2)` | `d13_monthly` = ganado / 12 (796) | 510301 (`=ROUND(W42+AQ42,2)`) | `payroll_d13` → **5.2.04** |
| Décimo cuarto en el rol | X | `=ROUND(+IF(H13="si",((+$X$12/12)/30)*C13,0),2)` | `d14_monthly` = SBU × jornada/40 × días/30 / 12 (846) | 510302 (= AR42 + X42) | `payroll_d14` → **5.2.05** |
| Total ingresos | Z | `=+K13+R13+U13+V13+W13+X13+S13+T13+Y13` | `income_total` | — | — |
| Sin rótulo | AA, AB | a mano; restan en el neto | — | haber **sin código ni detalle** (G23, G24) | — |
| Aporte personal 9,45 % | AC | `=IF($I13="NO",(K13+R13+S13+T13+U13)*9.45%,0)` (9,45 % **escrito**, sin redondear) | `iess_personal` = ganado × 9,45 %, a centavos (788) | 2010507 IESS por pagar (= AC42 + AS42 + AT42) | `iess_payable` → **2.1.07** (personal + patronal + IECE + SECAP + fondos al IESS) |
| Impuesto a la renta | AD | **a mano** | `income_tax` (proyección del año, rebaja de gastos personales, exoneraciones) | 2010503 | `ir_withholding_payable` → **2.1.06** |
| Préstamo hipotecario del IESS | AE | a mano | no existe (F-205) | 2010514 | — |
| Préstamo quirografario del IESS | AF | a mano | no existe (F-205) | 2010515 | — |
| Anticipo de quincena | AG | a mano | `advance` | 1010602 | `employee_advances` → **1.1.05** |
| Anticipo a empleados | AH | a mano | `advance` | 1010601 | 1.1.05 |
| Préstamos (de la empresa) | AI | a mano | `advance` (sin cuotas; F-205) | 1010601 (el **mismo código** que el anticipo) | 1.1.05 |
| Alimentación | AJ (**sin rótulo** en el rol) | a mano | `discount` | 1010603 (activo: lo cobra la empresa) | `payroll_other_payable` → **2.1.12** (pasivo: por pagar a terceros) |
| Multas | AK (**sin rótulo** en el rol) | a mano | `fine`: solo con reglamento interno y, con los faltantes, hasta el 10 % de lo ganado | 2010516 (pasivo) | `other_income_fines` → **4.2.03** (otros ingresos) |
| Faltante de caja | — | no existe | `shortfall` (mismo tope) | — | `cash_shortage` → **5.3.03** (baja el gasto del faltante) |
| Total descuentos | AL | `=SUM(AA13:AK13)` | `deduction_total` | — | — |
| Neto a recibir | AM | `=+Z13-AL13` | `net` | 2010511 Sueldos por pagar | `salaries_payable` → **2.1.08** |
| Provisión de vacaciones | AO | `=(K13+R13)/24` (sin bono ni otros) | `vacation_provision` = ganado / 24 (1048) | 510303 gasto / 2010519 provisión | `payroll_vacation` **5.2.07** / `vacation_provision` **2.1.11** |
| Fondos que no se pagan en el rol | AP | `=IF(V13>1,0,IF(($E$3-G13)>365,(K13+R13+S13+T13+U13)/12,0))` | `reserve_fund_iess` (se depositan en el IESS) | 510202 / 2010520 Fondos de reserva por pagar | 5.2.06 / dentro de **2.1.07** IESS por pagar |
| Provisión del décimo tercero | AQ | `=IF(W13>0,0,(K13+R13+U13+S13+T13)/12)` | `d13_provision` | 510301 / 2010517 | 5.2.04 / `d13_payable` **2.1.09** |
| Provisión del décimo cuarto | AR | `=IF(X13>0,0,((+$X$12/12)/30*C13))` | `d14_provision` | 510302 / 2010518 | 5.2.05 / `d14_payable` **2.1.10** |
| Pago del décimo acumulado | — | no tiene columna | `d13_accumulated`, `d14_accumulated` (noviembre; julio o febrero) | — | contra 2.1.09 / 2.1.10 |
| Décimos de meses previos al sistema | — | — | `decimos_prior` | — | contra 2.1.09, con aviso |
| Aporte patronal 12,15 % | AS | `=+(K13+R13+S13+T13+U13)*$AS$12` (sin redondear) | `iess_employer` 11,15 % + `iece` 0,5 % + `secap` 0,5 %, cada uno a centavos | 510201 (un solo código) | `payroll_employer_iess` **5.2.02** y `payroll_iece_secap` **5.2.03** |
| IESS asumido | AT | `=(K13+R13+S13+T13+U13)*21.6%-(AS13+AC13)` (21,6 % **escrito**) | no existe (N9 del explorador) | 510203 gasto; dentro de 2010507 | — |
| Peso y proyectos | AU–BJ | `=+K13/$K$42`; `BB` avisa «REVISAR» si los % no suman 100 | por sucursal (`branch_id` en cada línea del asiento) | reparto analítico I–P del asiento | — |
| Costo del empleador | — | no tiene columna: es el debe del asiento | `employer_cost` = ganado + D13 + D14 + fondos + patronal + IECE + SECAP + vacaciones (1081) | — | la suma del debe |

---

## 4. El asiento del Excel con sus fórmulas, frente al del sistema (N-2)

N-2: 482, 30 días, más de un año, décimos y fondos en el rol, la persona paga
su IESS. Excel: las fórmulas de «ASIETO CONT.» aplicadas a mano [aritmética].
Sistema: `acct_payroll_target` con la nómina cerrada de una persona «PRUEBA»
de agosto de 2026 [sonda 1, §3].

| Lado | Excel: cuenta y fórmula | Excel (exacto) | Sistema: cuenta | Sistema |
| --- | --- | ---: | --- | ---: |
| Debe | 510101 `ROUND(K42,2)` | 482,000000 | 5.2.01 | 482,00 |
| Debe | 510202 `V42+AP42` | 40,166667 | 5.2.06 | 40,15 |
| Debe | 510301 `ROUND(W42+AQ42,2)` | 40,170000 | 5.2.04 | 40,17 |
| Debe | 510302 `AR42+X42` | 40,170000 | 5.2.05 | 40,17 |
| Debe | 510201 `AS42` (12,15 %) | 58,563000 | 5.2.02 + 5.2.03 | 53,74 + 4,82 |
| Debe | 510303 `AO42` | 20,083333 | 5.2.07 | 20,08 |
| Debe | 510203 `AT42` (IESS asumido) | 0 | — | — |
| **Debe** | **`F40 =SUM(F9:F39)`** | **681,153000** | | **681,13** |
| Haber | 2010507 `AC42+AS42+AT42` | 104,112000 | 2.1.07 | 104,11 |
| Haber | 2010511 `AM42` | 556,957667 | 2.1.08 | 556,94 |
| Haber | 2010519 `=+F22` | 20,083333 | 2.1.11 | 20,08 |
| **Haber** | **`G40`** | **681,153000** | | **681,13** |

- **Los dos cuadran por construcción**: el neto ya resta los descuentos, así
  que debe = haber (`G43 =+F40-G40` = 0). En pantalla el Excel muestra 681,15
  a cada lado.
- El IESS por pagar es el mismo (104,112 se ve como 104,11; el sistema suma
  45,55 + 53,74 + 2,41 + 2,41 = 104,11), y es lo que trae el cuadre de la
  planilla del IESS del sistema (`compliance_iess_dataset`: 104,11) [sonda 1, §4].
- El Excel **redondea unas líneas y otras no** (F11 y F18 con `ROUND`, F17, F19,
  F21 y F22 sin). Con varias personas, lo que se ve en cada celda puede no
  sumar el total que se ve. El sistema redondea cada rubro de cada persona y
  suma centavos.
- Con los décimos **acumulados** (marca H = NO), el Excel provisiona sin
  redondear (`AQ`) y redondea el gasto (`F18`): ese mes el asiento queda
  descuadrado en 0,0033, que no se ve. El sistema da 681,13 con 476,60 de neto
  y 40,17 en cada provisión [sonda 1, §5].

---

## 5. El caso «solo SBU», centavo a centavo

[aritmética] y [sonda 1]: el sistema devuelve exactamente lo de la columna
«Sistema» (`payroll_lines` y `payroll_slips` de la persona «PRUEBA»).

| Rubro | Excel: fórmula | Excel (exacto) | Sistema: fórmula | Sistema | Excel − sistema |
| --- | --- | ---: | --- | ---: | ---: |
| Sueldo | `(B/30)×C` | 482,000000 | `round(482 × 30 / 30, 2)` | 482,00 | 0 |
| Fondos de reserva | `base / 12` | 40,166667 | `round(482 × 8,33 %, 2)` | 40,15 | **+0,016667** |
| Décimo tercero | `ROUND(base / 12, 2)` | 40,170000 | `round(482 / 12, 2)` | 40,17 | 0 |
| Décimo cuarto | `ROUND(482/12/30 × 30, 2)` | 40,170000 | `round(482 × 1 × 30/30 / 12, 2)` | 40,17 | 0 |
| Total ingresos | `Z` | 602,506667 | `income_total` | 602,49 | +0,016667 |
| Aporte personal | `base × 9,45 %` | 45,549000 | `round(482 × 9,45 %, 2)` | 45,55 | −0,001 |
| **Neto** | `Z − AL` | **556,957667** (se ve 556,96) | `income_total − deduction_total` | **556,94** | **+0,017667** |
| Patronal + IECE + SECAP | `base × 12,15 %` | 58,563000 | 53,74 + 2,41 + 2,41 | 58,56 | +0,003 |
| Provisión de vacaciones | `(K+R) / 24` | 20,083333 | `round(482 / 24, 2)` | 20,08 | +0,003333 |
| **Costo del empleador** | debe del asiento | **681,153000** (se ve 681,15) | `employer_cost` | **681,13** | **+0,023** |

**Por qué hay 0,02:**

- **Neto:** +0,016667 de los fondos (1/12 = 8,3333 % frente a 8,33 %) y
  +0,001 porque el Excel descuenta 45,549 sin redondear. Suma 0,0177, que en
  pantalla es 0,02.
- **Costo:** +0,016667 de los fondos, +0,003 del patronal sin redondear y
  +0,003333 de las vacaciones sin redondear. Suma 0,023, que en pantalla es
  0,02. (El informe del explorador, §4.5, omite la parte de las vacaciones.)

**Quién tiene razón:** en los **fondos, la norma**: la Res. C.D. 316 y la
página del IESS dan textualmente «ocho coma treinta y tres por ciento
(8,33%)» (P4, verificado hoy), y es lo que usa el sistema. En el
**redondeo**, lo que se paga y se declara va en centavos: el sistema paga y
asienta lo mismo que muestra; el Excel muestra 556,96 y su total exacto es
556,9577.

**Cuándo deja de ser de centavos** [aritmética, `caso_sbu.py`]:

| Caso sintético | Excel neto / costo | Sistema neto / costo | Por qué |
| --- | --- | --- | --- |
| Bono de 50 | 610,56 / 745,55 | 610,55 / 747,63 | El Excel no provisiona vacaciones sobre el bono (`(K+R)/24` = 20,08 frente a 532/24 = 22,17) |
| Viáticos de 30 (en el sistema, como bono) | 589,12 / 719,80 | 589,11 / 721,03 | Lo mismo con las vacaciones; los dos los meten en el IESS, el D13 y los fondos |
| Aniversario el día 11 | 556,96 / 681,15 | 543,56 / 667,75 | El Excel paga el mes entero de fondos apenas pasan 365 días; el sistema, 20 de 30 días (26,77) |
| Entra el 1-feb con corte el 28-feb | sueldo de 28 días (449,87) | 30 días (482,00) | La fórmula de C cuenta días desde el ingreso hasta el corte; el sistema usa el mes comercial (febrero completa 30) |

---

## 6. Lo que el Excel hace distinto: ¿quién tiene razón?

| # | Tema | Excel | Sistema | Veredicto |
| --- | --- | --- | --- | --- |
| 1 | Porcentaje de fondos | 1/12 | 8,33 % | **Norma: el sistema** (C.D. 316 e IESS, P4) |
| 2 | Fondos en el mes del aniversario | Mes completo si pasaron más de 365 días | Proporcional a los días desde el aniversario | **Criterio del contador**: no hay fuente oficial de la proporción (P4; pregunta 3 de `parametros-2026.md`) |
| 3 | Base de la provisión de vacaciones | Sueldo + horas (K+R) | Todo lo ganado (incluye bonos y recargos) | **El sistema está más cerca de la norma**: el CT art. 71 incluye «horas extraordinarias y suplementarias y toda otra retribución accesoria» (P13). Si un bono **ocasional** entra: pregunta 2 de `parametros-2026.md` |
| 4 | Viáticos en el IESS, el D13 y los fondos | Sí | No hay el rubro | **Criterio del contador**: el CT art. 95 excluye los «viáticos o subsidios ocasionales» y la LSS art. 11 grava lo accesorio «de carácter normal» (P3; pregunta 1 de `parametros-2026.md`) |
| 5 | Patronal | Una cuenta del 12,15 % | 11,15 % (5.2.02) y IECE + SECAP (5.2.03) | **Criterio**: el IECE y el SECAP son aportes distintos (COMF, Disp. Gral. 11.ª, P2); separarlos informa más |
| 6 | Fondos que no se pagan en el rol | Pasivo propio (2010520) | Dentro de IESS por pagar (2.1.07) | **Criterio**: los dos son válidos; se depositan en el IESS (P4) |
| 7 | Multas descontadas | Pasivo (2010516) | Otros ingresos (4.2.03) | **Criterio del contador** (pregunta 49 de `docs/25` §8; N7 del explorador). No se leyó una norma sobre su destino |
| 8 | Descuento por alimentación | Contra un activo (1010603: lo recupera la empresa) | Todo «descuento» va a 2.1.12 (por pagar a terceros) | **Criterio**: si el descuento es para la propia empresa, 2.1.12 deja un pasivo que nadie cobra (pregunta en §13) |
| 9 | Días del mes | Del ingreso al corte, con tope de 30; depende de que el corte sea el día 30 | Mes comercial de 30 siempre (el último día completa 30) | **Práctica del mes comercial**; con corte el 28-feb el Excel paga 28 días a quien entró el 1 (§5) |
| 10 | Una marca para los dos décimos | H mensualiza el D13 **y** el D14 | Una marca por cada uno (`d13_mode`, `d14_mode`) | El sistema permite más; la ley pide el pedido escrito (P12) |
| 11 | Marca vacía | I vacía = **IESS asumido** (AC solo descuenta si I dice «NO»); H o J vacías = acumula | Por defecto, décimos y fondos **mensuales** (`employee_payroll`: `d13_mode`, `d14_mode` y `reserve_fund_mode` = `monthly`) | **La norma va con el sistema**: décimos y fondos se pagan cada mes salvo pedido escrito (P4, P12). En el Excel, una celda vacía cambia el resultado sin avisar |
| 12 | Redondeo | Varias celdas sin redondear | Cada rubro a centavos | Lo pagado va en centavos (§5) |
| 13 | Impuesto a la renta | A mano | Calculado con la tabla oficial 2026 (P7) | El sistema |
| 14 | Reparto | Por proyecto, con el peso del sueldo | Por sucursal | No aplica a un restaurante |

---

## 7. Lo que el Excel hace mal o raro (para mostrárselo al contador)

Verificado en las fórmulas [Excel]. Los marcados **(nuevo)** no estaban en el
informe del explorador (§4.4).

1. Viáticos dentro de la base del IESS, del D13, de los fondos y del patronal
   (§6, fila 4).
2. Días (C): el resultado depende de la fecha de corte; en febrero paga 28 a
   quien entra el 1, y quien entró el 31 del mes anterior recibe 31.
3. Fondos: 1/12 y el mes completo apenas pasan 365 días (que no es «el mes
   13» en un año bisiesto).
4. `AP` usa `V>1` en vez de la marca J: si los fondos mensuales dan entre 0 y
   1, se provisionan además de pagarse.
5. Constantes escritas: 21,6 % en AT y 9,45 % en AC, aunque existen AS12 y
   AC11. Si cambia una tasa, aparece un «IESS asumido» falso.
6. Bases distintas: vacaciones (K+R) frente a IESS y décimos (K+R+S+T+U).
7. Columnas sin rótulo: AA y AB restan en el neto y van al haber sin código;
   AJ y AK no tienen rótulo en el rol.
8. Códigos repetidos: 510107 (bono y viáticos), 510109 (otros ingresos y
   transporte), 1010601 (anticipo y préstamos).
9. Valor de la hora extra y el IR a mano.
10. `AT42` suma hasta la fila 40; las demás, hasta la 41.
11. El comprobante pone «GASTO FONDOS DE RESERVA», «GASTO DECIMO TERCER» y
    «GASTO DECIMO CUARTO» entre los ingresos de la persona, y llama «IESS POR
    PAGAR» a su aporte.
12. La columna de transporte (Y) está oculta y suma al total y al asiento.
13. **(nuevo)** Solo las filas 13 y 14 tienen fórmulas, y en la 14 los días
    están escritos a mano: el rol de una tercera persona no calcula nada
    hasta copiar las fórmulas.
14. **(nuevo)** Una marca vacía cambia el cálculo sin avisar: I vacía es IESS
    asumido; H o J vacías, décimos y fondos acumulados. La lista SI/NO no
    cubre I15, I17:I41, J16 ni J41.
15. **(nuevo)** La segunda copia del comprobante (filas 51-93) **no trae los
    viáticos** (`D60:D67` = D12, D13, D14, D16…D20; falta D15), así que con
    viáticos su control `G68 =+E68=E21` da FALSO. Su encabezado `B51` toma
    `'ROL GRAL.'!D40` (una celda de número de persona), no `D2` como la
    primera copia.
16. **(nuevo)** El nombre definido «Comprobantes» apunta a otro libro que no
    viene con el archivo.
17. **(nuevo)** Montos sin redondear con formato de dos decimales: lo que se
    ve en cada celda puede no sumar el total que se ve.
18. **(nuevo)** Dos sumas auxiliares sin rótulo fuera del área de impresión
    (R44 y U51), que no coinciden entre sí (una con viáticos y otra sin).

---

## 8. Lo que el sistema no tiene (frente al Excel)

| Falta | En el Excel | Dónde está anotado | Nota |
| --- | --- | --- | --- |
| IESS asumido (el empleador paga el 9,45 %) | I, AT; 510203 | N9 del explorador | Pregunta al contador (si el negocio lo usa) |
| Viáticos, transporte, alimentación, otros ingresos que no aportan | T, Y, U | F-205 («ingreso no gravable») | Hoy solo entrarían como bono, que **sí** aporta y entra en los décimos y los fondos |
| Préstamos del IESS (hipotecario, quirografario) | AE, AF; 2010514/15 | F-205 | Sin ellos, el cuadre del IESS no cuadra con la planilla de una persona que tiene préstamo |
| Préstamos de la empresa en cuotas | AI | F-205 | Hoy, un «anticipo» por mes, a mano |
| Anticipo de quincena aparte | AG; 1010602 | — | Hoy, «anticipo» (1.1.05) |
| Descuento a favor de la empresa con su cuenta de activo | AJ; 1010603 | — (nuevo, como pregunta) | Hoy todo «descuento» va a 2.1.12 |
| Gasto por tipo (horas, bonos, otros) | 510108, 510107, 510109 | N10 del explorador | Hoy todo en 5.2.01 |
| **Rol general descargable** | Toda la hoja | N8 del explorador; §10 | Diseño abajo |
| Reparto por proyecto | AU–BJ; I–P del asiento | — | No aplica |

**Lo que el Excel no tiene y el sistema sí:** el IR (proyección, gastos
personales, exoneraciones, otros empleadores), el recargo nocturno y las
horas de madrugada, la jornada parcial, el D14 por región, los fondos
proporcionales, el mínimo legal, el tope de multas y el reglamento interno,
las novedades del IESS, el recargo de los eventuales, los cuatro ojos, la
nómina cerrada que no cambia, el RDEP, el 107, Salarios en Línea, la
liquidación, las utilidades y el saldo de vacaciones.

---

## 9. Lo que ya se descarga o imprime, y si alcanza para declarar

| Qué | Dónde (código) | Formato | ¿Le alcanza al contador? |
| --- | --- | --- | --- |
| Rol de pagos de una persona o de todas | `/admin/rrhh/nomina/imprimir` → `PayslipSheet.tsx` | Imprimir o PDF del navegador | Sí, como comprobante firmado («Recibí conforme»). Muestra ingresos, descuentos, totales y neto; **no muestra las horas** ni lo del empleador (`PayslipSheet.tsx:82-89` solo pone rubro y valor) |
| Tabla de la nómina | `/admin/rrhh/nomina` → `PayrollSlipsTable.tsx` | Solo pantalla: persona, días, ganado, descuentos, neto, costo; al abrir una fila, cada rubro con su fórmula | **No**: no se baja y le falta el total de ingresos (hallazgo 3) |
| Cuadre de la planilla del IESS | Declaraciones → `FilingDetailView.tsx` (`compliance_iess_dataset`) | Pantalla **e imprimir** (`PrintButton`, línea 58); sin CSV | Sí para registrar las novedades y cuadrar los aportes (N-2: 104,11 [sonda 1, §4]). No trae préstamos del IESS (F-205) |
| Retenciones del mes (103) | Ídem (`compliance_withholding_dataset`) | Pantalla e imprimir; sin CSV | Sí: ganado, aporte, base del IR y retenido por persona y en total (N-2: base 436,45; retenido 0 [sonda 1, §4]) |
| Anexo RDEP | Declaración aprobada → «Generar» (`FilingFileBox.tsx` → Edge `compliance-files`, `HEAD:…/rdep.ts`, `generate.ts`) | XML del «Esquema RDEP 2023» dentro de un ZIP; pide motivo y queda en la bitácora (`compliance_filing_export`: `payroll.filing.exported`) | Sí en el formato (las unitarias `rdep-xml` lo validan contra el XSD; **no las corrí**). Dudas de casillas: §13 y pregunta 39 de `docs/25` |
| Formulario 107 | `/admin/rrhh/declaraciones/107` (y Mi ficha) → `TaxCertificateSheet.tsx` | Imprimir | Sí: las casillas del anexo aprobado, con su nombre (sin el número de casillero) |
| Salarios en Línea (D13, D14, utilidades) | `FilingFileBox` → `HEAD:…/mdt-csv.ts` | CSV con el encabezado del ejemplo que sube el contador, coma, punto decimal, CRLF; rechaza celdas que empiezan con `= + - @` (línea 130); motivo y bitácora | Sí; el formato real del portal está detrás de un usuario (P20, por verificar) |
| Acta de finiquito | `/admin/rrhh/anual/finiquito` → `SettlementSheet.tsx` | Imprimir | Para firmar y subir al SUT |
| Hojas de datos de los avisos (IESS, MDT) | `/admin/rrhh/declaraciones/hoja` → `DataSheet.tsx` | Imprimir | Para copiar en el portal |
| Libro diario, mayor, balance y estados | Contabilidad (`JournalReport.tsx:48-60` y los demás) | CSV «;» y coma decimal; imprimir | El asiento de la nómina sale **solo con Contabilidad encendida y el asiento aprobado** (`acct_journal`: `status = 'posted'`; `acct_guard` exige el módulo). En la base del dueño Contabilidad está apagada: hoy el contador no puede bajar ese asiento |
| Utilidades | Anual y salidas (`ProfitSharingDetail.tsx`) | Solo pantalla; el CSV de Salarios en Línea de utilidades sí existe | Para el reparto en detalle, a mano |
| **Rol general** | — | **No existe** (N8) | — |

En RRHH no hay ningún CSV propio: `grep CsvButton|toCsv` en
`components/admin/rrhh` y `app/admin/(panel)/rrhh` no da nada.

---

## 10. El rol general descargable: diseño

### 10.1 Lo que ya devuelve `payroll_run_detail` (verificado)

`payroll_run_detail` (`20261013060000:1692`) arma cada rol con
`payroll_slip_json` (`:1679`): **toda la fila de `payroll_slips`** menos el
tenant, más sus `lines`. La sonda 1 lo llamó como dueño, con el rol
`authenticated`, y devolvió [sonda 1, §2]:

- **Nivel 1:** `adjustments, below_minimum, can_approve, can_manage,
  can_review, employees, ok, param_labels, pending_notices, reviewed_by_me,
  run, slips, stale`.
- **Cada rol:** `blockers, branch_id, deduction_total, employee_id,
  employer_cost, gross, id, income_tax, income_total, lines, net, paid_days,
  run_id, snapshot, taxable, warnings`.
- **`snapshot`:** `base_salary, branch, contract_type, employer, first_names,
  hired_on, hours_per_week, id_number, id_type, labor_scope, last_names,
  legal_entity_id, position, ruc, terminated_on`.
- **Cada rubro:** `amount, concept, formula, quantity, side`. La cantidad
  trae los días del sueldo y las horas de cada recargo.

Los 26 rubros que puede escribir `payroll_calculate_slip` tienen su texto en
`messages/es.json` (`admin.hr.payroll.concepts`): `salary,
temporary_surcharge, supplementary, late_supplementary, extraordinary,
night_surcharge, bonus, d13_monthly, d13_accumulated, d14_monthly,
d14_accumulated, reserve_fund_monthly, decimos_prior, iess_personal,
income_tax, advance, discount, fine, shortfall, iess_employer, iece, secap,
d13_provision, d14_provision, reserve_fund_iess, vacation_provision`.

**Conclusión: la RPC ya trae cada rubro**, con una excepción. El tipo TS
`PayrollSlip` (`lib/payroll-pure.ts:61-88`) no declara `taxable`,
`terminated_on`, `contract_type`, `labor_scope` ni `legal_entity_id`, aunque
la RPC los manda: hay que agregarlos al tipo, sin migración.

### 10.2 Lo que falta: el gasto del mes de un décimo acumulado

En el mes en que se paga un décimo acumulado (noviembre el D13; julio o
febrero el D14), el rol tiene `d13_accumulated` (lo pagado, con los meses
anteriores) y **no** tiene `d13_provision`; pero el costo del empleador sí
suma el D13 de ese mes (`payroll_calculate_slip`, `:808` y `:1081`). La sonda 2
lo muestra en noviembre: `d13_accumulated` = 441,83, ninguna provisión y un
costo de 640,98 con 40,17 de D13 adentro [sonda 2].

`acct_payroll_target` lo resuelve con su propia regla: el D13 del mes es
`round(ganado/12, 2)` cuando no hay línea (`:982`), y el D14 es lo que queda
del costo (`:988`). Un CSV que solo lea las líneas no suma el costo, y
calcularlo en el navegador **duplicaría esa regla** (CLAUDE.md: «sin duplicar
reglas de negocio»).

**Propuesta (migración, p. ej. `20261029100000_rol_general.sql`):**

1. Una función interna `payroll_slip_month_costs(slip)` que devuelva el D13,
   el D14 y los fondos del mes con la misma regla de `acct_payroll_target`, y
   que `acct_payroll_target` pase a usar (una sola regla). Si no se quiere
   tocar el motor contable, una prueba gemela en SQL que compare las dos en
   N-1, N-2 mensual, N-2 acumulado y el mes del pago.
2. Una RPC de exportación, `payroll_run_export({run_id, reason})`, con la
   guardia de `payroll_read_guard`, motivo de 5 a 200 caracteres y
   `log_audit('payroll.run.exported', …)`, igual que `compliance_filing_export`
   (ver la pregunta 1 de §13). Devuelve lo de `payroll_slip_json` más
   `month_costs`. `revoke … from public, anon` y `grant execute … to
   authenticated`; la interna, también `from authenticated`. `docs/02` en el
   mismo commit.
3. Si el dueño prefiere bajarlo sin motivo (como «Imprimir todos los
   roles»), basta agregar `month_costs` a `payroll_slip_json`.

### 10.3 Las columnas (una fila por persona)

Separador «;», coma decimal con `csvAmount`
(`lib/accounting-reports-pure.ts:171`), UTF-8 con BOM (como
`components/admin/marketing/CsvButton.tsx`), fechas `AAAA-MM-DD`. Rótulos en
`messages/es.json` y `en.json` bajo **`admin.hr.payroll.csv.*`** (el plan dice
`admin.rrhh…`, pero ese espacio de nombres no existe).

| # | Columna | De dónde |
| --- | --- | --- |
| 1-3 | RUC · Sucursal · Estado de la nómina | `snapshot.ruc`, `snapshot.branch`, `run.status` |
| 4-7 | Apellidos · Nombres · Tipo de identificación · Identificación | `snapshot` |
| 8-12 | Cargo · Ingreso · Salida · Contrato · Horas por semana | `snapshot` |
| 13 | Sueldo de la ficha | `snapshot.base_salary` |
| 14 | Días pagados | `paid_days` |
| 15 | Sueldo del mes | `salary` |
| 16 | Recargo eventual u ocasional | `temporary_surcharge` |
| 17-18 | Horas suplementarias 50 %: horas · valor | `supplementary` (cantidad, valor) |
| 19-20 | Horas de 24:00 a 06:00 (100 %): horas · valor | `late_supplementary` |
| 21-22 | Horas en descanso o feriado (100 %): horas · valor | `extraordinary` |
| 23-24 | Horas nocturnas: horas · recargo 25 % | `night_surcharge` |
| 25 | Bonificación | `bonus` |
| 26 | **Ganado (base del IESS)** | `gross` |
| 27-28 | D13 en el rol · D13 acumulado pagado | `d13_monthly`, `d13_accumulated` |
| 29-30 | D14 en el rol · D14 acumulado pagado | `d14_monthly`, `d14_accumulated` |
| 31 | Fondos de reserva en el rol | `reserve_fund_monthly` |
| 32 | Décimos de meses anteriores | `decimos_prior` |
| 33 | **Total de ingresos** | `income_total` |
| 34 | Aporte personal 9,45 % | `iess_personal` |
| 35 | Base del IR | `taxable` |
| 36 | Retención del IR | `income_tax` |
| 37-40 | Anticipos · Descuentos autorizados · Multas · Faltantes de caja | `advance`, `discount`, `fine`, `shortfall` |
| 41 | **Total de descuentos** | `deduction_total` |
| 42 | **Neto a recibir** | `net` |
| 43-45 | Aporte patronal 11,15 % · IECE 0,5 % · SECAP 0,5 % | `iess_employer`, `iece`, `secap` |
| 46-47 | Provisión D13 · Liquidación D13 (pagado − provisionado; D68) | `d13_provision`, `d13_settlement` |
| 48-49 | Provisión D14 · Liquidación D14 (pagado − provisionado; D68) | `d14_provision`, `d14_settlement` |
| 50 | Fondos de reserva al IESS | `reserve_fund_iess` |
| 51 | Provisión de vacaciones | `vacation_provision` |
| 52 | Vacaciones gozadas (salen de la provisión; D68) | `vacation_taken` |
| 53-54 | **Gasto D13 del mes · Gasto D14 del mes** | `month_costs` (nuevo, §10.2) |
| 55 | **Costo del empleador** | `employer_cost` |

**D68 (30-oct):** las columnas 47, 49 y 52 son nuevas (el archivo pasó de
52 a 55 columnas). El gasto del mes de los décimos ya no se calcula aparte:
G12 lo escribe en el rol (la provisión o, el mes del pago, la liquidación) y
`month_costs` lo suma; el costo del empleador es el gasto del mes (sin las
vacaciones gozadas, que ya se provisionaron).

Al final, una fila «TOTAL» y, si la nómina tiene más de un RUC, una fila de
total por RUC (el asiento y las declaraciones van por RUC). Nombre del
archivo: `rol-general-AAAA-MM-<estado>.csv`.

**Controles que cada fila cumple** (y que la prueba unitaria comprueba):
total de ingresos = suma de las columnas de ingreso; total de descuentos =
suma de las de descuento; neto = ingresos − descuentos; costo = ganado +
gasto D13 + gasto D14 + fondos (rol + IESS) + patronal + IECE + SECAP +
vacaciones − vacaciones gozadas (D68).

**Esperado para la prueba** (de `verificar-rrhh.sql` §4a y la sonda 1):

- **N-2 (agosto):** 30 días; sueldo 482,00; ganado 482,00; D13 40,17; D14
  40,17; fondos 40,15; total de ingresos 602,49; aporte 45,55; base del IR
  436,45; total de descuentos 45,55; neto 556,94; patronal 53,74; IECE 2,41;
  SECAP 2,41; vacaciones 20,08; gasto D13 40,17; gasto D14 40,17; costo
  681,13.
- **N-1 (mesero, diciembre):** suplementarias 10 h · 30,13; descanso 8 h ·
  32,13; nocturnas 20 h · 10,04; ganado 554,30; D13 46,19; D14 40,17; fondos
  46,17; total de ingresos 686,83; aporte 52,38; base del IR 501,92; neto
  634,45; patronal 61,80; IECE 2,77; SECAP 2,77; vacaciones 23,10; costo
  777,27. Las horas salen de cada monto: 30,13 = 482 × 10 × 1,5 / 240.

### 10.4 Qué componente reutilizar

Hay **tres** botones de CSV y un cuarto camino con motivo:

| Componente | Qué hace | ¿Sirve? |
| --- | --- | --- |
| `components/admin/marketing/CsvButton.tsx` | Recibe encabezados y filas y descarga en el navegador con `toCsv` («;», comillas si hace falta) y BOM. Lo usan los reportes de Contabilidad, que pasan los montos ya formateados con `csvAmount` | **Sí**, si la descarga no pide motivo. Ojo: el botón no pone la coma decimal (eso lo hace `csvAmount`) y su texto es `admin.marketing.csv` |
| `components/admin/finance/advanced/CsvButton.tsx` | Descarga un CSV ya armado | Sí, como segundo paso después de la RPC con motivo |
| `components/admin/inventory/MovementsCsvButton.tsx` | Específico de inventario | No |
| `components/admin/rrhh/filings/FilingFileBox.tsx` | Pide el motivo, llama a la base y descarga | Es el patrón a copiar si la descarga pide motivo |

Recomendación: un módulo puro `lib/payroll-csv-pure.ts` que arme el texto con
`toCsv` y `csvAmount`, y que **neutralice las celdas de texto que empiezan
con `= + - @`** (hallazgo 4; el CSV del MDT ya lo hace). El botón,
`PayrollRunActions` junto a «Imprimir todos los roles». Pruebas:
`tests/unit/rol-general-csv.test.ts` (N-1, N-2 mensual y acumulado, totales y
celdas peligrosas), el gemelo SQL de `month_costs` y un paso de descarga en
`rrhh.spec`. Sin dependencias nuevas: un XLSX pediría una librería (pregunta 2
de §13).

### 10.5 El asiento cuando Contabilidad está apagada

Con Contabilidad apagada (como hoy en la base del dueño) no hay asiento que
bajar (§9). `acct_payroll_target` igual arma sus líneas con la nómina cerrada
(la sonda 1 las sacó con el módulo encendido solo dentro de la transacción;
la función no mira el módulo). Una RPC de lectura que devuelva esas líneas
con la cuenta de cada rol daría un «asiento sugerido» descargable sin
duplicar reglas (pregunta 8 de §13).

---

## 11. Totales entre RRHH, Contabilidad y Finanzas

- **N-2 cuadra en todos lados:** costo del rol 681,13 = debe del asiento
  681,13; IESS por pagar 104,11 = cuadre del IESS 104,11; base del IR 436,45 =
  la del 103 [sonda 1].
- **Décimos acumulados: el gasto pasa a lo pagado.** Con el D13 acumulado de
  enero a noviembre, el rol paga 441,83 (11 × 482 / 12) y los libros llevan
  11 × 40,17 = 441,87 al gasto. La cuenta 2.1.09 queda con **0,04 al haber**
  que nadie debe. En el D14 (de enero a julio) quedan **0,02** en 2.1.10. Al
  año, por persona, 0,04 en cada uno; el costo del empleador (y Finanzas, que
  lo suma) cuenta lo mismo de más [sonda 2]. Es el hallazgo 1.

---

## 12. Hallazgos (sistema)

| Id | Gravedad | Qué pasa | Evidencia |
| --- | --- | --- | --- |
| excel-descargables-1 | Baja | Al pagar un décimo acumulado, la provisión no vuelve a cero: el pago es `round(suma / 12)` y la provisión fue `round(mes / 12)` cada mes. Quedan 0,04 al año por persona en 2.1.09 y en 2.1.10, y el costo del empleador cuenta 0,04 más que lo pagado | Sonda 2: saldo 2.1.09 −0,04 (gasto 441,87, pagado 441,83); 2.1.10 −0,02 hasta julio. `payroll_calculate_slip:796, :816, :877`; `acct_payroll_target:982, :1018-1020` |
| excel-descargables-2 | Baja | `payroll_run_detail` no trae el gasto del mes de un décimo acumulado: en el mes del pago el rol no tiene línea de provisión y el costo sí lo suma. Un rol general armado con las líneas no cuadra con el costo, y armarlo en TS duplica la regla de `acct_payroll_target` | Sonda 2, noviembre: `d13_accumulated` 441,83, sin `d13_provision`, costo 640,98; `acct_payroll_target:982, :988` |
| excel-descargables-3 | Baja | La tabla de la nómina muestra «Ganado», «Descuentos» y «Neto», pero Ganado − Descuentos no da el Neto cuando hay décimos o fondos en el rol: falta «Total de ingresos». Confunde al revisar | `PayrollSlipsTable.tsx:40-43, 69-71`; sonda 1 (1b): 482,00 − 45,55 = 436,45 y el neto es 556,94 (ingresos 602,49) |
| excel-descargables-4 | Baja | Los CSV del panel (Contabilidad, Finanzas, Marketing, Inventario) no neutralizan una celda de texto que empieza con `= + - @`; el CSV del MDT sí la rechaza (seg-4). Una cuenta, un detalle o un nombre así se vuelve fórmula al abrirlo en Excel | `lib/marketing-pure.ts:214-223` (`toCsv`), `lib/inventory-pure.ts:244-247`; `HEAD:supabase/functions/compliance-files/mdt-csv.ts:130`; `docs/investigacion/seguridad/owasp-y-lineas-base.md:160` (1.2.10, «opcional») |
| excel-descargables-5 | Baja | Los CSV de Finanzas (flujo, hogar, platos, resultados) e Inventario escriben los montos con punto decimal; los de Contabilidad, con coma (`docs/36` §6). En un Excel con coma decimal, unos se abren como número y otros como texto | `lib/finance-advanced-pure.ts:194-243` y `lib/finance-pnl-pure.ts:50-61` (`toCsv` con números); `lib/inventory-pure.ts:254-279`; `lib/accounting-reports-pure.ts:171` (`csvAmount`). No se abrió en un Excel real |
| excel-descargables-6 | Baja | El rol impreso no muestra las horas pagadas (suplementarias, de madrugada, de descanso, nocturnas): solo el monto. La cantidad existe en `payroll_lines.quantity` | `PayslipSheet.tsx:82-89`; sonda 1 (2c): la RPC trae `quantity` |

---

## 13. Preguntas (con la opción que recomiendo)

1. **Dueño:** ¿la descarga del rol general pide motivo y queda en la
   bitácora, como el RDEP y Salarios en Línea (`FilingFileBox`: «las filas
   llevan cédulas y montos»), o se baja directo, como «Imprimir todos los
   roles»? **Recomiendo motivo y bitácora**: es un archivo con las cédulas y
   los sueldos de todos.
2. **Contador:** ¿el rol general con las columnas de §10.3 o con las de su
   «ROL GRAL.»? ¿CSV o XLSX? **Recomiendo el CSV de §10.3** («;», coma
   decimal), sin dependencia nueva.
3. **Dueño:** ¿se puede bajar el rol general de una nómina en borrador o
   revisada? **Recomiendo permitirlo con el estado en el nombre y en una
   columna**, y no permitirlo si la nómina está «vieja» (`stale`).
4. **Contador:** el residuo de los décimos acumulados (hallazgo 1). ¿El mes
   del pago absorbe la diferencia (gasto del mes = lo pagado − lo
   provisionado) o la ajusta usted a mano? **Recomiendo que la absorba el mes
   del pago**: 2.1.09 y 2.1.10 quedan en cero y el gasto del año es lo pagado.
5. **Contador:** un descuento a favor de la propia empresa (alimentación,
   uniformes) hoy va a 2.1.12 «por pagar». ¿A qué cuenta va? **Recomiendo
   elegir la contrapartida al registrar el descuento**, y llevar los préstamos
   de la empresa como «Anticipo» (1.1.05).
6. **Contador:** en el RDEP, las horas extra, los recargos y los bonos van en
   «Sueldos y salarios» (la base del IESS), y «Sobresueldos, comisiones, bonos
   y otras remuneraciones gravadas» solo lleva lo gravado sin aporte
   (`rdep_dataset`, comentario rdep-6). ¿Está bien? **Recomiendo confirmarlo
   con la ficha técnica del SRI**; no cambia la base ni el impuesto.
7. **Contador:** el «Fondo de reserva» del RDEP lleva solo lo pagado en el rol
   (`reserve_fund_monthly`); lo depositado en el IESS no se informa. ¿Es
   correcto? **Recomiendo confirmarlo** antes del RDEP de enero.
8. **Contador:** con Contabilidad apagada, ¿le sirve un «asiento sugerido de
   la nómina» descargable junto al rol general (§10.5)? **Recomiendo que sí.**
9. **Contador:** el cuadre del IESS y el 103 se imprimen pero no se bajan.
   ¿Los quiere en CSV? **Recomiendo que sí, con el mismo formato** (E6b del
   plan).
10. **Contador:** ¿qué separador decimal usa su Excel? **Recomiendo la coma**
    (la de Contabilidad) y pasar Finanzas e Inventario a `csvAmount`.
11. **Contador:** los días del mes. Su Excel paga 28 días en febrero a quien
    entra el 1 (si el corte es el 28); el sistema usa siempre el mes
    comercial de 30. **Recomiendo el mes comercial.**
12. **Dueño:** ¿el rol impreso muestra las horas pagadas? **Recomiendo que
    sí** (hallazgo 6).

Las de viáticos y bonos, fondos proporcionales, multas, provisión de
vacaciones, IESS asumido y gasto por tipo ya están en `parametros-2026.md`
(preguntas 1 a 3), en `docs/25` §8 (pregunta 49) y en el informe del
explorador (N4, N7, N9, N10): no se repiten.

---

## 14. Lo que no se verificó

- No corrí pruebas unitarias ni e2e (no estaba permitido): que el RDEP y el
  CSV de Salarios en Línea se generen y abran en local, y que el XML valide
  contra el XSD, lo dicen las unitarias `rdep-xml` y `mdt-csv`, no yo.
- No comparé el RDEP campo por campo con la ficha técnica del SRI ni el CSV
  del MDT con un ejemplo del portal (está detrás de un usuario).
- No abrí ningún CSV del panel en un Excel real.
- Sin norma leída: si las multas tienen un destino legal, si el IESS redondea
  por rubro o por total, los números de casillero del 107 y el trato
  tributario del IESS asumido.
- Los valores de las filas de personas del Excel (por regla) y los de U91 y
  U92.
- `run.params` salió vacío en la sonda 1 porque llamé a
  `payroll_calculate_slip` directamente; los parámetros los guarda
  `calculate_payroll`.
- El reparto por proyectos del Excel (no aplica a un restaurante).
