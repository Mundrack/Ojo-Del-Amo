# Vigilancia normativa: detectar cuándo cambian los parámetros de nómina e impuestos (Ecuador)

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

Investigación del 2026-10-09. Todas las URL se consultaron ese día salvo que se indique otra fecha.
Estados: **CONFIRMADO** = lo vi en la fuente oficial o lo comprobé yo mismo (descarga, extracción de texto o cálculo).
**PROBABLE** = varias fuentes secundarias coinciden (prensa, estudios jurídicos), pero no abrí el texto oficial.
**DUDOSO** = las fuentes se contradicen o no aparece nada.
Los archivos descargados se consultaron en local y no se versionan; cada fila trae su URL.

---

## 0. Resumen ejecutivo

1. **La fuente maestra es el Registro Oficial (R.O.).** Todo acuerdo, resolución o decreto con efectos generales se publica allí. Tiene **RSS funcional** (`/feed/`, WordPress) y sus PDF traen **texto extraíble** con un **SUMARIO en la página 1**. Si se vigila el R.O. a diario con palabras clave, se cubre casi todo. CONFIRMADO.
2. Los sitios de cada institución sirven de **segunda señal y de evidencia**, pero están incompletos. Ejemplo: el listado de acuerdos del Ministerio del Trabajo **no incluye** el acuerdo del SBU 2026, y su buscador interno tampoco lo encuentra. CONFIRMADO.
3. **datosabiertos.gob.ec** expone una API CKAN 2.9.3 que funciona, pero **no publica** el SBU, el IPC, la canasta, los feriados ni las tasas del IESS. No sirve para este fin. CONFIRMADO.
4. Hubo cambios recientes que justifican el vigilante y rompen supuestos:
   - El Ministerio del Trabajo pasó a llamarse **Ministerio de Trabajo y Desarrollo Humano (MTDH)** y sus acuerdos usan ahora el prefijo `MTDH-2026-…`.
   - El INEC **reemplazó la Canasta Familiar Básica de 1982 por la CFBC** y cambió la **base del IPC** en julio de 2026. Además, ahora publica el **décimo día hábil** de cada mes.
   - Desde julio de 2025 rige una **nueva Ley Orgánica de las Personas con Discapacidad**.
   - El **IVA al 8 % en feriados** (servicios turísticos, incluidos alimentos y bebidas) se decide por decreto con unos 10 días de aviso.
   - Las **tablas sectoriales 2026** seguían sin publicarse en febrero de 2026.
5. **Patrón temporal crítico:** el SBU y la tabla del impuesto a la renta (IR) se publican en la **segunda quincena de diciembre** y rigen el **1 de enero**. En 2025 la tabla salió el 30 de diciembre, a 2 días de regir. Por eso **una revisión semanal no basta en diciembre**: hace falta revisar a diario del 1 de diciembre al 15 de enero.
6. **Varios valores se pueden recalcular para validar:**
   - Fracción básica 2026 = 12.081 × (1 + 1,05 %) ≈ 12.208. CONFIRMADO con el boletín del INEC.
   - Salario digno 2025 = 811,19 / 1,60 = 506,99. El cálculo es correcto y las cifras de partida (oficio del INEC) constan en el A.M. MDT-2026-087. CONFIRMADO.
   Con esto el sistema puede **predecir** el valor esperado y **alertar si lo publicado difiere**.
7. **Arquitectura propuesta:**
   - Tabla global de **parámetros versionados**, con vigencia, base legal, URL y hash de la evidencia.
   - **Vigilante**: diario de bajo costo y semanal completo.
   - **Bandeja de "cambios detectados"** con la evidencia de cada uno.
   - **Correo al desarrollador.**
   - **Consola** para cargar el valor a mano, simular y aprobar. La aprobación rige para todos los tenants desde la fecha de vigencia.
   - **Confirmación** de RRHH y contabilidad en cada tenant.
   - **Nóminas cerradas inmutables**, con reliquidación cuando una norma tenga efecto retroactivo.
   - **LLM opcional**, solo para resumir. Nunca fija valores.

---

## 1. Hallazgos que cambian el diseño (con evidencia)

| # | Hallazgo | Evidencia | Estado |
|---|---|---|---|
| H1 | El Ministerio del Trabajo pasó a llamarse **Ministerio de Trabajo y Desarrollo Humano**. Sus acuerdos usan el prefijo `MTDH-2026-…` (p. ej. MTDH-2026-022 en el R.O. 386 del 8-oct-2026). El canal RSS del sitio ya se titula "Ministerio del Trabajo y Desarrollo Humano". | PDF del Octavo Suplemento R.O. 386 (texto extraído) · https://www.trabajo.gob.ec/feed/ · https://www.trabajo.gob.ec/acuerdos-ministeriales/ (último: MTDH-2026-012, 08-sep-2026) | CONFIRMADO |
| H1b | La fusión se ordenó por el Decreto Ejecutivo 427 (jun-2026): el MDT absorbe al Ministerio de Desarrollo Humano (ex-MIES) y a la Secretaría de Pueblos. | Considerandos del MTDH-2026-022 (R.O. 386, 8.º Supl.): "Decreto Ejecutivo Nro. 427, de 18 de junio de 2026 … fusión del Ministerio de Desarrollo Humano al Ministerio del Trabajo" · https://www.primicias.ec/politica/fusion-ministerio-trabajo-desarrollo-humano-secretaria-pueblos-gabinete-ecuador-125835/ · https://www.vistazo.com/politica/2026-06-19-daniel-noboa-decreta-fusiones-ministerios-JG11068405 | D.E. 427 (18-jun-2026) y fusión con Desarrollo Humano: CONFIRMADO. Secretaría de Pueblos y "ex-MIES": PROBABLE |
| H2 | El INEC creó la **CFBC** ("Canasta Familiar Básica de Consumo"), que **sustituye** a la CFB de 1982. Los datos desde julio de 2026 **no son comparables** con los anteriores. La **base del IPC** pasa a jul-2025–jun-2026 = 100 (ENIGHUR 2024–2025, con empalme). La publicación se hace el **décimo día laborable** de cada mes. CFBC de agosto de 2026: nacional USD 828,06, Sierra 841,76, Costa 817,07 y Quito 846,47. | Boletín técnico N° 08-2026-IPC: https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/2026/agosto/BOLETIN_TECNICO_IPC_2026_08.pdf (texto extraído con pdftotext) | CONFIRMADO |
| H3 | La regla del décimo día hábil viene de la Resolución CONEC 001-2026 (sesión extraordinaria del 7-may-2026) y rige desde mayo de 2026. Antes el IPC salía el cuarto día hábil. | https://www.ecuadorencifras.gob.ec/documentos/web-inec/Calendario_Estadistico/Calendario_estadistico_2026/ | CONFIRMADO (la regla) / PROBABLE (la fecha anterior) |
| H4 | Nueva **Ley Orgánica de las Personas con Discapacidad**: vigente desde el 3-jul-2025 (R.O. 4.º Supl. 73) y deroga la LOD de 2012. El texto oficial fija una deducción adicional del **150 %** para el empleador (Art. 54; la cifra de 50 % de fuentes secundarias es un error) y una exoneración de IR de hasta 2 fracciones básicas (Art. 81). No hallé el reglamento nuevo (nueva búsqueda el 9-oct-2026). | Texto de la LOPD publicado por el SRI: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/d62849ad-7ecd-4435-98b4-4070fedb1917/Ley%20Org%C3%A1nica%20de%20las%20Personas%20con%20Discapacidad.pdf · https://nmslaw.com.ec/blog/2025/07/07/ley-organica-personas-con-discapacidad-ecuador/ | CONFIRMADO (ley, 150 % y 2 FB) / DUDOSO (reglamento y vigencia de la tabla 60/70/80/100 %) |
| H5 | El IVA al 8 % para servicios turísticos en feriados se fija por decreto. El DE 513 se firmó el 29-sep-2026 para el 9–11-oct-2026. Incluye "alimentos y bebidas" (art. 5 de la Ley de Turismo). Otros decretos de 2026: 304 (Carnaval), 348 (Semana Santa) y 391 (Pichincha). | https://www.primicias.ec/economia/ecuador-reduccion-iva-feriado-octubre-turismo-guayaquil-133715/ · https://www.lexis.com.ec/noticias/decreto-ejecutivo-304-reduccion-del-iva-para-el-sector-turistico-durante-el-feriado-de-carnaval-2026 | PROBABLE |
| H6 | Tablas sectoriales 2026: en febrero de 2026 el acuerdo aún no se había emitido, y había debate sobre si solo se igualarían al SBU o si subirían un 2,4 %. | https://www.eldiario.ec/ecuador/salarios-minimos-sectoriales-en-ecuador-ministro-trabajo-25022026/ · https://www.eldiario.ec/ecuador/salarios-minimos-sectoriales-en-ecuador-2026-habra-alza-07022026/ | DUDOSO (no sé si ya se publicaron) |
| H7 | Las fuentes oficiales tienen **errores de datos**. En el Catastro Regulatorio del SRI, la fila 895 tiene publicación 2026-06-15 anterior a su emisión 2026-07-14, y los números de fila 890/891 están repetidos. | XLSX descargado y leído con openpyxl | CONFIRMADO |
| H8 | Algunos PDF oficiales son **escaneos sin texto**. La Res. C.D. 501 del IESS es una imagen JPEG; hace falta OCR. | https://iess.gob.ec/documents/10162/33703/C.D.+501 | CONFIRMADO |
| H9 | Hay **bloqueos y lentitud**. Desde esta máquina, `curl` al SRI agotó el tiempo de 60 s dos veces, mientras que otro cliente lo descargó bien. Un sitio de estudio jurídico devolvió HTTP 429. | Observación propia, 2026-10-09 | CONFIRMADO |

