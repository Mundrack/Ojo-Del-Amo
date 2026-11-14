# Datos del negocio · checklist para llenar · El Ojo del Amo

Marca con una X lo que ya está y escribe el valor al lado. Lo que sea confidencial (claves, números de cuenta) NO lo escribas aquí: cárgalo directo en el panel y marca solo «cargado». Cuando termines me avisas y reviso que todo esté en su sitio.

## 1 · Negocio (Configuración → Negocio)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Razón social | Facturas, política de privacidad, pie de página | Configuración → Negocio | [ ] | |
| RUC | Facturación electrónica y política | Configuración → Negocio | [x] cargado (me dijiste hoy) | |
| Nombre comercial | Web y panel | Configuración → Negocio | [ ] | |
| Dirección exacta del local | Facturas, mapa, tarifa de envío | Configuración → Negocio | [ ] | |
| Pin o coordenadas del local | Tarifa de envío por distancia y mapa | Configuración → Negocio (mapa) | [ ] | |
| Teléfono y WhatsApp del negocio | Web, envíos asistidos | Configuración → Negocio | [ ] | |
| Correo de privacidad (responsable de datos) | Política LOPDP, derechos de los clientes | Configuración → Negocio | [ ] | |
| Año de inicio de actividades | Pie de página y documentos | Configuración → Negocio | [ ] | |
| Horarios de atención y feriados | Web, pedidos, IA semanal | Configuración → Negocio | [ ] | |
| Zona de cobertura y radio de entrega | Mapa de sectores y envíos | Configuración → Negocio | [ ] | |

## 2 · Pagos (Configuración → Pagos)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Banco, tipo de cuenta y titular | Transferencias de los clientes | Configuración → Pagos | [ ] cargar en el panel | |
| Número de cuenta | Transferencias | Configuración → Pagos | [ ] cargar en el panel, no aquí | |
| Mostrar el número de identificación del titular | Decisión DR11 | Configuración → Pagos | [ ] | sí / no |
| Formas de pago aceptadas | Checkout | Configuración → Pagos | [ ] | efectivo / transferencia / tarjeta |

## 3 · Marca y Google (para el SEO de docs/24)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Logo (SVG o PNG de 512 px o más) | Ficha de Google, icono, facturas | Me lo mandas y lo subo | [ ] | |
| Fotos reales del local y de los platos | Web y ficha de Google | Editor de platos y me mandas las del local | [ ] | |
| Enlace de Google Business Profile | Datos estructurados | Me lo mandas | [ ] | |
| Rango de precios (por ejemplo USD 5 a 12) | Datos estructurados | Me lo mandas | [ ] | |
| Redes oficiales (Instagram, Facebook, TikTok, YouTube) | Pie de página y fuentes de la IA | Configuración → Negocio e Integraciones | [ ] | |
| Acceso a Search Console (enviar el sitemap) | Que Google indexe | Lo haces tú con tu cuenta de Google | [ ] | |

## 4 · Sucursales y caja (Gerencia → Sucursales y Caja)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Nombre de la sucursal principal | Hoy dice «Matriz» | Gerencia → Sucursales | [ ] | |
| Nombre de la caja principal | Hoy dice «Caja principal» | Gerencia → Sucursales | [ ] | |
| Fondo inicial de caja (monto con el que abre cada turno) | Turnos de caja | Configuración → Caja | [ ] | |
| Umbral de alertas de caja | Hoy: 3 eventos en 7 días | Configuración → Caja | [x] por defecto | 3 / 7 |

## 5 · Personal (Gerencia → Personal)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Lista de empleados (nombre, correo, rol) | Cuentas con contraseña temporal | Gerencia → Personal | [ ] | |
| Segundo administrador (o acceso al SQL Editor) | Recuperar el acceso si pierdes la app de MFA | Gerencia → Personal | [ ] | |
| Ficha de cada empleado (cédula, cargo, sueldo, fecha de ingreso) | Nómina y declaraciones | RRHH → Personal (cuando enciendas RRHH) | [ ] después | |

## 6 · Carta e inventario

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Foto de la carta real | Revisar nombres y precios | Me la mandas | [ ] después (me dijiste) | |
| Recetas reales (ingredientes y cantidades por plato) | Stock, costo por plato, margen, compras sugeridas | Panel → Platos → Receta | [ ] después de lo legal | |
| Conteo físico inicial del inventario | Punto de partida del stock | Panel → Inventario | [ ] después | |
| Ingredientes con precio extra de las 7 hamburguesas | Personalización | Editor del plato | [ ] | |
| Modelos 3D (GLB, hasta 1,5 MB cada uno) de las 7 hamburguesas | Visor 3D | Editor del plato | [ ] | |

