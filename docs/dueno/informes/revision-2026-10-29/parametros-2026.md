# Parámetros oficiales de nómina 2026 (verificados el 29-oct-2026)

Cómo se verificó: el 29-oct-2026 se buscó y se leyó en línea el texto de cada
norma (acuerdos del Ministerio del Trabajo, IESS, SRI, INEC, Código del Trabajo
y Ley de Seguridad Social en copias de entidades públicas). Los PDF se pasaron a
texto solo en local y no se guardaron en el repositorio. Después se comparó cada
valor con las semillas `20261013020000`, `20261013070000`, `20261013080000` y
`20261027610000` y con el SQL vigente (`npm run sql:vigente`). Cuando solo hubo
prensa o un bufete, se dice así. No se cambió nada en el sistema.

**Cómo leer la columna «Resultado».** *Igual*: el sistema tiene el valor oficial.
*Distinto*: el sistema no coincide con la fuente (ver «Diferencias»). *Falta*: la
regla existe y el sistema no la tiene. *Por verificar*: no se pudo leer una
fuente oficial. Todas las fechas de consulta son del 29-oct-2026.

## Tabla de parámetros

| # | Parámetro | Valor oficial | Norma | Fuente (URL) | Valor en el sistema | Resultado |
| --- | --- | --- | --- | --- | --- | --- |
| P1 | SBU 2026 (y 2027) | USD 482,00 desde el 1-ene-2026, para todos los trabajadores (incluye microempresa). El SBU 2027 **no está publicado** al 29-oct-2026: la búsqueda no encontró acuerdo ni anuncio oficial (se fija en diciembre). | Acuerdo MDT-2025-195, art. único (firmado 15-dic-2025; RO Supl. 187, 18-dic-2025) | [MDT-2025-195, copia del RO (UTPL)](https://procuraduria.utpl.edu.ec/NormativaExterna/ACUERDO%20MINISTERIAL%20MDT%202025%20195.pdf) | `sbu` = 482 desde 2026-01-01, sin fecha de fin; 470 (2025) y 460 (2024) | **Igual.** Pendiente: cargar el 2027 cuando salga (al aprobarlo, `platform_param_decide` cierra la versión 2026) |
| P2 | Aporte personal, patronal, IECE y SECAP | Personal 9,45 %; patronal 11,15 % (total 20,60 %). Además, 1 % de la planilla a cargo del empleador: IECE 0,5 % + SECAP 0,5 % (al Tesoro desde 2015). En 2026 hay proyectos para devolver el 0,5 % al SECAP; **no se encontró ley aprobada** (última prensa: 22-abr-2026). | Tabla de tasas del IESS (relación de dependencia, sector privado); Código Orgánico Monetario y Financiero, Disp. Gral. 11.ª (2.º Supl. RO 332, 12-sep-2014) | [IESS, tasas de aportación](https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf); [Estatuto del SECAP que transcribe el COMF (gob.ec)](https://www.gob.ec/sites/default/files/regulations/2018-11/Documento_Estatuto-Organico-%20secap%20-2016.pdf); [Primicias, 22-abr-2026 (prensa)](https://www.primicias.ec/economia/proyectos-ley-financiamiento-secap-iess-aportes-empleadores-ministerio-trabajo-121033/) | 9,45 / 11,15 / 0,5 (provisional) / 0,5 (provisional) | **Igual.** La tabla del IESS es de 2014 (sin fecha de vigencia); IECE y SECAP siguen provisionales |
| P3 | Base de aportación al IESS | Es materia gravada «todo ingreso susceptible de apreciación pecuniaria»: incluye trabajos extraordinarios y suplementarios, destajo, comisiones, sobresueldos, gratificaciones y «cualesquiera otras remuneraciones accesorias que tengan carácter normal». La compensación del salario digno no aporta. La base nunca es menor al SBU o al sectorial. El D13 no aporta (CT 112). Para indemnizaciones, el CT 95 excluye utilidades, fondo de reserva, «viáticos o subsidios ocasionales», D13, D14 y salario digno. | LSS art. 11; CT arts. 95 y 112 | [LSS, compilación al 21-ago-2018 (Casa de la Cultura)](https://casadelacultura.gob.ec/lotaip/4/2021/Enero/Ley-de-Seguridad-Social.pdf); [Código del Trabajo, reforma al 9-abr-2026 (SERCOP)](https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf) | `v_gross` = sueldo + recargo eventual + horas + bonos. No hay rubro de viáticos, transporte ni alimentación | **Igual** en lo que el sistema tiene. Viáticos y bonos ocasionales: pregunta al contador |
| P4 | Fondos de reserva | 8,33 % de la remuneración de aportación a quien trabaja **más de un año** con el mismo empleador. Por defecto se paga cada mes con el sueldo; si el trabajador pide acumular, el empleador lo deposita en el IESS dentro de los 15 primeros días del mes siguiente. Pago proporcional por días en el mes del aniversario: **sin fuente oficial**. | CT arts. 196, 197 y 201 (reforma RO Supl. 644, 29-jul-2009); Res. IESS C.D. 316 (5-may-2010) | [C.D. 316 (gob.ec)](https://www.gob.ec/regulaciones/resolucion-cd-316); [IESS, fondos de reserva](https://www.iess.gob.ec/en/web/afiliado/fondos-de-reserva); CT (enlace de P3) | 8,33 desde el mes 13 (provisional); mensual o al IESS; proporcional por días desde el aniversario | **Igual.** El 8,33 % es la cifra oficial, no un redondeo; lo proporcional por días queda por verificar |
| P5 | Divisor de la hora | 240 horas aparece en una norma del MDT, pero solo para la compensación del salario digno («jornada laboral mensual equivalente a doscientas cuarenta (240) horas»). El CT no fija divisor; solo dice que el recargo se calcula sobre «la hora de trabajo diurno» (art. 55.2). | MDT-2026-087, Disp. Gral. 2.ª; CT art. 55 | [MDT-2026-087 (trabajo.gob.ec)](https://www.trabajo.gob.ec/wp-content/uploads/2026/04/2.3-Acuerdo-Ministerial-MDT-2026-087.pdf) | `hour_divisor` = 240 (provisional) | **Igual** a la práctica; sin norma general (sigue provisional) |
| P6 | Jornada parcial y jornada eficiente | Parcial permanente: hasta 36 h/semana y 160 h/mes. Jornada eficiente: 40 h en 5 días, máximo 10 h/día, pactada en el contrato o en una adenda y registrada en el MDT en 30 días; recargos del art. 55 si pasa de 40 h/semana. El CT 47.2 también fija el máximo de 10 h/día. | MDT-2018-0135, arts. 3-4 (RO 265, 19-jun-2018); MDT-2026-059, arts. 9-10 (firmado 27-feb-2026; rige desde su publicación en el RO); CT art. 47.2 | [MDT-2018-0135 (copia del RO, Asobanca)](https://asobanca.org.ec/wp-content/uploads/2021/06/MDT-2018-0135.pdf); [MDT-2026-059 (trabajo.gob.ec)](https://www.trabajo.gob.ec/wp-content/uploads/2026/03/2.7-ACUERDO-MINISTERIAL-MDT-2026-059.pdf) | `part_time_max_weekly_hours` = 36 (provisional); `efficient_daily_hours` = 10 | **Igual.** MDT-2026-059 solo deroga el MDT-2018-0219, no el 0135 |
| P7 | Tabla del IR 2026 y fracción básica | 0–12.208: 0 %; 12.208–15.549: 5 %; 15.549–20.188: 167 + 10 %; 20.188–26.700: 631 + 12 %; 26.700–35.136: 1.412 + 15 %; 35.136–46.575: 2.678 + 20 %; 46.575–62.005: 4.965 + 25 %; 62.005–82.679: 8.823 + 30 %; 82.679–109.956: 15.025 + 35 %; desde 109.956: 24.572 + 37 %. Aplica desde el 1-ene-2026. | Res. SRI NAC-DGERCGC25-00000043, art. 2 (firmada 29-dic-2025); LRTI art. 36 | [Resolución en sri.gob.ec](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=bb7aac3c-251d-4243-9477-10a3ba8e7355&nombre=NAC-DGERCGC25-00000043.pdf) | `ir_table` oficial (F-199, `20261027610000`); `ir_basic_fraction` = 12.208 | **Igual** (las 10 filas). El caso 2.000/mes → 816,28 al año → 68,02 al mes cuadra con la tabla (sin rebaja) |
| P8 | Canasta familiar básica (tope de gastos personales) | CFB de enero de 2026: USD 821,80. La ley manda usar la canasta «al mes de enero del ejercicio fiscal», y el SRI usa 821,80 para 2026. | INEC, informe de canastas de enero de 2026; LRTI, artículo innumerado tras el art. 10; boletines SRI NAC-COM-26-006 (6-feb-2026) y 032 (5-jun-2026) | [INEC, enero 2026](https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/canastas/2026/enero/1.Informe_Ejecutivo_Canastas_Analiticas_ene_2026.pdf); [SRI, boletín 006](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/ea002a89-17d8-4cdf-be42-affedbe3f8d8/BOLET%C3%8DN%20006%20-%20SRI%20HABILITA%20LA%20PROYECCI%C3%93N%20DE%20GASTOS%20PERSONALES%202026%20PARA%20REDUCIR%20EL%20IMPUESTO%20A%20LA%20RENTA.pdf) | `family_basket` = 821,80 (2026) | **Igual** |
| P9 | Gastos personales: 18 %, topes y cargas | 18 % del menor valor entre los gastos y la CFB × 7 sin cargas, × 9 (1), 11 (2), 14 (3), 17 (4) y 20 (5 o más). × 100 «cuando el contribuyente **o sus cargas familiares** tienen discapacidad o enfermedades catastróficas, raras o huérfanas». En Galápagos, × IPCEG 1,803. Cargas: padres, cónyuge o pareja e hijos «hasta los 21 años» (el boletín de febrero dice «hasta el año en que cumpla los 21 años») o con discapacidad, que no perciban ingresos gravados (el SRI admite hasta 1 SBU al año). | LRTI, artículo innumerado tras el art. 10, sustituido por el art. 3 del Decreto-Ley Orgánica para el Fortalecimiento de la Economía Familiar (Supl. RO 335, 20-jun-2023); el × 100 viene de una reforma posterior y lo confirman los boletines del SRI de 2026 | [Decreto-Ley de 2023, edición del SRI](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/de132165-dc5e-4267-a8a8-b9368be697f9/Ley_Organica_Fortalecimiento_Econ_Familiar_20_jun_2023.pdf); [SRI, boletín 032](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/e6837384-9873-40b6-a927-6518b81635ac/BOLETI%CC%81N%20032%20-%20%20JUNIO,%20MES%20PARA%20ACTUALIZAR%20LA%20PROYECCI%C3%93N%20DE%20GASTOS%20PERSONALES%202026.pdf); boletín 006 (enlace de P8) | 18; topes 7/9/11/14/17/20; −1 → 100; hijos con edad ≤ 21 al cierre del mes del rol; para el × 100 mira la discapacidad de la persona y de sus cargas y la marca de enfermedad catastrófica de la ficha, que es «del trabajador o de una carga» (revisado el 30-oct); cita la «Ley Orgánica de Simplificación y Progresividad Tributaria» | **Valores iguales.** **Distinto:** la ley citada (D5). La enfermedad catastrófica de una carga **ya daba las 100 canastas** con la marca de la ficha, que es la casilla única del formulario SRI-GP («trabajador o sus cargas familiares»); se corrigió su etiqueta (D4, F-295, 30-oct). El decreto-ley de 2023 dice × 20 y el SRI aplica × 100: la norma que lo subió, por verificar. La edad de los hijos: pregunta al contador |
| P10 | Exoneraciones del IR: tercera edad y discapacidad | «Mayores de sesenta y cinco años»: 1 fracción básica. Discapacidad: hasta 2 fracciones, proporcional al grado (30-49 % → 60 %; 50-74 % → 70 %; 75-84 % → 80 %; 85-100 % → 100 %). No se suman: se aplica la más favorable. El documento se entrega al empleador hasta el 15-ene. | LRTI art. 9 núm. 12; RLRTI arts. 49 y 50; reglamento de la ley de discapacidades derogada (art. 6 en el extracto del SRI). No se encontró reglamento de la ley de 2025 | [Extracto del SRI](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/c766ad17-157b-47dd-a17d-cdd3ed3a3d54/Art.+49+y+50+Base+imponible+tercera+edad+y+personas+con+discapacidad.pdf) | 65 años y 1 fracción; 2 fracciones y tabla 60/70/80/100 (provisional); se toma la mayor | **Igual.** La tabla sigue provisional porque su reglamento es de la ley derogada |
| P11 | Recargos y pago del feriado | Nocturno (19:00 a 06:00): + 25 %. Suplementarias: + 50 % hasta las 24:00 y + 100 % de 24:00 a 06:00, sobre la hora diurna; máximo 4 h/día y 12 h/semana. Sábado y domingo: + 100 %. En feriado el día se paga como trabajado (art. 66); si se trabaja, el MDT aplicó + 100 % (art. 55.4) el 2-ene y el 26-jun-2026, según prensa y bufete. | CT arts. 49, 55, 65 y 66 | CT (enlace de P3); [nmslaw sobre el 26-jun-2026 (bufete)](https://nmslaw.com.ec/blog/2026/07/06/ecuador-efectos-laborales-feriado-26-junio/) | 25 / 50 / 100 / 100; 4 y 12; 19:00 y 06:00 | **Igual** |
| P12 | D13 y D14: periodos, fechas y regiones | D13: 1/12 de lo ganado (CT 95), mensual por defecto; acumulado a pedido escrito hasta el 24-dic; periodo del 1-dic al 30-nov. D14: 1/12 del SBU; acumulado hasta el 15-mar (Costa e Insular) o el 15-ago (Sierra y Amazonía); periodos del 1-mar a fin de febrero y del 1-ago al 31-jul. Pedido escrito del 1 al 15 de enero, o 15 días desde el ingreso. Registro en el MDT: D13 del 5-ene al 5-feb (dígitos 1-5) y del 6-feb al 6-mar (6-0); D14 Sierra del 20-ago al 20-sep y del 21-sep al 21-oct; D14 Costa del 20-mar al 20-abr y del 21-abr al 21-may. | CT arts. 111-113; MDT-2023-140 arts. 9-11 (el MDT-2025-053 no los cambió) | [MDT-2023-140 (trabajo.gob.ec)](https://www.trabajo.gob.ec/wp-content/uploads/2024/01/MDT-2023-140-AM-Obligaciones-empleador-y-procedimientos-de-inspeccion-14-11-23-signed.pdf); [MDT-2025-053 (trabajo.gob.ec)](https://www.trabajo.gob.ec/wp-content/uploads/2025/06/ACUERDO-MINISTERIAL-MDT-2025-053.pdf); CT (enlace de P3) | Inicios 12 / 8 / 3; fechas 12-24, 08-15 y 03-15; pedido 01-15 y 15 días; mismas ventanas; los acumulados se pagan con el rol de noviembre, julio o febrero (antes de la fecha límite) | **Igual.** Verificado el 30-oct con el texto de los arts. 111 y 113: mensuales por omisión y acumulados «a pedido escrito», persona por persona en la ficha (D13 y D14 por separado, con la fecha del pedido escrito, obligatoria si algo se acumula) |
| P13 | Vacaciones | 15 días corridos al año; con más de 5 años, + 1 por cada año excedente, máximo + 15; menores de 16 años: 20 días; de 16 y 17: 18 días; valor = 1/24 de lo percibido en el año, con extras y «toda otra retribución accesoria» normal; acumulables hasta 3 años; no gozadas, sin recargo (art. 76), salvo el art. 74 (+ 100 %). | CT arts. 69-76 | CT (enlace de P3) | 15; 5; 15; 24; 20/18 con corte en 16 años; 100 %; 3 años | **Igual.** Qué entra en «lo percibido» (bonos): pregunta al contador |
| P14 | Maternidad, enfermedad, paternidad y lactancia | Maternidad: 12 semanas (+ 10 días por parto múltiple); para las afiliadas del CT, el IESS paga el 75 % y el empleador el 25 %. Paternidad: 15 días (+ 5 por cesárea o parto múltiple; + 8 si es prematuro; 25 por enfermedad grave o discapacidad severa). Lactancia: 6 h durante 15 meses desde que termina la licencia de maternidad. Enfermedad: el IESS paga desde el cuarto día; los 3 primeros días los paga el empleador, **al 50 % según la LSS art. 106** y al 100 % según la Procuraduría (Oficio 10097, en una nota de bufete del 17-feb-2025). | CT arts. 152, 153 y 155; LSS art. 106; IESS (Res. C.S. 318 y C.S. 358) | CT (enlace de P3); LSS (enlace de P3); [IESS, nota del 16-dic-2024 sobre maternidad](https://iess.gob.ec/web/empleador/noticias?p_p_id=101_INSTANCE_DJ7t&p_p_lifecycle=0&p_p_col_id=column-2&p_p_col_count=2&_101_INSTANCE_DJ7t_struts_action=%2Fasset_publisher%2Fview_content&_101_INSTANCE_DJ7t_assetEntryId=29650542&_101_INSTANCE_DJ7t_type=content&_101_INSTANCE_DJ7t_groupId=10174&_101_INSTANCE_DJ7t_urlTitle=todo-lo-que-debe-saber-sobre-el-subsidio-de-maternidad&redirect=%2Fweb%2Fempleador%2Fnoticias%3FmostrarNoticia%3D1); [nmslaw sobre la Procuraduría (bufete)](https://nmslaw.com.ec/blog/2025/02/17/pago-remuneracion-dias-incapacidad-pge-ecuador/) | 25 (provisional); 3 días al 100 % (provisional); 15; 6 h | **Igual** en maternidad, paternidad y lactancia. **Enfermedad: distinto del texto de la LSS (50 %)**; lo decide el contador (D6). Desde D65 (30-oct, `20261029250000`): repartida por omisión (3 días el empleador, desde el 4.º el IESS) y al 100 %, provisional: el CT da el 50 % (art. 42 num. 19) solo a quien no tiene derecho al IESS, el art. 54 dice que no se pierde la remuneración por una enfermedad comprobada y la Constitución (art. 326 num. 3) manda la lectura más favorable |
| P15 | Contrato eventual u ocasional | + 35 % «del valor hora del salario básico del sector al que corresponda el trabajador». | CT art. 17, incisos 2.º y 3.º (reformados por el RO Supl. 351, 29-dic-2010) | CT (enlace de P3) | 35 % (provisional) sobre el SBU, desde 2015-04-20, citando la ley de 2015 | **Igual en 2026** mientras el sectorial no pase de 482 (P23). La fecha y la ley citadas son distintas (D5) |
| P16 | Salida | Desahucio: 25 % de la última remuneración por año de servicio; aviso de 15 días; liquidar en 15 días (arts. 184-185). Despido: hasta 3 años, 3 remuneraciones; más de 3 años, 1 por año, máximo 25; «la fracción de un año se considerará como año completo» (art. 188). Ineficaz: además, un año de remuneración (art. 195.3). Prueba: hasta 90 días, una sola vez (art. 15). Discapacidad: 18 meses de la mejor remuneración (ley de 2025, art. 56; texto oficial no leído). | CT arts. 15, 184, 185, 188 y 195.3; Ley Orgánica de las Personas con Discapacidad (4.º Supl. RO 73, 3-jul-2025), art. 56 | CT (enlace de P3) | 25; 3 / 3 / 25; 12; 18; 90; 15; desahucio por años completos (provisional) | **Igual.** El art. 185 no dice qué pasa con la fracción de año (el 188 sí): sigue la pregunta 5 de `docs/25` §8 |
| P17 | Utilidades y salario digno | 15 % = 10 % por días + 5 % por cargas (cónyuge o conviviente, hijos menores de 18, hijos con discapacidad). Se liquidan hasta el 31-mar y se pagan en 15 días: el MDT escribe «Pagará hasta el 15 de abril». Registro: del 20-abr al 20-may (1-5) y del 21-may al 21-jun (6-0). Salario digno 2025: USD 506,99; la compensación se paga **hasta el 31-mar-2026**, con hasta el 100 % de las utilidades; en el ingreso cuentan las utilidades **del ejercicio anterior** pagadas en el año. El salario digno 2026 aún no se publica. | CT arts. 97 y 105; MDT-2023-140 arts. 13-16 y 18; MDT-2026-087 arts. 3, 5, 6 y 7 | MDT-2023-140 (enlace de P12); MDT-2026-087 (enlace de P5) | 10 / 5; 04-15; mismas ventanas; 506,99 (2025); tope 100 % (provisional) sobre lo que queda tras el 15 %; sin fecha propia para la compensación; suma las utilidades **del mismo ejercicio** | **Igual** en 10/5, fechas y 506,99. **Distinto:** las utilidades que entran en el ingreso (D2). **Falta:** la fecha del 31-mar (D3). Las dos, corregidas por `20261029255000` (D67, 30-oct) |
| P18 | Feriados 2026 (y Quito) | Por el CT art. 65 y sus traslados: 1-ene, 16 y 17-feb, 3-abr, 1-may, 25-may (traslado del 24), 10-ago, 9-oct, 2 y 3-nov, 25-dic; en Quito, 6-dic (domingo) → lunes 7-dic. Además hay cuatro **suspensiones de jornada por decreto**, no recuperables, para el sector público y el privado: 2-ene (D.E. 249), **30-abr (D.E. 354, RO 3.er Supl. 258; encontrado el 4-nov)**, 26-jun (D.E. 431) y **20-nov-2026 (D.E. 507, 22-sep-2026)**. 2027: no se revisó. | CT art. 65 (reformado por el RO Supl. 906, 20-dic-2016); D.E. 249, 431 y 507 (sin leer su texto) | CT (enlace de P3); [Gobernación de Loja, D.E. 507](https://gobernacionloja.gob.ec/suspension-de-jornada-laboral-este-20-de-noviembre-impulsara-el-turismo-y-el-fiavl-2026/); [Lexis, D.E. 249 (editorial)](https://www.lexis.com.ec/noticias/gobierno-suspende-jornada-laboral-del-2-de-enero-de-2026-para-fomentar-el-turismo-interno); nmslaw (enlace de P11); [El Comercio, 7-dic (prensa)](https://www.elcomercio.com/actualidad/ecuador/ecuador-dia-descanso-feriados-2026/) | 11 fechas (provisional) y 7-dic para Quito (provisional); cita la LOSEP art. 25; no tiene los tres días por decreto | **Igual** en los 11 feriados y el 7-dic. **Falta:** los 3 días por decreto (D1). Cargados por `20261029250000` como `work_suspension_days`, provisional (D66, 30-oct; el D.E. 431 se leyó en su PDF); el 30-abr, por `20261104100000` (D114, 4-nov) |
| P19 | Plazos | 103: del día 10 al 28 del mes siguiente según el 9.º dígito (calendario mensual del SRI). RDEP 2025: del 21-ene al 7-feb según el dígito (Res. NAC-DGERCGC24-00000037). 107: durante enero (LRTI art. 50). Proyección de gastos: durante febrero, y otra en junio si cambia algo. IESS: aportes dentro de los 15 días del mes siguiente; aviso de entrada en 15 días; novedades en 3 días término (LSS art. 73). Registro en el SUT: hasta 1 mes. Acta de finiquito: 15 días. Pago directo en 15 días y consignación en 15 más; el texto dice «plazo» en los dos casos. | LSS art. 73; MDT-2025-053 arts. 2, 6 y 7 (sustituyen los arts. 6, 19 y 20 del MDT-2023-140); SRI | [SRI, boletín RDEP NAC-COM-26-001](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/24fd0a1b-e7db-466b-8514-5745987b46cc/BOLET%C3%8DN%20001%20-%20EMPLEADORES%20DEBEN%20PRESENTAR%20EN%20ENERO%20EL%20ANEXO%20DE%20RETENCIONES%20EN%20LA%20FUENTE%20BAJO%20RELACI%C3%93N%20DE%20DEPENDENCIA%20%28RDEP%29.pdf); [SRI, calendario por dígito (página del IVA)](https://www.sri.gob.ec/en/impuesto-al-valor-agregado-iva); MDT-2025-053 (enlace de P12); LSS (enlace de P3) | 10…28 (provisional); mismas fechas del RDEP; 01-31 (cita el RLRTI art. 96); 02-28; 15; 15; 3; 1 mes; 15; 30 (provisional) | **Igual.** Detalles menores de cita y de años bisiestos (D5 y D7) |
| P20 | Esquema del RDEP y CSV de Salarios en Línea | El SRI sigue publicando el «Esquema - RDEP.xsd» con fecha 14-dic-2023; ficha técnica «vigente para ejercicio fiscal 2024»; programa RDEP del periodo 2026 (17-mar-2026). El CSV de Salarios en Línea está en un portal con usuario. | SRI, anexos y guías | [SRI, anexos y guías](https://www.sri.gob.ec/en/formularios-e-instructivos1) | Edge `compliance-files` (HEAD); no se revisó en esta tarea | **Igual** en la versión del XSD (sin comparar campo por campo). CSV: por verificar |
| P21 | IVA y consumidor final | IVA general 15 % desde el 1-abr-2024 (D.E. 198). 8 % para servicios turísticos en feriados, decreto por decreto; en 2026, según prensa: D.E. 271, 304, 348, 368 y 465. Consumidor final: solo por montos **menores** a USD 50 (D.E. 586, RO 186, 10-nov-2022; según bufete, texto oficial no leído). | D.E. 198; Reglamento de Comprobantes de Venta, art. 19 | Página del IVA del SRI (enlace de P19); [nmslaw, consumidor final (bufete)](https://nmslaw.com.ec/blog/2022/11/20/facturas-identificacion-adquiriente/) | `tax_rate_periods`: 15 % (D.E. 198); el 8 % lo carga el dueño; tope 50 (pide datos si el importe es mayor que 50) | **Igual** en 15 %. Exactamente 50,00: por verificar |
| P22 | 10 % de servicio (Acuerdo 00365 de 2006) | No se pudo confirmar su vigencia, el reparto ni si aporta al IESS. Una página del Ministerio de Turismo que lista un acuerdo de 2007 como «vigente» no abrió (el dominio no respondió). | Acuerdo 00365 (2006) | Intento fallido: [turismo.gob.ec](https://www.turismo.gob.ec/wp-content/uploads/2016/04/REGULA-LOS-BENEFICIARIOS-DE-PROPINAS-EN-BARES.pdf) | Cuenta 2.1.17 (pasivo), fuera del rol | **Por verificar** |
| P23 | Salarios sectoriales 2026 (turismo y alimentación) | No se encontró una tabla sectorial 2026 en trabajo.gob.ec; la última oficial es el MDT-2024-301 (para 2025). Ningún sueldo puede ser menor al SBU (MDT-2025-195, disposición general única). | MDT-2024-301 (no leído); MDT-2025-195 | [MDT-2024-301 (trabajo.gob.ec)](https://www.trabajo.gob.ec/wp-content/uploads/2024/12/ACUERDO-MINISTERIAL-NRO.-MDT-2024-301-signed.pdf) | El mínimo solo mira el SBU | **Por verificar** |

## Diferencias que hay que corregir

Era una lista para el desarrollador y el contador. **Al 30-oct**, D1, D2, D3, D4 y D6 tienen su estado al final de cada una (frente «La nómina como dice la ley»: migraciones `20261029250000` y `20261029255000`, decisiones D65, D66 y D67 de `docs/09`); D5 y D7 siguen. Los
cambios de parámetros van por `platform_param_draft` (G07). Los cambios de
regla van en una migración nueva, con su fila en `docs/41`.

**D1 · Faltan los tres días de suspensión de jornada de 2026 (prioridad alta: uno es el 20 de noviembre).**

- **Evidencia.** La Gobernación de Loja (22-sep-2026) informa que el D.E. 507
  suspende la jornada del viernes 20-nov-2026 «tanto para el sector público como
  para el privado» y que «no será recuperable».
- **Los otros dos días** salen de prensa y de un bufete: el D.E. 249 (2-ene) y
  el D.E. 431 (26-jun).
- **Lo que dijo el MDT.** Para el 26-jun, según nmslaw, pidió tratar la jornada
  trabajada como trabajo en un día de descanso obligatorio, con 100 % de recargo
  (CT art. 55.4). Para el 20-nov todavía no hay un pronunciamiento del MDT;
  solo hay la opinión de una abogada en Primicias.
- **Qué tiene el sistema.** La versión 2026 de `holidays` no tiene esas tres
  fechas. Si alguien trabaja el 20-nov, `is_holiday` dice que no es feriado y
  esas horas no llevan el 100 %.
- **Qué cambiaría.** Primero hay que leer el texto de los decretos. Después,
  cargar una versión nueva de `holidays` 2026, provisional, con las fechas
  `2026-01-02`, `2026-06-26` y `2026-11-20`, citando los decretos. La otra
  opción es una clave propia de «suspensiones de jornada».
- **Ojo antes de decidir.** `is_holiday` también decide qué días son hábiles en
  el calendario de obligaciones (`20261013080000`). Por eso ponerlas en
  `holidays` también mueve plazos. Además, conviene revisar si alguien trabajó
  el 2-ene o el 26-jun en los roles ya cerrados.
- **Estado (30-oct).** Hecho de forma provisional (D66, `20261029250000`): una
  clave propia, `work_suspension_days`, con la versión 2026 (2-ene, 26-jun y
  20-nov) aprobada y provisional, que solo usa la clasificación de horas
  (`is_non_working_day`): lo trabajado esos días lleva el 100 %, el criterio
  del MDT del 1-jul-2026. Los plazos no cambian. El texto del D.E. 431 se leyó
  en su PDF; el de los D.E. 249 y 507, no. En la base del dueño no hay roles
  cerrados de 2026, así que no hay nada que revisar del 2-ene ni del 26-jun.
- **Estado (4-nov).** **Eran cuatro días, no tres.** Las dos investigaciones
  del 4-nov encontraron el D.E. 354 (dado el 4-abr-2026; RO 3.er Supl. 258,
  6-abr-2026), leído en el Registro Oficial: «Suspender la jornada de trabajo
  en todo el territorio nacional, para el sector público y privado, el día
  jueves 30 de abril de 2026» y «no será recuperable». La migración
  `20261104100000` (D114) lo suma a la versión 2026 (2-ene, 30-abr, 26-jun y
  20-nov), provisional por el pago (D66). Una investigación leyó el D.E. 507
  en su copia firmada y la otra ubicó los D.E. 249, 431 y 507 en los índices
  del Registro Oficial. En la base del dueño no hay nóminas de abril.

**D2 · Salario digno: el sistema cuenta las utilidades del mismo ejercicio (prioridad media).**

- **Evidencia (texto oficial).** El art. 5 del MDT-2026-087 dice qué cuenta en
  el ingreso del año 2025. La letra e) dice: «La participación de utilidades a
  personas trabajadoras o extrabajadoras del ejercicio fiscal 2024 y pagadas en
  el año 2025».
- **Qué hace el sistema.** `profit_sharing_compute`
  (`20261013070000_g13_liquidaciones_vacaciones_utilidades.sql:1951`) suma
  `share_total`, que son las utilidades de la misma corrida. Es decir, cuenta
  las del ejercicio que se está liquidando.
- **Qué cambiaría.** Habría que usar las utilidades del ejercicio anterior que
  se pagaron dentro del año: la corrida anterior del mismo RUC, o un valor a mano
  si no pasó por el sistema. Se haría en una migración que actualice `docs/36`.
  El acuerdo sale cada año, así que hay que revisar el de 2026 cuando se publique.
- **Estado (30-oct).** Hecho (D67, `20261029255000`): el ingreso suma las
  utilidades de la corrida del ejercicio anterior del mismo RUC pagada en el
  año (la regla del RDEP) y la corrida avisa si no consta ese pago. El valor a
  mano para lo pagado fuera del sistema queda para E6b, si el contador lo pide.

**D3 · Falta la fecha de pago de la compensación del salario digno (prioridad media).**

- **Evidencia (texto oficial).** El art. 7 del MDT-2026-087 dice: «deberá
  pagarse … hasta el 31 de marzo de 2026».
- **Qué tiene el sistema.** Solo tiene `profit_sharing_payment_deadline` =
  15-abr. Con eso, una compensación pagada junto con las utilidades llegaría
  tarde.
- **Qué cambiaría.** Un parámetro nuevo (por ejemplo,
  `dignified_wage_payment_deadline` = «03-31», provisional porque se confirma con
  el acuerdo de cada año). También un aviso en la corrida de utilidades o una
  obligación en el calendario.
- **Estado (30-oct).** Hecho (D67, `20261029255000`):
  `dignified_wage_payment_deadline` = «03-31», aprobado y provisional, con su
  aviso en la corrida de utilidades, y la obligación «Pago de la compensación
  del salario digno» en el calendario de Declaraciones (`20261029258000`).

**D4 · La rebaja × 100 no contempla la enfermedad catastrófica de una carga (prioridad media).**

- **Evidencia.** Los boletines del SRI 006 y 032 de 2026 dicen que el × 100 se
  aplica «cuando el contribuyente o sus cargas familiares tienen discapacidad o
  enfermedades catastróficas, raras o huérfanas».
- **Qué tiene el sistema.** `ir_personal_expense_rebate` mira la discapacidad y
  la enfermedad catastrófica de la persona, pero de sus cargas solo mira la
  discapacidad. La tabla `employee_dependents` no tiene campo para la
  enfermedad de una carga.
- **Qué cambiaría.** Agregar ese dato, que es sensible por la LOPDP: va con la
  nota de protección de datos y con `docs/02`. Otra opción es permitir que el
  contador marque el caso a mano.
- **Estado (30-oct): no faltaba.** La marca «Enfermedad catastrófica (propia o
  de una carga)» de la parte sensible de la ficha ya daba las 100 canastas
  (sonda P9c: 3 600,00 de rebaja con 20 000 de gastos), y es justo la casilla
  única del formulario SRI-GP («trabajador o sus cargas familiares»). Se
  corrigió su etiqueta (rara o huérfana; la casilla del SRI-GP) y la guía del
  editor de cargas (F-295). No se agrega un campo por carga: sería un dato de
  salud de terceros que el SRI no pide uno por uno.

**D5 · Citas legales equivocadas o incompletas (prioridad baja: no cambia ningún número).**

Para corregir una cita hay que cargar una versión nueva con el mismo valor.

| Clave | Hoy cita | Debería citar |
| --- | --- | --- |
| `ir_personal_expense_rebate_pct` e `ir_personal_expense_caps` | «Ley Orgánica de Simplificación y Progresividad Tributaria» | Decreto-Ley Orgánica para el Fortalecimiento de la Economía Familiar (Supl. RO 335, 20-jun-2023), art. 3. El × 100 es una reforma posterior. Fuente: el enlace de P9 |
| `temporary_contract_surcharge_pct` | Ley Orgánica para la Justicia Laboral (2015), desde 2015-04-20 | CT art. 17, cuyos incisos 2.º y 3.º reformó el RO Supl. 351 (29-dic-2010), según la nota de la compilación |
| `holidays` y `local_holidays` | LOSEP art. 25 | Para el sector privado, la regla está en el CT art. 65 (reformado por el RO Supl. 906, 20-dic-2016), que incluye los traslados y los feriados locales |
| `sri_107_deadline` | RLRTI art. 96 | El SRI cita la LRTI art. 50 (boletín NAC-COM-26-001). La fecha es la misma |
| `iece_pct` y `secap_pct` | «prensa» | COMF, Disp. Gral. 11.ª (2.º Supl. RO 332, 12-sep-2014) |

**Estado (4-nov).** Las citas se corrigieron **en su lugar**, sin versión
nueva (D65 descartó una versión solo por la cita: sería otro aviso con el
mismo valor), con la cita anterior guardada en la nota de la versión
(migraciones `20261104100000`, D114, y `20261104105000`, D115): los gastos
personales citan la LRTI, art. innumerado tras el art. 10 (D.E. 742, RO
Supl. 335, 20-jun-2023; el × 100 es el literal c, art. 7 de la ley del RO
Supl. 461, 20-dic-2023); el 35 % del eventual, el CT art. 17 (RO Supl. 351,
2010); los feriados nacionales y el de Quito, el CT art. 65; el 107 anual,
la LRTI art. 50; los cinco días seguidos, el CT art. 50 y el MDT-2026-059
art. 3 (no el art. 52); la tabla de discapacidad dice que su ley está
derogada. **IECE y SECAP no se tocaron:** una investigación da media al COMF
y la otra no lo leyó (pregunta H9 de `preguntas.md`).

**D6 · Enfermedad: el sistema paga los 3 primeros días al 100 % y la LSS dice 50 % (lo decide el contador).**

- **La ley.** El art. 106 de la LSS (compilación de 2018) dice: «será de cargo del
  empleador el pago del cincuenta por ciento (50%) del sueldo o salario del
  trabajador durante los tres (3) primeros días de enfermedad no profesional».
- **La Procuraduría.** Según la nota de nmslaw del 17-feb-2025, el Oficio 10097
  concluye que el empleador paga el 100 %. Se apoya en el art. 54 del CT y en el
  reglamento de subsidios del IESS. El texto del oficio no se leyó, y el abogado
  confirma cuánto obliga a un empleador privado.
- **El sistema.** `sick_employer_pct` = 100, provisional. Es la opción que más
  favorece al trabajador. Ya está la pregunta 27 de `docs/25` §8. Ahora hay que
  hacerla con estas dos citas.
- **Estado (30-oct).** Decidido de forma provisional (D65, `20261029250000`):
  100 % (CT art. 54 y Constitución art. 326 num. 3, la lectura más favorable),
  y el formulario registra la enfermedad repartida por omisión. Si el
  contador elige 50 %, basta una versión nueva de `sick_employer_pct`.
- **Estado (4-nov).** Una de las dos investigaciones leyó el Oficio 10097
  (16-ene-2025, dirigido a la Secretaría Nacional de Planificación) en la
  recopilación de pronunciamientos de enero de 2025 de pge.gob.ec, págs. 37 a
  47: concluye 100 % si la persona ya tiene derecho al IESS, y obliga a la
  administración pública. La otra no lo encontró. Siguen sin coincidir: el
  100 % sigue provisional (pregunta H4). Ojo: el IESS publica su reglamento
  de subsidios (C.S. 318) rotulado «texto histórico ilustrativo»; los tres
  días se sostienen en la LSS art. 106.

**D7 · Detalles menores de fechas (prioridad baja).**

- `sri_gp_deadline` es «02-28», pero el SRI pide la proyección «durante febrero».
  En los años bisiestos (2028) el último día es el 29. El sistema avisa un día
  antes, que es el lado seguro.
- La compensación del salario digno vence el 31-mar, ver D3 (hecho el 30-oct).

**Cambios de estado que la evidencia permite (no cambian valores; los aprueba el contador)**

- `reserve_fund_pct` 8,33. La Res. C.D. 316 y la página del IESS dan
  textualmente «ocho coma treinta y tres por ciento (8,33%)» de la remuneración
  de aportación. Podría dejar de ser provisional en el porcentaje. Lo
  proporcional por días sigue por verificar.
- `maternity_employer_pct` 25. El IESS (nota del 16-dic-2024) dice «al IESS le
  corresponde el 75% de la remuneración y el 25% es obligación del empleador».
- `liquidation_payment_days` 30. El MDT-2025-053 (art. 20 nuevo) da 15 días
  para pagar directo y 15 más para consignar, y usa la palabra «plazo» en los
  dos casos (no «término»). Esto responde en parte la pregunta 43 de `docs/25`
  §8. Lo confirma el abogado.

## Por verificar

- **SBU 2027.** No está publicado al 29-oct-2026. Hay que cargarlo en diciembre
  (ver N11 del plan). Se revisa en el
  [listado de acuerdos del MDT](https://www.trabajo.gob.ec/acuerdos-ministeriales/).
- **IECE y SECAP en 2026.** No hay una página del IESS de 2026 que los liste.
  Los proyectos de ley de 2026 no aparecen aprobados (solo hay prensa hasta
  abril).
- **Divisor 240.** Solo hay una mención oficial, y es para el salario digno.
  Sigue siendo práctica.
- **Fondos de reserva proporcionales por días** en el mes del aniversario. No
  hay fuente oficial.
- **Texto de los D.E. 249 y 507.** No se leyó en el Registro Oficial (hay el
  boletín de la UTPL, la Gobernación de Loja, prensa y un bufete). El del D.E.
  431 sí se leyó, en el PDF del decreto (30-oct). *4-nov:* el D.E. 507 se
  leyó en su copia firmada y los D.E. 249, 431 y 507 aparecen en los índices
  del Registro Oficial; el D.E. 354 (30-abr), que faltaba, se leyó en el
  Registro Oficial (D1).
- **Lo trabajado el 20-nov-2026.** El MDT no se pronunció al 29-oct; el
  sistema sigue su criterio del 1-jul-2026 sobre el 26-jun (D66).
- **Oficio 10097 de la Procuraduría (2025).** No se encontró en pge.gob.ec
  (búsqueda y compilaciones mensuales: 404); solo se leyó la nota de NMS Law.
  *4-nov:* una investigación lo leyó (escaneado) en la recopilación de
  pronunciamientos de enero de 2025 de pge.gob.ec, págs. 37 a 47 (ver D6).
- ~~**El tope de 100 canastas.**~~ *Resuelto el 4-nov:* lo subió el art. 7
  de la ley del RO Supl. 461 (20-dic-2023), que sustituyó el literal c del
  art. innumerado tras el art. 10 de la LRTI («multiplicado por cien
  (100)»), leído en la edición de la LRTI con reformas al 1-abr-2026.
- **Decretos del IVA del 8 % de 2026.** Solo hay prensa.
- **Vigencia del MDT-2018-0135 (jornada parcial).** No se encontró una
  derogatoria, pero tampoco una confirmación de que siga vigente.
- **Tabla 60/70/80/100 de la discapacidad.** Viene del reglamento de la ley
  derogada. No se encontró reglamento de la Ley Orgánica de las Personas con
  Discapacidad de 2025.
- **Ley de discapacidad de 2025, art. 56 (18 remuneraciones).** El texto oficial
  no se leyó en esta pasada.
- **Edad de la tercera edad.** La ley dice «mayores de sesenta y cinco años» y el
  sistema exonera desde que la persona cumple 65. Falta confirmar si «mayores de
  65» incluye a quien ya los cumplió.
- **LSS.** La copia leída es la compilación al 21-ago-2018. No se revisaron
  reformas posteriores a los arts. 11, 73 y 106.
- **Registro Oficial de la tabla del IR.** El número (2.º Supl. RO 194,
  30-dic-2025) no aparece en el PDF del SRI.
- **Calendario del 103.** Se tomó de la tabla mensual del SRI (página del IVA).
  El RLRTI art. 102 no se leyó, y tampoco la regla de traslado cuando el
  vencimiento cae en día no hábil.
- **10 % de servicio (P22).** No hay vigencia confirmada. La página de
  turismo.gob.ec no abrió el 29-oct-2026.
- **Salarios sectoriales 2026 (P23).** No hay tabla oficial.
- **CSV de Salarios en Línea y cargas del IESS.** Están en portales con usuario.
- **Consumidor final por exactamente USD 50,00.** El bufete escribe «superiores
  a $50» y también «menor al indicado». El sistema permite 50,00 como consumidor
  final, porque solo pide datos si el importe es mayor que 50. Falta leer el
  texto vigente del art. 19 del reglamento.
- **Esquema del RDEP.** No se comparó campo por campo con la Edge
  `compliance-files`.

## Preguntas para el contador

Se dejaron solo las que dependen de su criterio. Las que ya están en `docs/25`
§8 llevan su número.

1. **Viáticos, transporte y alimentación.** ¿Aportan al IESS? La LSS art. 11
   grava las «remuneraciones accesorias que tengan carácter normal» y el CT
   art. 95 excluye los «viáticos o subsidios ocasionales». Su Excel los mete en
   la base. El sistema no tiene esos rubros: hoy solo podrían entrar como «bono»,
   y ese sí aporta.
2. **Bonos ocasionales.** ¿Entran en la base de las vacaciones (1/24, CT art. 71)
   y del D13 (CT art. 111, que remite al 95)? El sistema hoy los incluye.
3. **Fondos de reserva.** El 8,33 % ya es la cifra oficial (C.D. 316 e IESS), así
   que no hace falta decidir entre 8,33 % y 1/12. Queda una duda: ¿el IESS
   calcula proporcional por días el mes del aniversario, como hace el sistema?
4. **Enfermedad (pregunta 27).** Los 3 primeros días, ¿al 50 % (LSS art. 106) o
   al 100 % (Procuraduría, 2025)? El sistema paga 100 % (provisional, D65).
5. **Salario digno (pregunta 34).**
   - a) ¿Las horas extra entran en «el sueldo o salario mensual» del art. 5 a)
     del MDT-2026-087? El sistema las incluye.
   - b) La base del tope: el art. 6 la define como «el valor señalado por el
     empleador en los formularios 101 y 102». ¿Qué casillero es? El sistema usa
     lo que queda después del 15 %.
   - c) ¿Está de acuerdo con D2 (las utilidades del ejercicio anterior) y con D3
     (pagar hasta el 31-mar)? Ya están hechas (D67, 30-oct).
6. **Jornada parcial y aporte.** La LSS art. 11 dice que la base «en ningún caso»
   será menor al SBU o al sectorial. ¿El IESS acepta el aporte sobre el sueldo
   proporcional de una jornada parcial? Es lo que hace el sistema.
7. **IECE y SECAP (pregunta 2).** En la planilla del IESS de octubre de 2026, ¿se
   siguen cobrando el 0,5 % y el 0,5 %?
8. **Hijos para el SRI.** ¿Un hijo cuenta todo el año en que cumple 21 y deja de
   contar el año siguiente, como dice el boletín SRI de febrero de 2026? El
   sistema lo cuenta hasta un día antes de que cumpla 22, mirando el cierre de
   cada mes.
   *Respondida el 4-nov:* el RLRTI art. 34 dice «hasta el año en el que
   cumplan 21 años de edad»; las dos investigaciones lo leen igual y el
   sistema ya lo hace así (D114). Una de ellas, con confianza media, pide
   que lo confirme el contador (`preguntas.md`, H23).
9. **Días de suspensión de jornada (D1).** ¿Las horas trabajadas el 2-ene, el
   26-jun y el 20-nov se pagan con el 100 %, y esos días cuentan como no hábiles
   para los plazos? Provisional (D66): 100 % y los plazos no se mueven.
10. **Para el abogado.** El art. 188 del CT trae una nota con el precedente de la
    Corte Nacional (Resolución de triple reiteración No. 2, RO Supl. 745,
    17-feb-2025): para el despido vale «la última mejor remuneración», que puede
    ser la del mes previo o la del mismo mes del despido. El sistema toma el
    último mes completo con rol. ¿Hay que comparar los dos meses?
    *Respondida el 4-nov:* las dos investigaciones leen que sí; la salida
    usa ahora la mayor entre el último mes completo con rol y la del mes de
    la salida (D114).

## Fuentes leídas el 29-oct (frente «La nómina como dice la ley»)

Las leyó el planificador del frente el 29-oct-2026 (hora de Quito) para las
decisiones D65, D66 y D67 de `docs/09` (F-293 a F-297). Las citas son
textuales salvo donde dice «resumen». Los PDF se pasaron a texto solo en la
computadora del desarrollador; no están en el repositorio.

### 1. Enfermedad no profesional (F-293)

- **LSS art. 106** — Ley de Seguridad Social (Ley 55, RO Supl. 465, 30-nov-2001;
  última modificación 21-ago-2018), copia de la Casa de la Cultura:
  https://casadelacultura.gob.ec/lotaip/4/2021/Enero/Ley-de-Seguridad-Social.pdf
  > «Art. 106.- SUBSIDIOS DE ENFERMEDAD Y MATERNIDAD.- Será de cargo del empleador la
  > prestación señalada en los artículos 42, numeral 19, y 153 del Código del Trabajo,
  > cuando el trabajador no reuniere los requisitos mínimos señalados en esta Ley para
  > causar derecho a la prestación del Seguro General de Salud Individual y Familiar.
  > Igualmente, será de cargo del empleador el pago del cincuenta por ciento (50%) del
  > sueldo o salario del trabajador durante los tres (3) primeros días de enfermedad no
  > profesional.»
  El mismo texto lo reproduce el IESS en la Resolución IESS-DG-2022-0038-RA (Quito,
  19-sep-2022): https://iess.gob.ec/documents/10162/24204997/IESS-DG-2022-0038-RA.pdf
- **Reglamento General sobre Prestación de Subsidios en Dinero (IESS, Res. C.S. 318 de
  12-dic-1978, con C.S. 358 y C.S. 557; texto compilado por el IESS)**:
  https://iess.gob.ec/documents/10162/14500438/C.S.+318
  > «Art. 16.- El Subsidio en dinero por enfermedad común, se pagará a partir del cuarto
  > día de incapacidad, en el caso de los trabajadores sometidos al Código del Trabajo y
  > hasta por veintiséis semanas. Los tres primeros días de incapacidad serán de cuenta
  > del patrono.»
  > «Art. 18.- La cuantía del subsidio en dinero por enfermedad común, durante las diez
  > primeras semanas, será igual al 75% del sueldo o salario promedio de los tres meses
  > de aportación anteriores […], y al 66% del mismo promedio hasta completar las veinte
  > y seis semanas.» (texto de la C.S. 358)
- **Código del Trabajo** (compilación del SERCOP, reforma al 9-abr-2026):
  https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf
  > Art. 42 num. 19: «Pagar al trabajador, cuando no tenga derecho a la prestación por
  > parte del Instituto Ecuatoriano de Seguridad Social, el cincuenta por ciento de su
  > remuneración en caso de enfermedad no profesional, hasta por dos meses en cada año,
  > previo certificado médico que acredite la imposibilidad para el trabajo o la
  > necesidad de descanso;»
  > Art. 54 (Pérdida de la remuneración), inciso 2.º: «Tanto en el primer caso como en el
  > segundo, el trabajador no perderá la remuneración si la falta estuvo autorizada por el
  > empleador o por la ley, o si se debiere a enfermedad, calamidad doméstica o fuerza
  > mayor debidamente comprobadas, y no excediere de los máximos permitidos.»
- **Constitución art. 326 num. 3** (copia del Ministerio de Defensa, actualizada a
  ene-2021):
  https://www.defensa.gob.ec/wp-content/uploads/downloads/2021/02/Constitucion-de-la-Republica-del-Ecuador_act_ene-2021.pdf
  > «3. En caso de duda sobre el alcance de las disposiciones legales, reglamentarias o
  > contractuales en materia laboral, estas se aplicarán en el sentido más favorable a
  > las personas trabajadoras.»
- **PGE, Oficio 10097 (2025)** — solo a través del bufete NMS Law (17-feb-2025):
  https://nmslaw.com.ec/blog/2025/02/17/pago-remuneracion-dias-incapacidad-pge-ecuador/
  Resumen del bufete: la PGE resolvió la contradicción entre CT 54, LSS 106 y el art. 16
  del reglamento: «el empleador debe pagar el 100% de la remuneración durante los
  primeros tres días de incapacidad», si el trabajador tiene derecho al Seguro General
  de Salud. **No se encontró el oficio en pge.gob.ec** (búsqueda y compilaciones
  mensuales de pronunciamientos: 404). Sigue provisional.

### 2. Suspensiones de jornada de 2026 (F-294)

- **Disposiciones Generales de la Ley reformatoria a la LOSEP y al CT (RO Supl. 906,
  20-dic-2016)**, en la compilación del SERCOP del CT (págs. 153-155):
  > «Tercera En aquellas industrias o labores del sector privado respecto de las cuales,
  > por su naturaleza y condición manifiesta, no puedan interrumpirse las actividades
  > durante los días de descanso obligatorio, se deberá designar otro tiempo igual de la
  > semana para el descanso, mediante acuerdo entre empleador y trabajadores, o bien,
  > pagar a sus trabajadores la remuneración que corresponda, con el correspondiente
  > recargo por trabajo extraordinario.»
  > «Quinta El Presidente de la República, mediante decreto ejecutivo, podrá suspender la
  > jornada de trabajo tanto para el sector público como para el privado, en días que no
  > son de descanso obligatorio, jornada que podrá ser compensada de conformidad con lo
  > que disponga dicho decreto.»
  > Art. 55 num. 4: «El trabajo que se ejecutare el sábado o el domingo deberá ser pagado
  > con el ciento por ciento de recargo.»
  > Art. 65 (Días de descanso obligatorio): «Además de los sábados y domingos, son días de
  > descanso obligatorio los siguientes: 1 de enero, viernes santo, 1 y 24 de mayo, 10 de
  > agosto, 9 de octubre, 2 y 3 de noviembre, 25 de diciembre y los días lunes y martes de
  > carnaval. Lo son también para las respectivas circunscripciones territoriales y ramas
  > de trabajo, los señalados en las correspondientes leyes especiales. […] Cuando los
  > días feriados de descanso obligatorio a nivel nacional o local establecidos en este
  > Código, correspondan a los días sábados o domingos, el descanso se trasladará,
  > respectivamente, al anterior día viernes o al posterior día lunes.» (reformado por
  > la Ley 0, RO Supl. 906, 20-dic-2016)
  > Art. 93: «Derecho a remuneración íntegra.- En los días de descanso obligatorio
  > señalados en el artículo 65 de este Código, los trabajadores tendrán derecho a su
  > remuneración íntegra.»
- **D.E. 431 (25-jun-2026)** — PDF del decreto alojado por Primicias:
  https://www.primicias.ec/uploads/files/2026/06/25/Decreto_Ejecutivo_No._431.pdf
  > «Artículo 1.- Suspender la jornada de trabajo en todo el territorio nacional, para el
  > sector público y privado, el día viernes 26 de junio de 2026.
  > Artículo 2.- La jornada de trabajo suspendida en el artículo 1 del presente Decreto
  > Ejecutivo, no será recuperable.
  > Artículo 3.- Durante el día de suspensión de la jornada de trabajo, se garantizará la
  > provisión de todos los servicios públicos […]»
  > Considerando: invoca la Disposición General Quinta de la Ley Orgánica Reformatoria a
  > la LOSEP y al Código del Trabajo. «Dado en los Estados Unidos de América, el 25 de
  > junio de 2026.»
- **D.E. 249 (17-dic-2025)** — texto del decreto no leído. Resumen de la Procuraduría
  Universitaria de la UTPL (boletín 29-2025, 18-dic-2025):
  https://procuraduria.utpl.edu.ec/Boletines/BOLET%C3%8DN_29-2025.pdf
  > «Suspender la jornada de trabajo en todo el territorio nacional, para el sector
  > público y privado, el viernes 02 de enero de 2026 […]. La jornada de trabajo
  > suspendida no será recuperable.»
  Lexis (17-dic-2025): https://www.lexis.com.ec/noticias/gobierno-suspende-jornada-laboral-del-2-de-enero-de-2026-para-fomentar-el-turismo-interno
- **D.E. 507 (22-sep-2026)** — texto oficial no leído. Gobernación de Loja (22-sep-2026):
  https://gobernacionloja.gob.ec/suspension-de-jornada-laboral-este-20-de-noviembre-impulsara-el-turismo-y-el-fiavl-2026/
  (suspende la jornada del viernes 20-nov-2026 «tanto para el sector público como para el
  privado», «no será recuperable»). Primicias (23-sep-2026): art. 2 «no será
  recuperable», art. 3 servicios; el decreto no dice «feriado» ni cómo se paga:
  https://www.primicias.ec/economia/suspension-jornada-laboral-ecuador-20noviembre-decreto-norecuperable-feriado-133207/
  El Comercio (23-sep-2026, actualizado 29-oct-2026): dos lecturas de abogados (recargo
  del 100 % por el art. 65 / compensar con otro descanso por la Disp. Gral. Tercera);
  **sin pronunciamiento del MDT al 29-oct-2026**:
  https://www.elcomercio.com/actualidad/negocios/pago-trabajar-feriado-noviembre-ecuador/
- **Criterio oficial más reciente sobre lo trabajado en una jornada suspendida**:
  comunicado del Ministerio del Trabajo del 1-jul-2026 sobre el 26-jun (el MDT primero
  dijo «jornada ordinaria» y el 1-jul rectificó): quien trabajó debe cobrar la jornada
  «como trabajo realizado en un día de descanso obligatorio», con el 100 % de recargo
  del art. 55 num. 4. Vía El Comercio:
  https://www.elcomercio.com/actualidad/negocios/ministerio-trabajo-recargo-feriado-ecuador/
  y El Diario (1-jul-2026):
  https://eldiario.ec/ecuador/ministerio-del-trabajo-aclara-pago-con-recargo-del-100-por-labor-en-el-feriado-del-26-de-junio-01072026/
- Plazos: no se encontró norma ni boletín del SRI o del IESS que traslade vencimientos
  por una suspensión de jornada (solo la regla general de feriados y fines de semana).

### 3. Enfermedad catastrófica de una carga (F-295)

- **SRI, Boletín NAC-COM-26-006 (6-feb-2026)**:
  https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/ea002a89-17d8-4cdf-be42-affedbe3f8d8/BOLET%C3%8DN%20006%20-%20SRI%20HABILITA%20LA%20PROYECCI%C3%93N%20DE%20GASTOS%20PERSONALES%202026%20PARA%20REDUCIR%20EL%20IMPUESTO%20A%20LA%20RENTA.pdf
  > «Cuando el contribuyente o sus cargas familiares tienen discapacidad o enfermedades
  > catastróficas, raras o huérfanas, la rebaja por gastos personales será del 18%,
  > calculada sobre el menor valor entre los gastos declarados y la canasta básica
  > familiar multiplicada por 100.»
- **Formulario SRI-GP 2026** (xlsx del SRI, copia en PDF alojada por Primicias,
  6-feb-2026): https://www.primicias.ec/uploads/files/2026/02/06/Formulario-SRI-GP-CONTINENTE.xlsx.pdf
  Trae UNA casilla: «TRABAJADOR O SUS CARGAS FAMILIARES CON DISCAPACIDAD, ENFERMEDADES
  CATASTRÓFICAS, RARAS O HUÉRFANAS» y «NÚMERO DE CARGAS FAMILIARES PARA REBAJA DE GASTOS
  PERSONALES». Nota 3: cargas = padres, cónyuge o pareja en unión de hecho e hijos hasta
  los 21 años o con discapacidad de cualquier edad, sin ingresos gravados.
- **Decreto-Ley Orgánica para el Fortalecimiento de la Economía Familiar (Decreto 742;
  RO Supl. 335, 20-jun-2023), art. 3** (edición del SRI):
  https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/de132165-dc5e-4267-a8a8-b9368be697f9/Ley_Organica_Fortalecimiento_Econ_Familiar_20_jun_2023.pdf
  > «c) Para las personas naturales con o a cargo de personas con enfermedades
  > catastróficas, raras y/o huérfanas, el monto de la rebaja por gastos personales será
  > equivalente al 18% del menor valor entre los gastos personales declarados en el
  > respectivo ejercicio fiscal y, el valor de la canasta familiar básica multiplicado por
  > veinte (20).»
  **Ojo:** el texto publicado dice 20; el SRI aplica 100 desde 2024 (boletín 006, SRI-GP
  2026; prensa 2024-2026). La norma que subió el tope a 100 no se identificó en esta
  pasada: queda «por verificar». El sistema ya aplica 100 (ir_personal_expense_caps,
  -1 → 100), lo que el SRI exige.

### 4. Salario digno (F-296)

- **Acuerdo MDT-2026-087 (30-mar-2026)**, leído entero:
  https://www.trabajo.gob.ec/wp-content/uploads/2026/04/2.3-Acuerdo-Ministerial-MDT-2026-087.pdf
  > Art. 2 (ámbito): «empleadores del sector privado, personas jurídicas o personas
  > naturales obligadas a llevar contabilidad, que hubieren generado utilidades en el año
  > 2025 […]».
  > Art. 3: salario digno 2025 = USD 506,99.
  > Art. 5 (ingreso mensual): «a) El sueldo o salario mensual del año 2025; b) La
  > decimotercera remuneración […]; c) La decimocuarta remuneración […]; d) Las comisiones
  > variables […]; e) La participación de utilidades a personas trabajadoras o
  > extrabajadoras del ejercicio fiscal 2024 y pagadas en el año 2025; f) Los beneficios
  > adicionales percibidos en dinero por el trabajador por contratos colectivos […]; y, g)
  > Los fondos de reserva correspondientes al año 2025.» Proporcional al tiempo trabajado
  > y, en jornada parcial, a las horas semanales sobre 40.
  > Art. 6: utilidades = «el valor señalado por el empleador en los formularios 101 y 102».
  > Art. 7: «La compensación económica para alcanzar el salario digno deberá pagarse a las
  > personas trabajadoras o extrabajadoras hasta el 31 de marzo de 2026. Para el efecto,
  > el empleador debe destinar hasta el 100% del valor de las utilidades […]. Si el valor
  > no alcanza […], deberá repartirse de manera proporcional […]».
  > Disposición General Segunda: «período anual de trescientos sesenta (360) días,
  > incluidas las vacaciones, y la jornada laboral mensual equivalente a doscientas
  > cuarenta (240) horas.»

### 5. Décimos por persona (pedido del dueño)

- **CT art. 111** (sustituido por el art. 21 de la Ley 0, RO Supl. 483, 20-abr-2015):
  > «Los trabajadores tienen derecho a que sus empleadores les paguen mensualmente, la
  > parte proporcional a la doceava parte de las remuneraciones que perciban durante el
  > año calendario. A pedido escrito de la trabajadora o el trabajador, este valor podrá
  > recibirse de forma acumulada, hasta el veinte y cuatro de diciembre de cada año.»
- **CT art. 113**:
  > «[…] una bonificación mensual equivalente a la doceava parte de la remuneración básica
  > mínima unificada para los trabajadores en general. A pedido escrito de la trabajadora
  > o el trabajador, este valor podrá recibirse de forma acumulada, hasta el 15 de marzo
  > en las regiones de la Costa e Insular, y hasta el 15 de agosto en las regiones de la
  > Sierra y Amazónica.»
  El sistema cumple: employee_payroll.d13_mode / d14_mode ('monthly' por omisión) y
  decimos_request_on (fecha del pedido escrito, obligatoria si se acumula), editables
  por persona en la ficha (EmployeeFields.tsx, PayrollFields).