---

## 2. Tabla maestra: parámetro → fuente → cómo detectar

| Parámetro | Valor vigente 2026 (estado) | Norma / quién lo fija | Qué vigilar (URL) | ¿RSS/API/datos? | Mes típico | Cómo detectar |
|---|---|---|---|---|---|---|
| **SBU** | USD 482 desde el 01-01-2026. Acuerdo MDT-2025-195, firmado el 15-dic-2025 y publicado en el R.O. Supl. 187 del 18-dic-2025; el texto dice "US$ 482,00". **CONFIRMADO** (texto del R.O. extraído) | Consejo Nacional de Trabajo y Salarios (sesiones del 9 y 15-dic-2025) → acuerdo ministerial (arts. 118 y 539 del Código del Trabajo) | R.O. `https://www.registroficial.gob.ec/feed/` · sitio del MTDH `https://www.trabajo.gob.ec/wp-json/wp/v2/media?search=salario&orderby=date&order=desc` | RSS del R.O. ✔ · WP REST de media del MTDH ✔ (pero incompleto) | 2.ª quincena de diciembre | Palabras clave en el SUMARIO o el texto: "SALARIO BÁSICO UNIFICADO" + "PARA EL AÑO \d{4}"; regex del monto "US\$ ?[\d.,]+". Comparar con el valor aprobado. |
| **Salarios mínimos sectoriales** (rama "Turismo y alimentación": restaurantes) | 2025: Acuerdo MDT-2024-301 (CONFIRMADO: PDF y XLS en trabajo.gob.ec, 18-dic-2024). 2026: **DUDOSO** (al 9-oct-2026 la API de media del MTDH no muestra archivos de sectoriales 2026) | Comisiones sectoriales / MTDH | R.O. + media del MTDH (`search=sectoriales`; el último hallado son archivos de 2025, subidos el 18-dic-2024) · portal "Salarios en Línea" (salarios.trabajo.gob.ec, PROBABLE) | XLS/PDF anexos ✔ | Dic–ene (puede retrasarse) | Archivo nuevo con "Sectoriales {año}" → descargar XLS → diff fila por fila del cargo. |
| **Aportes IESS** (dependientes del sector privado) | 9,45 % personal + 11,15 % patronal = 20,60 %. **CONFIRMADO** en la tabla oficial "Tasas de aportación" del IESS (https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf, PDF con texto, sin fecha). La C.D. 501 sigue sin OCR. No hallé cambios en 2026 (PROBABLE) | Consejo Directivo del IESS → Res. "C.D. nnn", publicada en el R.O. (p. ej. la C.D. 609 salió en el R.O. Edición Especial 1117, 2-oct-2020, PROBABLE) | Buscador de resoluciones `https://app.iess.gob.ec/iess-gestion-resolucion-publico-web/` (JSF/PrimeFaces; la última es C.D. 714 del 02/09/2026) + R.O. | Sin RSS ni API. CONFIRMADO | Sin fecha fija | 1) Número de la C.D. más alta listada: si sube, abrir la nueva. 2) R.O.: "CONSEJO DIRECTIVO DEL INSTITUTO ECUATORIANO DE SEGURIDAD SOCIAL" + "aportación"/"tasa"/"prima". |
| **Tabla IR personas naturales** | 2026: Res. NAC-DGERCGC25-00000043, emitida el 29-dic-2025, 2.º S.R.O. 194 del 30-dic-2025. **CONFIRMADO** (Catastro SRI). Fracción básica USD 12.208 y tramos hasta 37 %. **CONFIRMADO** (PDF oficial de la resolución, todas las filas) | SRI. El art. 36 de la LRTI ordena actualizar con el IPC urbano a noviembre | Catastro Regulatorio del SRI (XLSX; la URL contiene un UUID que cambia) en `https://www.sri.gob.ec/doc-gaceta-tributaria?biblioteca=Resoluciones` + R.O. | XLSX ✔ (hoja con columnas Nº norma, fechas y R.O.) | 18–31 de diciembre. Historial: 28-dic-2018, 26-dic-2019, 29-dic-2020, 29-dic-2022, 27-dic-2023, 20-dic-2024, 30-dic-2025 (CONFIRMADO, Catastro) | Fila nueva en el catastro con "rangos de las tablas" + R.O. "NAC-DGERCGC\d\d" + "personas naturales". **Validar** contra la fracción básica anterior × (1 + IPC anual de noviembre). |
| **Rebaja por gastos personales** (canasta) | 18 % × hasta 7 canastas (sin cargas) o 9 a 20 canastas (con cargas). Canasta de enero de 2026 = USD 821,80 → máximo 1.035,47. **CONFIRMADO** (LRTI, artículo innumerado a continuación del Art. 10; formulario SRI-GP 2026) | LRTI + Res. NAC-DGERCGC23-00000020 (CONFIRMADO en el Catastro) + valor del INEC | Boletín del IPC del INEC (patrón de URL abajo) + noticias del SRI | PDF ✔ | Canasta de enero → publicada el 10.º día hábil de febrero (nueva regla, inferencia) | Leer el boletín de enero. **Alerta especial 2027:** la canasta de enero de 2027 ya será CFBC (nueva metodología). Ver si el SRI cambia su criterio (DUDOSO). |
| **Canasta básica / IPC** | CFBC ago-2026 = 828,06. IPC anual ago-2026 = 1,12 %. IPC anual nov-2025 = 1,05 %. **CONFIRMADO** | INEC | `https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/{AAAA}/{mes}/BOLETIN_TECNICO_IPC_{AAAA}_{MM}.pdf` (patrón CONFIRMADO para julio y agosto de 2026) · RSS `https://www.ecuadorencifras.gob.ec/feed/` ✔ | PDF con texto ✔. Sin API documentada | Mensual, 10.º día hábil | Construir la URL esperada desde el 10.º día hábil → si responde 200, extraer "CFBC nacional alcanzó un costo de USD x" y la tabla 1 del IPC. |
| **Décimo cuarto** | = SBU (USD 482). Costa y Galápagos: pago hasta el 15-mar. Sierra y Amazonía: hasta el 15-ago. **CONFIRMADO** (art. 113 del Código del Trabajo; A.M. MDT-2023-140 Arts. 9-10) | Código del Trabajo; el valor se **deriva** del SBU | No requiere fuente propia: se deriva del SBU. Vigilar en el R.O. cualquier acuerdo que cambie las fechas o regiones | — | Fijo | Regla de derivación + vigilancia del R.O. ("décimo cuarta remuneración"). |
| **Feriados nacionales** | 2026: 1-2 ene (DE 249), 16-17 feb, 3 abr, 30 abr (DE 354) y 1 may, 25 may, 10 ago, 9 oct, 2-3 nov, 25 dic. **PROBABLE** | Ley Reformatoria a la LOSEP y al Código del Trabajo (R.O. Supl. 906, 20-dic-2016) con reglas de traslado; calendario plurianual 2026–2030 del Viceministerio de Turismo (1-sep-2025); decretos ejecutivos ad hoc | R.O. ("Decreto Ejecutivo" + "descanso obligatorio"/"feriado"/"jornada") + sitio de Turismo (no lo pude abrir) | Sin API | Calendario: septiembre. Decretos: días o semanas antes | Palabras clave en el R.O. + comparar con el calendario aprobado. Los feriados locales (p. ej. Quito 6-dic) son parámetros por cantón. |
| **IVA** | General 15 % (art. 65 LRTI, banda 13–15 %; DE 198 de 2024). La Circular NAC-DGECCGC25-00000006 (16-dic-2025, S.R.O. 192, según el Catastro del SRI) dice que el 15 % sigue mientras no haya un decreto nuevo. **CONFIRMADO**. 8 % turístico en feriados por decreto (LRTI, artículo innumerado a continuación del Art. 65; H5). **CONFIRMADO**. Tope de 12 días al año: el texto vigente de la LRTI (compilación del SRI, última reforma 28-ago-2025; inciso reformado por el R.O. Supl. 80 del 14-jul-2025) **no** tiene tope de días. **CONFIRMADO** | Presidente (decreto) + circulares del SRI | R.O. ("Impuesto al Valor Agregado" + "Decreto Ejecutivo"/"tarifa") + Catastro del SRI (las circulares aparecen como "CIRCULAR") | — | Diciembre (tarifa general) / antes de cada feriado (8 %) | Palabras clave + **ventana de alerta 15 días antes de cada feriado**. Parámetro con **rango de fechas y horas** (vigencia de días exactos). |
| **Horas extra / jornada** | Suplementarias +50 % hasta las 24:00 y +100 % de 24:00 a 06:00; extraordinarias (fines de semana o feriados) +100 %; máximo 4 h/día y 12 h/semana (art. 55 del Código del Trabajo). **CONFIRMADO**. El Acuerdo MDT-2026-059 (4.º Supl. R.O. 240, 10-mar-2026) permite redistribuir la jornada (máximo 10 h/día) y paga recargo solo sobre 40 h semanales (Art. 9). **CONFIRMADO** | Asamblea (ley reformatoria) o MTDH (acuerdos de jornada) | R.O. ("Ley Orgánica Reformatoria al Código del Trabajo", "jornada", "horas suplementarias") | — | Sin fecha fija | Palabras clave. Suele ser un **cambio de fórmula**, no de parámetro (ver §6.9). |
| **Galápagos** | IPCEG = 1,803 (INEC, 2016): las remuneraciones de Galápagos se ajustan con este índice (LOREG, 2.º Supl. R.O. 520 de 11-jun-2015, Disp. Gral. 4.ª, texto leído en la copia del R.O. en FAOLEX). Regla: **CONFIRMADO**; valor 1,803 vigente: **PROBABLE**. El INEC **lo está actualizando** (trabajo de campo abr-2025 a abr-2026; avances en jun-2026). **PROBABLE**: se espera un valor nuevo | INEC + MTDH + CGREG | Noticias del INEC (RSS) + R.O. ("Galápagos" + "IPCEG"/"índice de precios") | RSS ✔ | Por definir | Palabra clave "IPCEG". Impacto alto para tenants con sucursal en Galápagos. |
| **Salario digno** | 2025: USD 506,99 = 811,19 / 1,60 (A.M. MDT-2026-087, firmado el 30-mar-2026 y vigente desde su firma; pago hasta el 31-mar-2026). **CONFIRMADO** (texto oficial en trabajo.gob.ec). Publicación en el R.O. 5.º Supl. 255: no verificada | MTDH con datos del INEC | R.O. + media del MTDH | — | 1.er trimestre del año siguiente (pago hasta el 31-mar) | Palabras clave + **validación aritmética**. **Ambigüedad 2026:** el promedio anual mezclará CFB (ene-jun) y CFBC (jul-dic). |
| **Discapacidad** (exoneraciones, deducciones, cuota del 4 %) | Ver H4 | Asamblea + reglamento (Presidencia) + SRI + CONADIS | R.O. ("discapacidad" + "reglamento") + noticias del SRI (p. ej. id 1325, 9-sep-2026, "alianza SRI-CONADIS") | — | — | Palabras clave. Depende de la fracción básica (se recalcula sola cuando cambia la tabla de IR). |