## 7 · Facturación electrónica SRI (Configuración → Facturación)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Firma electrónica (.p12) del RUC del restaurante y su clave | Firmar facturas | Configuración → Facturación (va a Vault, nunca al chat) | [ ] cargar en el panel | |
| Código de establecimiento (normalmente 001) | Numeración | Configuración → Facturación | [ ] | |
| Código del punto de emisión por caja (normalmente 001) | Numeración | Configuración → Facturación | [ ] | |
| Régimen tributario (RIMPE, general…) | Textos y cálculos de la factura | Lo responde el contador | [ ] | |
| Precios con IVA incluido y porcentaje | Cálculo del IVA | Lo responde el contador | [ ] | |
| Propina del 10 %: sí o no | Cálculo | Lo responde el contador | [ ] | |
| Ambiente de pruebas del SRI habilitado | Las 5 facturas de prueba | Lo haces tú en el portal del SRI | [ ] | |

## 8 · Integraciones (Configuración → Integraciones)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Clave de la IA (Anthropic) | Semana de contenido | Integraciones | [x] cargada y probada hoy | |
| Tope de gasto de la IA por semana y por mes | Que no se vaya de largo (tu pedido de hoy) | Integraciones (lo programo ahora) | [ ] | USD ___ / ___ |
| Correo de salida (proveedor, usuario, clave de aplicación, puerto) | Confirmaciones, avisos, facturas | Integraciones | [ ] | |
| Correo donde quieres recibir los avisos de la IA | Avisos de cada lunes | Integraciones | [ ] | |
| Clave de YouTube Data API | Fuentes oficiales | Integraciones | [ ] | |
| App de Meta verificada (Instagram de negocio) | Fuentes oficiales | Integraciones | [ ] | |
| TikTok (opcional) | Captura asistida | Marketing → Competencia | [ ] | |

## 9 · Marketing e IA

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Competidores (nombre y cuentas) | Fuentes oficiales y propuestas | Marketing → Competencia | [ ] | |
| Cuentas propias (Instagram, Facebook, TikTok, YouTube) | Perfil del negocio para la IA | Marketing → Perfil | [ ] | |
| Presupuesto mensual de marketing y de compras | Finanzas → Presupuesto | Finanzas | [ ] | |
| Tus 5 preguntas y 5 consultas reales | Casos de demostración del explorador | Me las mandas | [ ] | |

## 10 · Legal (lo revisas con tu abogado o con el prompt de GPT)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Política v1.1 aprobada (mapa, envíos, motorizados) | Encender mapa y envíos | Me la devuelves con cambios | [ ] | |
| Política v2 aprobada (clientes frecuentes, autoridades) | Encender clientes frecuentes | Me la devuelves con cambios | [ ] | |
| Términos v3 (facturación electrónica, 7 años) | Antes del SRI real | Me la devuelves con cambios | [ ] | |
| EIPD (evaluación de impacto) y EIPD de RRHH | Antes de encender RRHH | Me la devuelves con cambios | [ ] | |
| Respuestas a las 9 preguntas del LÉEME de la carpeta legal | Cerrar la revisión | Me las mandas | [ ] | |
| Formulario de consentimiento firmado en el local | Clientes frecuentes por cédula | Lo guardas en el local | [ ] | |

## 11 · Envíos (cuando enciendas el módulo)

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Motorizados de confianza (alias y teléfono) | Envíos asistidos | Configuración → Envíos | [ ] | |
| Tramos de la tarifa por distancia | Hoy: hasta 100 m USD 0, 300 m USD 1, 400 m USD 2 | Configuración → Envíos | [x] por defecto, confirma | |

## 12 · Cuentas y servicios

| Dato | Para qué sirve | Dónde va | Estado | Valor |
| --- | --- | --- | --- | --- |
| Facturación de GitHub arreglada | CI, respaldo nocturno, vigilante | github.com → Settings → Billing | [ ] | |
| Contraseña mínima de 10 en Supabase | Seguridad de las cuentas | Dashboard de Supabase → Authentication | [ ] | |
| Proyecto Supabase anterior eliminado (confirmar) | Rotar claves si no | Dashboard de Supabase | [ ] | |
| Cuál es el proyecto Supabase real y si lo transferimos | Entorno de pruebas aparte | Me lo dices | [ ] | |
| Llave privada del respaldo guardada en dos lugares | Abrir los respaldos | Gestor de contraseñas + USB | [ ] | |
