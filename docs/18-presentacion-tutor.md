# 18 · Presentación para el tutor: proyecto capstone

**Autor:** Mateo · **Fecha:** 2026-10-08 · **Repositorio:** `github.com/ojodelamo/Ojo-Del-Amo` (privado) ·
**Caso de estudio:** restaurante El Ojo del Amo, Quito

> Este documento resume el proyecto completo para su revisión: lo construido,
> lo auditado, lo propuesto y cómo se evaluará. Cada sección enlaza al
> documento técnico correspondiente en `docs/`.

---

## 1. Título propuesto

**Plataforma de gestión y analítica para comercios de comida con
visualización 3D de productos, geoanalítica de entregas e inteligencia de
marketing asistida por IA — caso de estudio: El Ojo del Amo.**

## 2. Problema

Los restaurantes pequeños operan con herramientas desconectadas (pedidos por
chat, inventario en papel, finanzas en hojas de cálculo) y deciden marketing y
compras por intuición. No saben con precisión **dónde** venden, **qué** deja
margen, **qué** hace su competencia ni **qué** comprar para no quedarse sin
stock. Las soluciones comerciales son caras, genéricas y no consideran la
normativa local (LOPDP, SRI).

## 3. Objetivos

**General.** Diseñar, construir y evaluar una plataforma web replicable que
opere un comercio de comida (pedidos, inventario, finanzas) y lo analice
(ubicación de ventas, margen, competencia, compras), con un caso real.

**Específicos.**
1. Construir un núcleo de pedidos **seguro y transaccional** (precios y stock
   decididos en el servidor, concurrencia sin sobreventa) con evidencia
   reproducible. ✅ *hecho*
2. Establecer y aplicar un estándar de calidad verificable (pruebas, CI,
   documentación, auditoría). 🟡 *en curso (docs/00, 11, 12)*
3. Convertir el sistema en **multi-tenant** con marca y módulos por negocio. ⬜
4. Implementar **finanzas avanzadas** con costo real de ventas y proyección. ⬜
5. Implementar **geoanalítica de domicilios** respetando la LOPDP. ⬜
6. Implementar **inteligencia de marketing y compras** asistida por un modelo
   de lenguaje, con fuentes de datos lícitas y decisión humana. ⬜
7. Implementar la **visualización 3D con personalización por componentes y
   alérgenos**. ⬜
8. Evaluar cada módulo con métricas definidas de antemano.

## 4. Lo que ya existe (estado verificable)

| Componente | Evidencia |
| --- | --- |
| Web pública + panel (Next.js 15, TypeScript, Supabase) | ~15 000 líneas; `docs/01` |
| Esquema versionado con RLS en 12 tablas, 27 policies, 22 funciones, 10 triggers | `supabase/migrations/`; `docs/02` |
| Pedido transaccional con reserva de stock y auditoría | `create_order`; `docs/03` |
| Verificación reproducible: 57 pruebas contra la base (RLS por rol, precios, 20 pedidos simultáneos vs 10 unidades, cancelación/reactivación, derechos LOPDP) | `scripts/verificar-esquema.mjs` → 57/57 |
| Auditoría independiente de 10 dimensiones con verificación adversarial | `docs/11` (90 hallazgos confirmados) |
| Estándar de desarrollo con estado real de cada regla y registro de decisiones | `docs/00`, `docs/09` (18 ADRs) |

## 5. Arquitectura

```mermaid
flowchart LR
  U[Clientes y personal] -->|HTTPS| W[Next.js 15<br/>web pública + panel]
  W -->|anon key + RLS| S[(Supabase<br/>Postgres · Auth · Storage · Realtime)]
  S --> F[Funciones en Postgres<br/>create_order · finanzas · stock]
  J[Jobs programados<br/>Edge Functions + cron] --> S
  J -->|SDK oficial| IA[Modelo de lenguaje<br/>Claude]
  J --> EXT[APIs oficiales<br/>Instagram · YouTube · geocodificación]
  W --> R3F[Visor 3D<br/>React Three Fiber]
```

Principios: la seguridad y la lógica de dinero viven en Postgres; cada
negocio (tenant) aislado por RLS; la IA propone y una persona decide; datos
personales mínimos y agregados. Detalle: `docs/13`.

## 6. Módulos propuestos

| Módulo | Documento | Valor para el negocio | Riesgo principal |
| --- | --- | --- | --- |
| Multi-tenant | 13 | Vender la plataforma a otros comercios | Reescritura de policies (una vez) |
| Finanzas avanzadas | 17 | Margen real por plato, flujo de caja, equilibrio | Migración de saldos de inventario |
| Geoanalítica | 15 | Dónde y qué se vende; tarifa de envío justa | Ubicación = dato personal (LOPDP) |
| Inteligencia de marketing y compras | 16 | Resumen semanal, propuestas con porqué, qué comprar | Fuentes de redes: solo APIs oficiales |
| 3D y personalización | 14 | Experiencia diferenciada, alérgenos por componente | Producir modelos 3D |

