# 13 · Visión de producto: de un restaurante a una plataforma

**Fecha:** 2026-10-08 · **Estado:** propuesta de diseño (no implementado) ·
**Documentos derivados:** [14](14-modulo-3d-personalizacion.md) · [15](15-modulo-geoanalitica.md) ·
[16](16-modulo-inteligencia-marketing.md) · [17](17-modulo-finanzas-avanzadas.md) ·
[18](18-presentacion-tutor.md)

## El cambio de ambición

Hasta hoy el sistema es **el software de El Ojo del Amo**: carta, pedidos,
inventario, gastos y finanzas de un restaurante. La nueva visión es una
**plataforma replicable para comercios de comida** que, además de operar el
negocio, lo **entiende**: dónde vende, qué vende, qué hace su competencia y
qué debería comprar y publicar la semana que viene. El Ojo del Amo pasa a ser
el **primer cliente y el caso de estudio** de la tesis.

Esto implica tres cosas que no existían:

1. **Multi-tenant**: varios negocios en la misma plataforma, cada uno con sus
   datos aislados, su marca y sus módulos activados.
2. **Inteligencia**: analítica geográfica, análisis de competencia asistido
   por un modelo de lenguaje y recomendación de compras.
3. **Experiencia diferenciada**: visualización 3D del plato con personalización
   por componentes y alérgenos.

## Mapa de módulos

```mermaid
flowchart LR
  subgraph Base["Núcleo (existe hoy)"]
    A[Carta y pedidos]
    B[Inventario y recetas]
    C[Gastos y finanzas]
    D[Panel admin]
  end
  subgraph Plat["Plataforma (nuevo)"]
    T[Multi-tenant<br/>marca · módulos · usuarios]
  end
  subgraph Mod["Módulos nuevos"]
    M1[3D y personalización<br/>doc 14]
    M2[Geoanalítica de domicilios<br/>doc 15]
    M3[Inteligencia de marketing<br/>y compras · doc 16]
    M4[Finanzas avanzadas<br/>doc 17]
  end
  T --> Base
  A --> M1
  A --> M2
  A --> M3
  B --> M3
  B --> M4
  C --> M4
  M2 --> M3
  M4 --> M3
```

| Módulo | Qué aporta al negocio | Depende de |
| --- | --- | --- |
| **Multi-tenant** | Vender la plataforma a otros negocios sin copiar el código | Núcleo endurecido (docs/12 fases 1–3) |
| **3D y personalización** (14) | El cliente ve el plato, lo "abre" por capas, lo personaliza y ve alérgenos por componente | Carta con componentes y recetas |
| **Geoanalítica** (15) | Mapa de a dónde se envía y qué; zonas calientes; tarifa de envío por zona | Pedidos a domicilio con ubicación |
| **Inteligencia de marketing y compras** (16) | Resumen semanal de la competencia, propuestas de contenido con su porqué, lista de compras recomendada | Ventas, recetas, fuentes externas |
| **Finanzas avanzadas** (17) | Estado de resultados real, costo por plato, flujo de caja, presupuesto, proyección | Movimientos de inventario, ventas, gastos |

## Arquitectura de plataforma (multi-tenant)

### Decisión propuesta

**Una sola base de datos con `tenant_id` en cada tabla y RLS por tenant**,
desplegable también como instancia individual. Es el estándar de la industria
para SaaS pequeño y mediano y aprovecha lo que ya está construido (RLS,
funciones en Postgres).

| Opción | Aislamiento | Costo por cliente | Analítica cruzada | Esfuerzo |
| --- | --- | --- | --- | --- |
| Copiar el repo + un proyecto Supabase por cliente | Total | Alto (operar N proyectos) | No | Bajo hoy, insostenible con 5+ clientes |
| **Multi-tenant por `tenant_id` + RLS** (propuesta) | Lógico, reforzado por la base | Bajo | Sí (anonimizada) | Medio: tocar todas las tablas y policies una vez |
| Un esquema de Postgres por cliente | Fuerte | Medio | Difícil | Alto y poco soportado por PostgREST |

### Cómo se aísla cada negocio

- Tabla `tenants` (id, slug, nombre, marca, módulos activados, plan).
- Cada tabla de negocio lleva `tenant_id not null references tenants`.
- El JWT del usuario lleva `app_metadata.tenant_id` (lo fija el onboarding;
  el usuario **no** puede editarlo). Toda policy añade
  `tenant_id = (select auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid`.