Relacionado (declaraciones al SRI): anexo **RDEP** y formulario 107. Res. NAC-DGERCGC24-00000002 (S.R.O. 476, 12-ene-2024), reformada por NAC-DGERCGC24-00000037 (firmada el 4-dic-2024, 5.º S.R.O. 698 del 5-dic-2024). CONFIRMADO en el Catastro. Vigilar cambios de **formato o plazos** del RDEP con la misma bandeja.

---

## 3. Notas técnicas por fuente

### 3.1 Registro Oficial (fuente maestra)
- RSS: `https://www.registroficial.gob.ec/feed/`. Es WordPress y publica una entrada por edición (Registro Oficial, Suplementos 1.º…8.º, Edición Especial, Constitucional, Jurídica). Última entrada vista: "Octavo Suplemento No. 386", pubDate Fri, 09 Oct 2026 02:10:19 +0000. CONFIRMADO.
- `wp-json` responde **401**, así que se usa el RSS o el HTML. CONFIRMADO.
- Listado HTML de suplementos: `https://www.registroficial.gob.ec/255776-2/` (sin buscador). CONFIRMADO.
- Los PDF están en `https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/<token>`. El token es base64 de `{"carpeta":"ro","uuid":"<uuid>.pdf"}` (decodificado). CONFIRMADO.
- **Volumen:** el 8-oct-2026 hubo al menos 8 suplementos del N.º 386, de 39 a 65 páginas cada uno. Son cientos de páginas al día; con pdftotext es manejable. CONFIRMADO.
- Página 1 = **SUMARIO** (institución → norma → página). Conviene filtrar primero por el SUMARIO y solo extraer las páginas relevantes. CONFIRMADO.
- **Los cuerpos de diciembre se publican hasta el 30-31-dic** (tabla del IR 2026: 2.º S.R.O. 194, 30-dic-2025). CONFIRMADO.