## 7. Metodología

- **Iterativa por fases** con criterio de "hecho" medible en cada una
  (`docs/12`, `docs/13`): endurecer el núcleo → plataforma → módulos →
  evaluación.
- **Calidad continua**: estándar (`docs/00`), pruebas automáticas (unitarias,
  integración contra entorno de pruebas, end-to-end), CI en cada push,
  auditoría con verificación adversarial al cierre de cada bloque.
- **Decisiones registradas** como ADR (`docs/09`) para que el jurado pueda
  seguir el porqué de cada elección.
- **Uso de IA declarado**: asistente de programación con revisión humana de
  cada cambio (`AI-USAGE.md`, pendiente de redactar en la fase 4 del plan).

## 8. Evaluación

| Objetivo | Métrica | Meta |
| --- | --- | --- |
| Núcleo seguro | Pruebas de la suite y de concurrencia | 100 % pasan; 0 sobreventas en N simultáneos |
| Calidad | `npm run check` en CI; Lighthouse accesibilidad | verde en cada push; ≥ 90 |
| Finanzas | Cierre mensual vs cálculo manual | diferencia < 1 % |
| Geoanalítica | Pedidos a domicilio con zona asignada | ≥ 95 % |
| Marketing | Tasa de aceptación de propuestas; rendimiento del contenido aprobado; costo semanal | medidas 8 semanas; < 1 USD/semana |
| Compras | Error de la recomendación vs consumo real (MAPE) | < 20 % tras 4 semanas |
| 3D | Tiempo a interactivo en 4G; uso de la personalización | < 2,5 s; ≥ 30 % de pedidos de hamburguesa personalizados |

## 9. Ética y marco legal

| Tema | Cómo se aborda |
| --- | --- |
| Datos personales (LOPDP, Ecuador) | Aviso y consentimiento, minimización, derechos del titular ya implementados en la base (`export_my_data`, `delete_my_account`), retención; ubicación agregada por zona |
| Redes sociales de terceros | Solo APIs oficiales y captura asistida; nunca scraping; no se guardan datos de personas que comentan |
| Veracidad hacia el cliente | La interfaz no promete factura ni correos que no existen; precios y envío informados antes de pagar |
| Alcohol y alérgenos | Aviso de mayoría de edad; alérgenos por componente |
| IA | Propone, no decide; evidencia obligatoria; costo medido; uso de IA en el desarrollo declarado |
| Terceros | Datos bancarios de personas fuera del código público |

## 10. Riesgos del proyecto

| Riesgo | Probabilidad | Mitigación |
| --- | --- | --- |
| Alcance mayor que el tiempo disponible | Alta | Entregables por módulo; núcleo + multi-tenant + finanzas + un módulo de inteligencia ya constituyen una tesis completa |
| Acceso a APIs de redes (aprobaciones de Meta/TikTok) | Media | Captura asistida como vía garantizada; solicitudes iniciadas desde ya |
| Producción de modelos 3D | Media | MVP con 7 hamburguesas paramétricas; el resto con foto |
| Costos de servicios | Baja | Planes gratuitos (Supabase, mapas, IA < 1 USD/semana) con presupuesto por tenant |

## 11. Cronograma

Ver el diagrama en `docs/13`. Resumen: 4 semanas de endurecimiento y
cumplimiento (plan `docs/12`), 3 de multi-tenant, 11 de módulos (finanzas,
geoanalítica, marketing, 3D) y 2 de cierre. Cada bloque termina con pruebas,
documentación y una revisión con el tutor.

## 12. Entregables

1. Repositorio con código, migraciones, pruebas y CI.
2. Documentación técnica (`docs/00`–`18`) con ADRs y auditoría.
3. Manual de instalación reproducible (`supabase/README.md`, `docs/08`).
4. Documento de tesis: problema, objetivos, marco teórico, diseño, implementación, evaluación, ética, conclusiones.
5. Demostración: pedido con personalización 3D, mapa de entregas, resumen semanal de marketing y cierre financiero del caso de estudio.

## 13. Preguntas que podría hacer el jurado (y la respuesta corta)

- **¿Por qué no hay backend propio?** Porque Supabase + RLS + funciones en
  Postgres dan transacciones, seguridad y auditoría sin una capa extra; lo
  demostramos con pruebas de concurrencia y de permisos reproducibles.
- **¿Cómo garantizan que la IA no inventa?** Salida estructurada con
  evidencia obligatoria apuntando a publicaciones guardadas; sin evidencia no
  hay propuesta; una persona aprueba.
- **¿Es legal mirar a la competencia?** Solo datos públicos vía APIs
  oficiales o registrados por una persona; sin datos de terceros particulares.
- **¿Qué pasa con la ubicación de los clientes?** Consentimiento, redondeo,
  agregación por zona, borrado a 90 días.
- **¿Qué queda si no se termina el 3D?** Un sistema multi-tenant con finanzas
  reales y analítica: el 3D es el diferenciador, no la base.
