# 31 · Evaluación de impacto (EIPD) breve: perfilamiento y geolocalización

> **Borrador (H14, 2026-10-11).** Lo escribió el desarrollador para que el
> dueño y la persona experta en LOPDP lo revisen antes de encender el mapa
> (H15b), los envíos (H17) y los clientes frecuentes (H18). Nada de lo que
> describe está encendido: los interruptores de Configuración → Módulos
> nacen apagados. Pendiente de aprobación del dueño (docs/21, H14).

## 1. Qué se evalúa

Dos tratamientos nuevos que la hoja de ruta trae en el bloque 5:

| Tratamiento | Fase | Datos | Base legal | Para qué |
| --- | --- | --- | --- | --- |
| **Geolocalización de entrega** | H15a, H15b, H17 | Pin de entrega (latitud y longitud), dirección, sector | Ejecución del pedido (cumplir la entrega) | Que el motorizado llegue; estadística por sector |
| **Perfilamiento de clientes frecuentes** | H16, H18, H19 | Cuenta web o cédula del programa (guardada como HMAC), pedidos posteriores al consentimiento | Consentimiento expreso, opcional y revocable | Reconocer al cliente frecuente, sugerir y, si lo autoriza, contactarlo |

No se evalúan tratamientos ya existentes (pedidos, facturación, seguimiento),
descritos en la política vigente (`docs/22`, H07).

## 2. Riesgos identificados

| # | Riesgo | Probabilidad | Impacto | Medida |
| --- | --- | --- | --- | --- |
| R1 | Reidentificar a una persona a partir de estadísticas por sector o por hora | Media | Alto | Toda celda con menos de **3** pedidos no se muestra (k ≥ 3); coordenadas redondeadas al sector a los 90 días (H15a) |
| R2 | Conservar coordenadas exactas más de lo necesario | Alta sin medida | Medio | Coordenadas 90 días; después solo el sector. Lo aplica `anonymize_old_orders` y lo prueba `verify:schema` |
| R3 | Perfilar a quien no lo pidió (invitados, facturas) | Media | Alto | Solo cuentas con consentimiento `cliente_frecuente` y pedidos **posteriores** a `granted_at`; nunca la cédula de las facturas (DR19) |
| R4 | Consentimiento confuso o premarcado | Media | Alto | Casillas separadas y sin marcar; una fila por consentimiento en una tabla donde solo se agrega; retiro con efecto inmediato desde Mi cuenta o en el local |
| R5 | Acceso indebido a coordenadas, alias o teléfonos de motorizados | Baja | Alto | RLS: solo el admin; funciones `SECURITY DEFINER` con `is_admin()`; sin `service_role` en la aplicación; MFA del admin (H09) |
| R6 | Un módulo encendido antes de tener el texto legal publicado | Media | Alto | Interruptores por módulo (H14) apagados por defecto; se encienden al cerrar su fase y con la versión de la política que corresponde (DR16) |
| R7 | Pérdida o filtración por un respaldo o un comprobante expuesto | Baja | Medio | Bucket de comprobantes privado con URL firmada de vida corta (H14); respaldo nocturno de la base cifrado con la llave del dueño, 30 días (R38, 2026-10-12, `docs/08`) |

## 3. Medidas por diseño (resumen)

- **Minimización:** coordenadas solo cuando hay entrega; alias y teléfono del motorizado solo con su permiso (DR20); nada de datos de salud fuera de alergias con autorización.
- **Plazos** (regla 8 de `docs/00`): coordenadas 90 días → sector; perfil de cliente frecuente 24 meses (DR23) → se desvincula o se agrega; motorizados según la revisión LOPDP; XML y RIDE 7 años.
- **Derechos:** acceso y portabilidad (`export_my_data`), supresión (`delete_my_account`), oposición al perfilamiento (retiro del consentimiento), todos desde Mi cuenta y con prueba automática en `verify:schema`.
- **Agregación:** k ≥ 3 en toda vista por persona o por zona (H19, H20); nunca `billing_*` en marketing (prueba unitaria). Desde el mapa por sectores (2026-10-15):
  - **k sobre personas:** un sector muestra cifras con k pedidos **de k clientes distintos**, en el mapa, en la comparativa y en el Explorador (también con el filtro «sector»), y los totales suman solo los sectores con cifras. El cliente se reconoce por cuenta, ficha del programa o teléfono en dígitos **solo como umbral**: ni la clave ni el número de personas salen de la base. Es un uso del teléfono que protege al titular (hace la regla más estricta); no lo perfila.
  - **La ubicación de una persona con nombre no se muestra:** el mapa no se filtra por persona y el Explorador no cruza persona con sector (la base lo rechaza). El sector de entrega no está en el consentimiento de cliente frecuente (`docs/32`) y el checkout promete usar la ubicación «solo para entregarte».
  - **Clientes del programa por sector:** el detalle separa frecuentes de ocasionales solo entre quienes tienen el consentimiento `cliente_frecuente` vigente, con sus pedidos posteriores a darlo (R3, `mkt_person_orders`), con el programa encendido y con cada grupo en 0 o en k o más. Un invitado o una cuenta sin consentimiento no cuenta nunca; retirar el consentimiento lo saca al instante (`verify:schema` §9).
  - **Riesgo residual conocido:** cruzar varios filtros seguidos podría acotar un sector que apenas llega a k (ataque por diferencias); lo mitiga que solo el dueño ve Marketing. Y pasados los 90 días la conservación borra el teléfono de los invitados, así que sus pedidos viejos cuentan como personas distintas para la regla k (ya no hay cómo saber que eran de la misma persona, y tampoco cómo identificarla).
- **Quién accede a qué:** el admin (dueño) ve pedidos, coordenadas y consentimientos; el cliente ve lo suyo; el público, nada; los motorizados reciben solo la dirección del pedido asignado por WhatsApp (H17).

## 4. Lo que falta decidir (dueño y revisión LOPDP)

- Aprobar este documento y el borrador de la política v2 (`docs/32`).
- Plazo de borrado de los datos de motorizados (DR20).
- Cómo se archiva en el local el formulario firmado del consentimiento en persona.
- Confirmar que la v1.1 publicada cubre el mapa y los envíos tal como quedaron diseñados. Hoy el checkout dice «Usamos tu ubicación solo para entregarte» (`map_privacy`); el uso agregado por zona lo informa la v1.1 (`docs/33`), sin publicar.
- Mapa por sectores (2026-10-15): aprobar que el detalle de un sector cuente a los clientes del programa (con consentimiento) frecuentes frente a ocasionales, con k por grupo; si no se aprueba, se quita sin tocar lo demás. Y que el teléfono se use como umbral de la regla k (protección, nunca sale de la base).