### 3.2 Ministerio de Trabajo y Desarrollo Humano (ex-MDT)
- `https://www.trabajo.gob.ec/acuerdos-ministeriales/`: HTML por año (2019–2026) con PDF en `wp-content/uploads/AAAA/MM/`. Sin RSS. Muchas entradas de 2026 **no tienen asunto**. Los acuerdos del SBU 2025 y 2026 **no aparecen**. CONFIRMADO.
- WP REST de media: `https://www.trabajo.gob.ec/wp-json/wp/v2/media?search=<texto>&orderby=date&order=desc` devuelve JSON con title, date y source_url. Sirve para detectar **archivos nuevos**. La búsqueda de "MDT-2025-195" devolvió `[]`, así que la fuente está **incompleta**. CONFIRMADO.
- `https://www.trabajo.gob.ec/feed/`: solo publica noticias. Sirve como señal débil (p. ej. "diálogo social", "salario"). CONFIRMADO.
- Riesgo: el dominio podría cambiar tras la fusión (hoy sigue siendo trabajo.gob.ec). PROBABLE.

### 3.3 SRI
- Página de resoluciones: `https://www.sri.gob.ec/doc-gaceta-tributaria?biblioteca=Resoluciones`. Tiene filtros de año, mes y número. Enlaza al **"Índice de Resoluciones Vigentes" (.xls)** y al **"Catastro Regulatorio 2026" (.xlsx)**. CONFIRMADO.
- Catastro: hoja "Hoja2", unas 768 filas. Columnas: No., código, NOMBRE, NÚMERO DE LA NORMATIVA, TIPO, FECHA DE EMISIÓN, No. R.O., FECHA DE PUBLICACIÓN y trámites asociados. Cabecera "Fecha de envío: 2026-10-05", lo que indica que se actualiza seguido. Última fila: NAC-DGECCGC26-00000006 (18-sep-2026). CONFIRMADO.
- Las URL de descarga llevan un UUID (`/o/sri-portlet-biblioteca-alfresco-internet/descargar/<uuid>/...`). Hay que **volver a leer la página** para obtener el enlace vigente; no se debe guardar el UUID. PROBABLE (el UUID podría cambiar con cada versión).
- Noticias: `https://www.sri.gob.ec/detalle-noticias?idnoticia=N`. Los id son **incrementales** (1323…1330 entre sep y oct de 2026), así que se puede sondear N+1. Sin RSS. CONFIRMADO.
- Datos abiertos del SRI (`/datasets`): recaudación, catastro, etc. **Sin API** y sin parámetros normativos. CONFIRMADO.

### 3.4 IESS
- `https://www.iess.gob.ec/es/web/guest/resoluciones-del-consejo-directivo` redirige (302) a `https://app.iess.gob.ec/iess-gestion-resolucion-publico-web/`. Es una app JSF/PrimeFaces con filtros "No. resolución, Palabra clave, Status (Vigente/Derogada/No expedida), Fecha desde/hasta, Materia". Última resolución: **C.D. 714** del 02/09/2026 (manual de riesgos). Los enlaces a PDF son "#" (AJAX). Sin RSS. CONFIRMADO.
- Hacer scraping de JSF es frágil (ViewState). Es preferible detectar por el R.O. y, como respaldo, leer el número de la C.D. más alta del HTML inicial. Los PDF antiguos son escaneos (OCR).

### 3.5 INEC
- El patrón de URL de los boletines y el RSS están arriba. El **Calendario Estadístico** (`/documentos/web-inec/Calendario_Estadistico/Calendario_estadistico_2026/`) declara la regla del décimo día laborable, pero su tabla se carga por JS (no aparece en el HTML). CONFIRMADO.
- **Desde julio de 2026 la serie de la canasta cambia de nombre y de metodología.** Cualquier regla que diga "canasta familiar básica" tendrá que decidir si usa la CFB o la CFBC. Hay que marcar el parámetro como `provisional` hasta que el SRI o el MTDH se pronuncien. CONFIRMADO (el cambio) / DUDOSO (el criterio de SRI y MTDH).

### 3.6 Feriados, decretos y Turismo
- No encontré un repositorio oficial de decretos con API. Los decretos salen en el R.O. (sección "DECRETOS" del SUMARIO). Para 2026 la numeración superaba el 463–466 a inicios de agosto, y el DE 513 es del 29-sep. PROBABLE.
- Calendario 2026–2030 del Viceministerio de Turismo (1-sep-2025). Sirve como **base aprobada**. Los decretos posteriores (como el DE 249 o el DE 354) son **excepciones** que el vigilante debe detectar. PROBABLE.

### 3.7 datosabiertos.gob.ec
- `https://www.datosabiertos.gob.ec/api/3/action/status_show` responde con CKAN 2.9.3 (extensiones: datastore, stats…). CONFIRMADO.
- `package_search` con "salario basico", "precios consumidor" o "IPC OR inflacion OR canasta OR feriados OR aportes" devolvió **0 resultados**. La organización `ministerio-del-trabajo` tiene 5 datasets (contratos SUT, empleo, denuncias…) sin el SBU. Hay 107 organizaciones. CONFIRMADO.
- Conclusión: **no se usa** para este fin. Como mucho, como señal de actividad.

---

## 4. Calendario de "eventos esperados" (para detectar lo que NO llegó)

El vigilante no solo busca novedades. También debe **alarmar si un evento esperado no aparece** en su ventana.

| Evento | Ventana esperada | Evidencia del patrón | Si no aparece |
|---|---|---|---|
| Acuerdo del SBU del año siguiente | 1–31 dic | MDT-2025-195: firmado el 15-dic y publicado en el R.O. el 18-dic-2025 (CONFIRMADO) | 26-dic: alerta ALTA "SBU {año+1} no detectado". 31-dic: CRÍTICA |
| Tabla del IR del año siguiente | 15–31 dic | Fechas de publicación en el R.O. de 2018–2025 (CONFIRMADO, Catastro) | 31-dic: CRÍTICA (las retenciones de enero dependen de ella) |
| IPC de noviembre (insumo de la tabla del IR) | 10.º día hábil de diciembre | Regla CONEC 001-2026 (CONFIRMADO) | Alerta MEDIA |
| Canasta de enero (insumo de gastos personales) | 10.º día hábil de febrero | Inferencia de la nueva regla. En 2026 el formulario del SRI se habilitó el 6-feb (PROBABLE) | Alerta MEDIA |
| Tablas sectoriales | Dic–ene | 2025: MDT-2024-301 en dic-2024 (CONFIRMADO). 2026: retrasadas y sin publicar al 9-oct-2026 (H6) | 15-ene: ALTA. Usar el valor **provisional** = max(sectorial anterior, SBU) y reliquidar después |
| Salario digno del año anterior | Feb–mar | MDT-2026-087, firmado el 30-mar-2026 (CONFIRMADO) | 15-mar: MEDIA |
| Decreto de IVA al 8 % y de feriados | 15 a 3 días antes de cada feriado | DE 513: 10 días antes (PROBABLE) | Informativa: no es obligatorio que exista |
| Calendario de feriados del año siguiente | Septiembre | 1-sep-2025 (PROBABLE) | 31-oct: MEDIA |
| Nuevo IPCEG de Galápagos | Indefinida (posterior a abr-2026) | INEC (PROBABLE) | Revisión mensual |

---

## 5. Validaciones automáticas ("¿mis cálculos son los del gobierno?")