- Las RPC (`create_order`, etc.) derivan el tenant del JWT o del `slug` de la
  web pública, nunca de un parámetro libre.
- Roles por tenant: `owner`, `admin`, `marketing`, `cocina` (hoy solo hay
  `admin`/`cliente`).
- Marca por tenant: los tokens de color ya son variables CSS (`--ojo-*`), así
  que el tema se carga desde `tenants.theme`; textos de portada, logo y datos
  de pago salen de la base (esto resuelve además el hallazgo de datos
  bancarios en el bundle).

### Lo que cambia en el código

| Área | Cambio |
| --- | --- |
| Esquema | `tenants`, `tenant_id` en 12 tablas, policies reescritas, índices compuestos `(tenant_id, …)` |
| Auth | Claim `tenant_id` en `app_metadata` al crear usuarios; onboarding que crea el tenant y su primer `owner` |
| Web pública | Ruta por slug (`/{tenant}` o subdominio) que carga marca, carta y configuración |
| Panel | Selector de tenant solo para el super-admin de la plataforma |
| Módulos | `tenants.modules` como *feature flags*: un negocio puede no tener 3D ni marketing |

## Orden de construcción recomendado

```mermaid
gantt
  title Hoja de ruta (semanas aproximadas)
  dateFormat  YYYY-MM-DD
  axisFormat  %d/%m
  tickInterval 2week
  section Endurecer (doc 12)
  Fases 1-3 seguridad, RPC, CI y pruebas      :a1, 2026-10-13, 3w
  Fase 4 LOPDP y textos                       :a2, after a1, 1w
  section Plataforma
  Multi-tenant (esquema, auth, marca)          :b1, after a2, 3w
  section Módulos
  Finanzas avanzadas (17)                      :c1, after b1, 2w
  Geoanalítica (15)                            :c2, after c1, 2w
  Inteligencia de marketing y compras (16)     :c3, after c2, 3w
  3D y personalización (14)                    :c4, after c3, 4w
  section Tesis
  Artefactos, pruebas de aceptación, defensa   :d1, after c4, 2w
```

**Por qué este orden.** Construir módulos sobre un núcleo con fallos
conocidos multiplica el costo de arreglarlos después; el multi-tenant va antes
de los módulos porque cada tabla nueva nace ya con `tenant_id`; finanzas va
primero porque la geoanalítica y la inteligencia de compras consumen sus
datos; el 3D va al final porque su cuello de botella es producir modelos, no
programar.

## Principios de diseño comunes a todos los módulos

1. **La lógica que afecta dinero, inventario o permisos vive en Postgres**
   (igual que hoy). Los módulos añaden tablas, funciones y vistas; la IA nunca
   escribe directamente en la base.
2. **La IA propone, una persona decide.** Toda salida del modelo de lenguaje
   queda en una tabla con estado (`propuesta → aprobada/descartada`) y con el
   porqué en tres líneas.
3. **Datos personales al mínimo y agregados.** Ubicaciones de entrega se
   agregan por zona; las fuentes externas se consultan solo por vías
   oficiales (APIs) y los resultados se guardan sin datos de personas.
4. **Todo módulo es opcional por tenant** y se puede desactivar sin romper
   el resto.
5. **Cada módulo trae su documento (14–17), sus migraciones, sus pruebas y
   sus métricas de éxito** antes de considerarse terminado.

## Riesgos de la visión completa

| Riesgo | Impacto | Mitigación |
| --- | --- | --- |
| Alcance demasiado grande para el tiempo de la tesis | No se termina nada bien | Entregables por módulo; el núcleo endurecido + multi-tenant + 2 módulos ya es una tesis sólida |
| Producir modelos 3D de 59 platos | Costo y tiempo | Empezar por las 7 hamburguesas con un modelo paramétrico por capas; el resto con foto |
| Datos de redes sociales por vías no oficiales | Riesgo legal y bloqueo de cuentas | Solo APIs oficiales + carga asistida por el analista; documentado en 16 |
| Ubicación de clientes = dato personal | Incumplir LOPDP | Consentimiento, agregación por zona, retención corta (doc 15) |
| Dependencia de un proveedor de IA | Costo variable, cambios de API | SDK oficial, costos medidos por semana, el sistema funciona sin IA (solo pierde las propuestas) |
