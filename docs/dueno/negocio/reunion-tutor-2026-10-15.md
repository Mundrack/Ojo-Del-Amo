# Para la reunión con el tutor · 15 de octubre de 2026

El Ojo del Amo · sistema web y panel administrativo de un restaurante de Quito, pensado para ofrecerse a otros restaurantes.

## 1 · Lo que ya existe, funcionando en producción

- Web pública: carta en 7 idiomas, pedidos (mesa, para llevar, domicilio con mapa, reservas con platos), pagos (efectivo, transferencia con comprobante, tarjeta en el local) y seguimiento.
- Panel: órdenes en vivo, inventario por receta sin sobreventa, gastos y finanzas, caja con turnos, facturación electrónica SRI, contabilidad automática, RRHH y nómina ecuatoriana, activos fijos, declaraciones, sucursales, roles y permisos, bitácora y automatizaciones.
- Inteligencia: marketing con IA (resumen semanal de la competencia, propuestas y guiones) con tope de gasto que hace cumplir la base; mapa de ventas por sectores; visor 3D del plato.
- Evidencia: 293 commits y 86 cambios revisados y publicados desde el 15-ago; 74 migraciones; unas 144.000 líneas de código; 865 pruebas unitarias, más de 2.000 verificaciones contra la base, 17 pruebas SQL y 119 de punta a punta; 40 documentos técnicos.

## 2 · Qué falta y cómo se organiza (fase 2: pulido, unas 78 sesiones; van 14)

| Nivel | Qué | Cuándo |
| --- | --- | --- |
| **Imprescindible para la defensa** | Celular y tableta cómodos (2.1, 2.2); facturación en Gerencia con cancelar y corregir pedidos (bloque 3); pedido guiado en pasos (núcleo del bloque 6); documentación y manual (8.4 y D1) | Semanas 1 a 5 |
| **Deseable** | Reservas grandes con anticipo (bloque 4); personalización desde la receta y visor 3D 2 (bloque 5); traducción completa del panel (8.1) | Semanas 4 a 6 |
| **Listo para encender cuando llegue lo externo** | Tarjeta en línea (PayPhone: claves del dueño), SRI real (firma y contador), política v2 (abogado), imágenes y video con IA (cuenta de Google) | Cuando cada tercero responda |
| **Trabajo futuro (fuera de la tesis)** | Venderlo a otros restaurantes (multi-negocio y panel central), video con IA, modelos 3D de toda la carta | Después |

- **Semana 6:** código congelado.
- **Semanas 7 y 8:** uso real en El Ojo del Amo para medir, documentación final y preparación de la defensa.
- **El riesgo no es el código:** son los terceros (contador, abogado, PayPhone, firma electrónica). Por eso cada uno de esos módulos ya existe, con su interruptor, y se enciende cuando llegue lo que falta.

## 3 · Lo que lo distingue

| # | Diferencia | Por qué importa | Evidencia |
| --- | --- | --- | --- |
| 1 | **Todo conectado en un solo sistema**: web propia de pedidos, panel, inventario, caja, SRI, contabilidad, RRHH, marketing y mapa | En Ecuador se combinan 3 o 4 programas: el sistema de restaurante (Restaurant.pe, Fudo), el contable (Contífico) y las apps de delivery | Investigación de precios del 15-oct |
| 2 | **Pedidos propios sin comisión** | Las apps cobran 23–30 % por pedido; con la web propia, el envío por distancia y el WhatsApp al motorizado, el restaurante se queda con el margen | Flujo probado en producción el 15-oct |
| 3 | **La seguridad vive en la base de datos**, no en la pantalla | Precios, stock, pagos y permisos se deciden en el servidor: no se pueden manipular desde el navegador | 20 pedidos simultáneos contra 10 unidades: 10 aceptados, stock nunca negativo |
| 4 | **Cumplimiento legal ecuatoriano desde el diseño** | LOPDP (consentimiento versionado, evaluación de impacto, borrado automático, derechos del titular); SRI 2026 (envío inmediato, consumidor final hasta 50 USD); un vigilante que detecta cambios de IVA y salario básico | Documentos 22, 30 y 31; vigilante normativo |
| 5 | **Visor 3D del plato** con personalización por ingredientes y alérgenos | Ningún competidor revisado lo ofrece | Oveja Negra en 3D en producción |
| 6 | **IA con costo controlado** | El tope semanal y mensual lo hace cumplir la base, con reserva y candado: dos corridas a la vez no lo pasan | Pruebas del candado con dos sesiones |
| 7 | **Privacidad en la analítica** | El mapa nunca muestra personas, y un sector con menos de 3 pedidos no da cifras | Regla k en la base |
| 8 | **Controles para lo delicado** | Cambiar el IVA, el régimen o una tarea automática pide contraseña, código de la app y motivo, y queda en la bitácora | Automatizaciones (fila 2.5) |
| 9 | **Calidad verificable y reproducible** | Pruebas automáticas, revisiones adversarias, respaldo nocturno cifrado y la revisión completa con un solo comando (`npm run ci:local`) | Más de 3.000 comprobaciones automáticas |
| 10 | **Pensado para Quito**: USD e IVA 15 %, cédula y RUC validados, datáfono, transferencias con comprobante y 7 idiomas gratis | Hecho para cómo se trabaja aquí | — |

## 4 · Mensaje para el tutor

El sistema está completo y en producción. La fase 2 pule lo que el dueño pidió al probarlo, con un plan priorizado y un corte claro. Lo que depende de terceros ya está construido para encenderse sin tocar el código.