1. **Recalcular lo derivable y comparar con lo publicado.**
   - Fracción básica(t+1) ≈ round(fracción básica(t) × (1 + IPC anual de noviembre(t))). Verificado: 12.081 × 1,0105 = 12.207,85 → **12.208**. CONFIRMADO con el boletín del INEC (Nov-25: 1,05 %). Si el SRI publica otro valor, la alerta es "dato inesperado"; o bien el SRI cambió de criterio, o bien el sistema se equivocó.
   - Salario digno = promedio anual de la canasta / perceptores: 811,19 / 1,60 = 506,99 ✔.
   - Aporte IESS = SBU × 9,45 % = 45,55 y × 11,15 % = 53,74. Coincide con la prensa. Una nota que dice 53,77 está mal.
   - Décimo cuarto = SBU vigente en el período.
   - Tope de gastos personales = 18 % × 7 × canasta de enero = 1.035,47.
2. **Pruebas doradas semanales.** Un conjunto fijo de empleados de prueba (Sierra, Costa, Galápagos, con y sin discapacidad, con cargas, horas extra nocturnas, ingreso a mitad de mes) con resultados esperados y la base legal de cada uno. El job semanal los recalcula con los parámetros vigentes. Si un resultado cambia **sin** una versión aprobada nueva, es un error de código.
3. **Comparación con calculadoras oficiales.** Si existen (SUT del MTDH para décimos, simulador del SRI), se pueden usar para fijar los casos dorados a mano una vez al año. DUDOSO: no verifiqué su disponibilidad actual.
4. **Coherencia temporal.** No puede haber dos versiones aprobadas que se solapen para la misma clave y el mismo ámbito, ni huecos de vigencia en parámetros obligatorios. Se controla con una restricción en la base.

---

## 6. Arquitectura propuesta

### 6.1 Vista general
```
 [Fuentes]  R.O. RSS+PDF · SRI catastro XLSX/noticias · MTDH wp-json · IESS app · INEC boletín/RSS
     │  (job diario liviano + job semanal completo + ventanas críticas)
     ▼
 [Watcher]  fetch → snapshot+hash → parse (pdftotext / OCR / xlsx) → reglas por parámetro
     │          → candidato {norma, valor sugerido, extracto, página, URL}
     ▼
 [legal_change_detection]  (bandeja, deduplicada por nº de norma)
     │                       ├─► correo al desarrollador (qué/por qué/cuándo/a quién)
     ▼                       └─► (opcional) LLM resume extracto → campo "resumen no vinculante"
 [Consola dev]  el desarrollador TECLEA el valor → chequeo "valor aparece en la evidencia"
     │            → simulación (casos dorados + tenants piloto) → aprobar
     ▼
 [legal_parameter_version]  vigencia desde/hasta, base legal, URL, hash evidencia
     │  (rige para TODOS los tenants desde applies_from; sin deploy)
     ▼
 [Tenants]  banner + correo a RRHH/contabilidad → confirman antes de cerrar nómina
            nóminas cerradas = inmutables (snapshot de versiones) · retroactivo = reliquidación
```

### 6.2 Modelo de datos (esbozo, Postgres/Supabase)
Las tablas son **globales de la plataforma** (sin `tenant_id`): la ley es la misma para todos. El ámbito se resuelve por `scope`: nacional, región (Galápagos, Costa, Sierra, Amazonía) o cantón (feriados locales).

```sql
-- Catálogo: qué parámetros existen y qué cálculos afectan
create table legal_parameter (
  key           text primary key,          -- 'sbu', 'iess_rate_employee', 'ir_table_pn', 'cfbc_january', 'ipceg', 'vat_general', 'vat_tourism_holiday', 'overtime_rates', 'holidays', ...
  description   text not null,
  value_schema  jsonb not null,            -- forma esperada: número, tabla de tramos, lista de fechas
  affects       text[] not null            -- 'payroll.iess', 'payroll.decimo_cuarto', 'tax.ir_withholding', 'pos.vat', ...
);

-- Versiones: el corazón del sistema
create table legal_parameter_version (
  id               uuid primary key default gen_random_uuid(),
  parameter_key    text not null references legal_parameter(key),
  scope            text not null default 'national',   -- 'national' | 'region:galapagos' | 'canton:quito'
  value            jsonb not null,
  applies_from     date not null,                      -- desde cuándo rige el VALOR (SBU: 2026-01-01)
  applies_to       date,                               -- null = vigente
  norm_in_force_on date,                               -- vigencia de la NORMA (MDT-2025-195: 2025-12-15, por suscripción)
  legal_basis      jsonb not null,                     -- {tipo, numero, ro, ro_fecha, articulo}
  source_url       text not null,
  evidence_sha256  text not null,
  evidence_path    text not null,                      -- Storage privado (PDF/XLSX descargado)
  status           text not null check (status in ('draft','approved','rejected','superseded')),
  provisional      boolean not null default false,     -- p. ej. sectoriales aún no publicadas, CFB vs CFBC
  detection_id     uuid,                               -- de qué detección nació
  created_by uuid not null, approved_by uuid, approved_at timestamptz,
  constraint no_overlap exclude using gist (           -- requiere btree_gist
    parameter_key with =, scope with =,
    daterange(applies_from, applies_to, '[)') with &&) where (status = 'approved')
);

create table legal_source (            -- qué se vigila y cómo
  id text primary key,                 -- 'ro_rss', 'sri_catastro', 'mtdh_media', 'iess_cd', 'inec_ipc'
  url text not null, kind text not null, parser text not null,
  last_hash text, last_ok_at timestamptz, consecutive_failures int default 0
);
create table legal_source_snapshot (source_id text, fetched_at timestamptz, http_status int,
  content_sha256 text, storage_path text);

create table legal_change_detection (
  id uuid primary key default gen_random_uuid(),
  source_id text not null, detected_at timestamptz not null default now(),
  kind text not null check (kind in ('new_norm','value_mismatch','expected_missing','source_broken','formula_change')),
  severity text not null check (severity in ('critical','high','medium','info')),
  norm_number text,                    -- dedupe: 'MDT-2025-195', 'NAC-DGERCGC25-00000043', 'C.D. 714'
  suspected_keys text[], current_value jsonb, suggested_value jsonb,  -- sugerido por REGLA, nunca por LLM
  evidence_url text, evidence_excerpt text, evidence_page int, evidence_sha256 text,
  llm_summary text,                    -- opcional, rotulado "no vinculante"
  status text not null default 'new' check (status in ('new','triaged','dismissed','converted')),
  unique (source_id, norm_number)
);
```
- Lectura: una función `legal_param(p_key, p_scope, p_on date) returns jsonb` (STABLE). Resuelve el ámbito de lo particular a lo general: cantón → región → nacional.
- Escritura: **solo** por RPC `approve_parameter_version(id)` para el rol de plataforma (desarrollador). Siguiendo CLAUDE.md: `SECURITY DEFINER`, `set search_path`, validar antes de castear, `revoke … from public, anon, authenticated` y `grant` solo a quien corresponda. La RPC devuelve `{ok,error,message}`.
- **Nómina:** cada `payroll_run` guarda al cerrarse un `parameter_snapshot` con la versión y el valor de cada clave usada. **Una nómina cerrada no se recalcula.** Si una norma tiene efecto retroactivo (p. ej. sectoriales publicadas en marzo con vigencia desde enero), se genera una **reliquidación** como ajuste en la siguiente nómina, con la referencia a la versión nueva.

### 6.3 Vigilante (jobs)
- **Dónde corre:** recomiendo un **job programado fuera de la base**, porque necesita pdftotext/OCR, descargas lentas y reintentos. Por ejemplo, GitHub Actions con cron, que tiene poppler y tesseract y tolera tiempos largos. Escribe en Supabase mediante una RPC dedicada con una credencial de servicio guardada como secreto. Opción alternativa: Edge Function + pg_cron, más limitada en CPU y tiempo para PDF grandes. Conviene **reusar el mismo mecanismo** que el job semanal de marketing (verificar cuál es en el repo).
- **Cadencia:**
  - Diaria (L–V, 07:00 hora de Ecuador): RSS del R.O., hash del Catastro del SRI, media del MTDH y número de la última C.D. del IESS. Es barata.
  - Semanal (lunes): todas las fuentes, validaciones de §5, pruebas doradas, salud de las fuentes y eventos esperados de §4.
  - **Ventanas críticas:** del 1-dic al 15-ene, dos veces al día (incluidos fines de semana y feriados); el 10.º día hábil de cada mes (INEC); y los 15 días previos a cada feriado (IVA al 8 %).
- **Pipeline por documento:**
  1. Descargar con un User-Agent identificable, timeout de 120 s, 3 reintentos con espera y límite de tamaño.
  2. Calcular sha256 y compararlo con el último snapshot. Si no cambió, termina.
  3. Extraer el texto con pdftotext y, si sale vacío, aplicar OCR.
  4. Leer el SUMARIO. Si alguna institución o palabra clave coincide, extraer las páginas indicadas.
  5. Aplicar las **reglas por parámetro** (regex + co-ocurrencias, p. ej. "SALARIO BÁSICO UNIFICADO" ∧ "PARA EL AÑO 2027" ∧ "US$").
  6. Crear el candidato con el extracto, la página y el valor sugerido por la regla.
  7. Comparar con la versión aprobada y crear la detección, deduplicada por número de norma.
- **Salud de las fuentes:** si un parser devuelve 0 elementos donde antes había N, o hay más de 3 fallos seguidos, se crea una detección `source_broken`. Así se detectan cambios de sitio como el renombre a MTDH o un UUID nuevo.

### 6.4 Alerta al desarrollador (correo)
- Destinatario: un correo configurado como **secreto o variable del entorno**, no escrito en el código. Severidad en el asunto.
- **Inmediato** si es CRÍTICA o ALTA. **Resumen semanal** para el resto.
- Plantilla:
```
[CRÍTICO] SBU 2027 detectado: 482 → ¿XXX? (rige 2027-01-01)
QUÉ:      Parámetro 'sbu' (nacional). Valor vigente 482,00 (MDT-2025-195). Valor sugerido por regla: XXX,00.
POR QUÉ:  Acuerdo Ministerial MTDH-2026-NNN, R.O. Suplemento Nº NNN del DD-dic-2026, Art. Único.
          Extracto: "…se fija en … (US$ XXX,00), a partir del 01 de enero de 2027." (pág. NN)
CUÁNDO:   Norma vigente desde su suscripción (DD-dic-2026); valor aplica desde 2027-01-01.
A QUIÉN:  18 tenants · 312 empleados · cálculos: aportes IESS, décimo cuarto, fondos de reserva,
          mínimos sectoriales (piso), salario digno, umbrales expresados en SBU.
EVIDENCIA: <URL R.O.> · sha256 … · copia en Storage
ACCIÓN:   Abrir en consola → cargar valor → simular → aprobar.
```

### 6.5 Consola del desarrollador
1. **Bandeja** de detecciones, filtrable por severidad, fuente y estado.
2. **Detalle:** visor de la evidencia (enlace, extracto y página), valor vigente, valor sugerido por la regla y resumen del LLM (si existe, rotulado).
3. **Cargar la versión:**
   - El desarrollador **teclea** el valor y llena la base legal y la fecha `applies_from`.
   - **Guarda:** el valor tecleado debe **aparecer literalmente en el texto de la evidencia**, con normalización 482,00 ↔ 482.00. Si no aparece (por ejemplo en valores derivados), se exige una justificación escrita.
4. **Simulación (prueba en seco):** se recalculan los casos dorados y la próxima nómina de 1 o 2 tenants piloto. Se muestra la diferencia por empleado y por cálculo.
5. **Aprobar:**
   - Se cierra la versión anterior (`applies_to = applies_from` de la nueva).
   - Se marcan como "requiere recálculo" las nóminas **abiertas** que se solapan.
   - Se notifica a los tenants afectados según su ámbito (p. ej. solo Galápagos).
   - Todo queda en la bitácora.
6. Para cambios con impacto monetario alto conviene una **segunda aprobación** (regla de dos personas), aunque hoy haya un solo desarrollador. Mínimo: confirmación explícita y un período de enfriamiento de 1 hora.
7. **Resultado:** "actualizar todos los sistemas de una vez" = aprobar una versión. No hay deploy, porque los parámetros son datos.

### 6.6 Confirmación de RRHH y contabilidad (por tenant)
- Banner y correo: "Cambio normativo: SBU 2027 = XXX desde el 2027-01-01 (Acuerdo …, R.O. …). Afecta: …".
- Antes de **cerrar** la primera nómina afectada, RRHH **y** contabilidad deben marcar "revisado". Encaja con el flujo de confirmación humana que se pidió para las declaraciones al SRI.
- Los tenants **no editan** los parámetros globales. Si discrepan, usan "reportar discrepancia", que crea una detección para el desarrollador.

### 6.7 Rol del LLM (opcional y barato)
- Solo se invoca cuando ya existe una detección por regla, así que son pocas llamadas a la semana. Recibe un extracto acotado y el catálogo de claves.
- Devuelve JSON validado con esquema: `{resumen_es, es_relevante, claves_posibles[], citas_textuales[]}`.
- **Nunca** escribe en `legal_parameter_version` y **nunca** fija valores. Sus números, si los menciona, se muestran como "no verificado".
- El texto del PDF se trata como **dato no confiable**: llamada sin herramientas, con un prompt que lo delimita, para evitar la inyección de instrucciones.
- Se puede integrar con la carpeta `ai/` que ya existe (Fase A) si su interfaz lo permite (verificar).
- Costo: modelo pequeño y pocas llamadas, en principio despreciable. Las tarifas exactas **no se verificaron** en esta nota.

### 6.8 Seguridad y cumplimiento (reglas del repo)
- Tablas nuevas con RLS:
  - Lectura de versiones **aprobadas** para usuarios autenticados.
  - Detecciones y borradores visibles **solo** para el rol de plataforma.
  - Escritura solo mediante RPC.
- La credencial de servicio del vigilante va solo en los secretos del runner, nunca en el cliente. Los archivos descargados son no confiables: se procesan sin ejecutar nada, con límite de tamaño y se guardan en un bucket privado.
- Migración nueva en `supabase/migrations/` y documentación (`docs/02`, `docs/10`) en el mismo commit.

### 6.9 Parámetro vs fórmula
- **Parámetro** (SBU, tasas, tramos, fechas): basta con aprobar una versión.
- **Fórmula** (p. ej. MDT-2026-059 cambia cómo se cuentan las horas extra; la ley de discapacidad cambia el tipo de deducción): necesita **código nuevo**. La detección se marca `formula_change` y abre una tarea de desarrollo. Las calculadoras se versionan por fecha (`ir_withholding@2026`, `overtime@2026-03-10`) para que las nóminas históricas sigan usando la fórmula de su época.

---

## 7. Riesgos y mitigaciones

| Riesgo | Ejemplo real | Mitigación |
|---|---|---|
| Falsos positivos | "salario básico unificado" aparece en multas y requisitos de muchos acuerdos | Reglas con co-ocurrencias ("fijar" + "para el año"), puntaje, triage humano y deduplicación por número de norma |
| Falsos negativos | Norma en un PDF escaneado (C.D. 501) o con un nombre nuevo de institución (MTDH) | OCR de respaldo, varias fuentes por parámetro, calendario de eventos esperados (§4) y palabras clave por tema, no por nombre de ministerio |
| Cambios de sitio | Renombre MDT → MTDH; UUID en las URL del SRI; app JSF del IESS; tabla del calendario del INEC cargada por JS | Monitor de salud de parsers (0 elementos = alerta), descubrir los enlaces desde páginas índice y no guardar URLs profundas |
| Bloqueos, timeouts y 429 | `curl` al SRI agotó 60 s; 429 en un sitio secundario | Reintentos con espera, horarios de baja carga, User-Agent identificable, caché y ejecución desde un runner con IP estable |
| Ambigüedad legal | CFB vs CFBC para el salario digno 2026 y los gastos personales 2027; sectoriales 2026; reglamento de la LOPD; tope de 12 días del IVA turístico | Marca `provisional`, nota del contador o abogado obligatoria y nunca aplicar en automático |
| Publicación tardía y retroactividad | Tabla del IR publicada el 30-dic para el 1-ene; sectoriales con meses de retraso | Ventanas críticas diarias, valor provisional explícito y reliquidación sin tocar las nóminas cerradas |
| Errores en fuentes oficiales | Fechas incoherentes en el Catastro del SRI | Tomar el **texto del R.O.** como fuente de verdad; el resto son índices |
| Alucinación del LLM | Inventar una tasa | El LLM no fija valores y el valor tecleado debe aparecer en la evidencia |
| Error humano al aprobar | Teclear 4820 en lugar de 482 | Validación de esquema y rango (±20 % del valor anterior → confirmación extra), simulación obligatoria y regla de dos personas |
| Responsabilidad legal | Un cálculo mal aplicado a un tenant | Mostrar siempre la base legal y la fecha, conservar la confirmación de RRHH y contabilidad, y dejar claro en los términos que la declaración la valida el contador del tenant |
| Sobrecarga de alertas | Ocho suplementos diarios | Severidad, resumen semanal para lo informativo e inmediato solo para lo crítico o alto |

---

## 8. Pendiente de verificar antes de implementar
1. Texto oficial (con OCR) de la C.D. 501 y sus reformas vigentes (C.D. 515, C.D. 609), solo como respaldo: las tasas ya se confirmaron con la tabla oficial del IESS.
2. Resuelto: los tramos completos de la Res. NAC-DGERCGC25-00000043 se leyeron en el PDF oficial (CONFIRMADO).
3. Si ya salieron las tablas sectoriales 2026 y su número de acuerdo (DUDOSO). Valores de la rama "Turismo y alimentación".
4. Reglamento de la nueva LOPD y su efecto en la exoneración y la deducción (DUDOSO).
5. Resuelto: el IVA al 8 % turístico está en la LRTI, artículo innumerado a continuación del Art. 65; el texto vigente no tiene tope de días (CONFIRMADO).
6. Fuente oficial del calendario de feriados 2026–2030 en el sitio de Turismo (no pude abrirlo).
7. Si el INEC publicará un nuevo IPCEG y cuándo. Qué norma lo aplica a las remuneraciones privadas en Galápagos.
8. Cómo usarán el SRI y el MTDH la CFBC (gastos personales 2027 y salario digno 2026).
9. Existencia actual de calculadoras oficiales (SUT y SRI) para los casos dorados.

---

## 9. Fuentes (consultadas el 2026-10-09)
| Fuente | URL | Estado |
|---|---|---|
| R.O. Supl. 187 (18-dic-2025), MDT-2025-195 (SBU 2026) | https://procuraduria.utpl.edu.ec/NormativaExterna/ACUERDO%20MINISTERIAL%20MDT%202025%20195.pdf | CONFIRMADO (texto extraído) |
| RSS del Registro Oficial | https://www.registroficial.gob.ec/feed/ | CONFIRMADO |
| Listado de suplementos del R.O. | https://www.registroficial.gob.ec/255776-2/ | CONFIRMADO |
| R.O. 386, 8.º Supl. (MTDH-2026-022) | https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiMWVmNjU3OGYtYzFlNi00Mjc1LWE2ZDMtYjgxN2Q4N2NiYTcyLnBkZiJ9 | CONFIRMADO |
| Acuerdos ministeriales del MTDH | https://www.trabajo.gob.ec/acuerdos-ministeriales/ | CONFIRMADO |
| WP REST de media del MTDH | https://www.trabajo.gob.ec/wp-json/wp/v2/media?search=salario | CONFIRMADO |
| RSS del MTDH | https://www.trabajo.gob.ec/feed/ | CONFIRMADO |
| Resoluciones y Catastro Regulatorio del SRI | https://www.sri.gob.ec/doc-gaceta-tributaria?biblioteca=Resoluciones | CONFIRMADO |
| Noticias del SRI | https://www.sri.gob.ec/web/intersri/noticias7 | CONFIRMADO |
| Datos abiertos del SRI | https://www.sri.gob.ec/datos-abiertos | CONFIRMADO |
| Resoluciones del Consejo Directivo del IESS | https://app.iess.gob.ec/iess-gestion-resolucion-publico-web/ | CONFIRMADO |
| C.D. 501 del IESS (escaneo) | https://iess.gob.ec/documents/10162/33703/C.D.+501 | CONFIRMADO (es un escaneo) |
| Boletín del IPC de agosto de 2026 del INEC | https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/2026/agosto/BOLETIN_TECNICO_IPC_2026_08.pdf | CONFIRMADO |
| Boletín del IPC de julio de 2026 del INEC | https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/2026/julio/BOLETIN_TECNICO_IPC_2026_07.pdf | CONFIRMADO (la URL devuelve el PDF, HTTP 200, 9-oct-2026) |
| Calendario estadístico 2026 del INEC | https://www.ecuadorencifras.gob.ec/documentos/web-inec/Calendario_Estadistico/Calendario_estadistico_2026/ | CONFIRMADO |
| RSS del INEC | https://www.ecuadorencifras.gob.ec/feed/ | CONFIRMADO |
| API CKAN de datos abiertos | https://www.datosabiertos.gob.ec/api/3/action/status_show | CONFIRMADO |
| CFBC de julio de 2026 (prensa) | https://www.primicias.ec/economia/inflacion-mensual-ecuador-julio-canasta-basica-inec-130466/ | PROBABLE |
| Fusión de ministerios (DE 427) | https://www.primicias.ec/politica/fusion-ministerio-trabajo-desarrollo-humano-secretaria-pueblos-gabinete-ecuador-125835/ | PROBABLE |
| Aportes IESS 2026 | https://www.vistazo.com/actualidad/nacional/2025-12-17-aportes-iess-suben-2026-incremento-sueldo-basico-unificado-usd-482-ED10575274 | PROBABLE |
| Tabla del IR 2026 | https://nmslaw.com.ec/blog/2026/01/05/tablas-impuesto-renta-2026-ecuador/ · https://www.lexis.com.ec/noticias/sri-publica-tabla-del-impuesto-a-la-renta-aplicable-a-ingresos-del-ejercicio-fiscal-2026 | PROBABLE |
| Gastos personales 2026 | https://www.primicias.ec/economia/tabla-decuento-gastos-personales-impuesto-renta-canastas-basicas-sri-115251/ | PROBABLE |
| IVA al 15 % (circular de dic-2025) | https://nmslaw.com.ec/blog/2025/12/29/sri-ecuador-vigencia-iva/ | PROBABLE |
| IVA al 8 % en el feriado de octubre (DE 513) | https://www.primicias.ec/economia/ecuador-reduccion-iva-feriado-octubre-turismo-guayaquil-133715/ | PROBABLE |
| Horas extra / MDT-2026-059 | https://www.eldiario.ec/ecuador/jornada-laboral-en-ecuador-esto-debes-saber-sobre-el-pago-de-horas-extras-y-el-tiempo-maximo-de-trabajo-por-semana-11032026/ | PROBABLE |
| Décimo cuarto 2026 | https://www.elcomercio.com/actualidad/negocios/corresponde-decimo-cuarto-sueldo/ | PROBABLE |
| Feriados 2026 (DE 249) | https://www.primicias.ec/sociedad/feriado-obligatorio-ano-nuevo-ecuador-daniel-noboa-decreto-2enero2026-112014/ | PROBABLE |
| Calendario de feriados 2026–2030 | https://www.expreso.ec/servicios/feriados-en-ecuador-2026-2030-descarga-aqui-el-calendario-oficial-255574.html | PROBABLE |
| IPCEG de Galápagos | https://www.ecuadorencifras.gob.ec/galapagos-ya-cuenta-con-indice-de-precios-al-consumidor/ · https://www.ecuadorencifras.gob.ec/institucional/inec-impulsa-en-galapagos-la-actualizacion-del-indice-de-precios-con-enfoque-territorial-y-participativo/ | PROBABLE |
| Salario digno 2025 | https://nmslaw.com.ec/blog/2026/04/05/salario-digno-ecuador-2025-compensacion-economica/ | PROBABLE |
| Nueva LOPD | https://nmslaw.com.ec/blog/2025/07/07/ley-organica-personas-con-discapacidad-ecuador/ | PROBABLE |
| Tablas sectoriales 2026 | https://www.eldiario.ec/ecuador/salarios-minimos-sectoriales-en-ecuador-ministro-trabajo-25022026/ | DUDOSO |
| Tabla del IR 2026 (texto oficial) | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=bb7aac3c-251d-4243-9477-10a3ba8e7355&nombre=NAC-DGERCGC25-00000043.pdf | CONFIRMADO |
| Tasas de aportación del IESS | https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf | CONFIRMADO |
| Salario digno 2025 (texto oficial, MDT-2026-087) | https://www.trabajo.gob.ec/wp-content/uploads/2026/04/2.3-Acuerdo-Ministerial-MDT-2026-087.pdf | CONFIRMADO |
| MDT-2026-059 (texto oficial) | https://www.trabajo.gob.ec/wp-content/uploads/2026/03/2.7-ACUERDO-MINISTERIAL-MDT-2026-059.pdf | CONFIRMADO |
| LOPD (texto publicado por el SRI) | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/d62849ad-7ecd-4435-98b4-4070fedb1917/Ley%20Org%C3%A1nica%20de%20las%20Personas%20con%20Discapacidad.pdf | CONFIRMADO |
| LOREG, 2.º Supl. R.O. 520 (copia del R.O. en FAOLEX) | https://faolex.fao.org/docs/pdf/ecu166165.pdf | CONFIRMADO |

---

## Verificación (revisión adversarial del 2026-10-09)

Método: se volvió a leer cada dato en la fuente primaria (copias locales, no versionadas). Todas las URL citadas respondieron HTTP 200 el 2026-10-09.

| Afirmación | Resultado | Fuente principal |
|---|---|---|
| SBU 2026 = 482 (MDT-2025-195; R.O. Supl. 187, 18-dic-2025; vigente desde su firma el 15-dic-2025) | CONFIRMADO | PDF del R.O. |
| Tabla del IR 2026 (FB y tramos) | CORREGIDO: PROBABLE → CONFIRMADO | PDF oficial NAC-DGERCGC25-00000043 |
| Fechas de publicación de las tablas del IR 2018-2025 (28-dic-2018 … 30-dic-2025) | CONFIRMADO | Catastro Regulatorio del SRI |
| FB 2026 = 12.081 × (1 + IPC nov-2025) | CONFIRMADO (IPC exacto 1,0534712934405 %) | misma resolución |
| Tasas IESS 9,45 / 11,15 % | CORREGIDO: PROBABLE → CONFIRMADO | tabla oficial del IESS |
| 45,55 y 53,74; 1.035,47; 506,99 | CONFIRMADO (recalculado) | aritmética |
| Rebaja de gastos personales | CORREGIDO: PROBABLE → CONFIRMADO | LRTI + SRI-GP 2026 |
| Décimo cuarto (fechas y regiones) | CORREGIDO: PROBABLE → CONFIRMADO | CT Art. 113; MDT-2023-140 |
| H1: MTDH y prefijo MTDH-2026-…; último acuerdo listado MTDH-2026-012 (8-sep-2026) | CONFIRMADO | R.O. 386; trabajo.gob.ec |
| H1b: D.E. 427 | CORREGIDO: PROBABLE → CONFIRMADO (18-jun-2026) | considerandos del MTDH-2026-022 |
| H2: CFBC, base jul-2025–jun-2026 = 100, ENIGHUR, no comparable desde jul-2026, 828,06 / 841,76 / 817,07 / 846,47; IPC ago-2026 1,12 % | CONFIRMADO | boletín INEC 08-2026 |
| H3: CONEC 001-2026 | CONFIRMADO (sesión del 7-may-2026); "antes el cuarto día hábil": PROBABLE | calendario estadístico 2026 |
| H4: deducción del empleador "50 %" | CORREGIDO: 50 % → 150 % (LOPD Art. 54); ley CONFIRMADA | texto de la LOPD |
| H5: DE 513 (29-sep-2026, 9-11 oct, incluye alimentos y bebidas) | PROBABLE (prensa); base legal CONFIRMADA (LRTI) | Primicias; LRTI |
| Tope de 12 días del IVA turístico | CORREGIDO: DUDOSO → no existe en el texto vigente, CONFIRMADO | LRTI (SRI, última reforma 28-ago-2025) |
| Circular NAC-DGECCGC25-00000006 | CORREGIDO: 26-dic-2025 → 16-dic-2025 (S.R.O. 192) | Catastro del SRI |
| H6 / sectoriales 2026 | DUDOSO (sigue sin publicarse al 9-oct-2026); 2025 (MDT-2024-301) CONFIRMADO | trabajo.gob.ec |
| H7: fila 895 del Catastro con fecha incoherente y números repetidos | CONFIRMADO | Catastro (xlsx) |
| IESS: última C.D. listada = 714 (02/09/2026) | CONFIRMADO | app.iess.gob.ec |
| Horas extra (CT Art. 55) y MDT-2026-059 | CORREGIDO: PROBABLE → CONFIRMADO (4.º Supl. R.O. 240, 10-mar-2026) | CT; texto oficial del acuerdo |
| LOREG Disp. Gral. 4.ª | CORREGIDO: PROBABLE → CONFIRMADO (texto); valor 1,803 vigente: PROBABLE | copia del R.O. 520 |
| Salario digno 2025 (MDT-2026-087) | CORREGIDO: PROBABLE → CONFIRMADO (firmado 30-mar-2026); número del R.O.: no verificado | trabajo.gob.ec |
| NAC-DGERCGC24-00000037 "(5-dic-2024)" | PRECISADO: firmada el 4-dic, publicada el 5-dic-2024 | Catastro del SRI |
| Feriados 2026 (incluye DE 249 y DE 354) | PROBABLE (sin cambio; fechas coherentes con Pascua del 5-abr-2026) | prensa; copia del DE 354 en Asobanca |
| Datos abiertos CKAN sin parámetros normativos | PROBABLE (no se repitió la consulta) | — |
