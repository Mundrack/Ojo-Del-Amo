import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { registerSequences } from "@/lib/sri-config-pure";
import {
  type BillingBranch,
  type BillingEntity,
  type BillingIssuer,
  type SigningCertificate,
  type TaxCategory,
  type TaxPeriod,
} from "@/lib/sri-pure";

/** Todo Configuración → Facturación en una lectura (solo servidor, solo el dueño por RLS). */
export interface BillingData {
  /** Las entidades legales del negocio, la principal primero. */
  entities: BillingEntity[];
  issuer: BillingIssuer | null;
  branches: BillingBranch[];
  periods: TaxPeriod[];
  certificate: SigningCertificate | null;
  dishes: {
    id: string;
    name: string;
    sri_code: string | null;
    tax_category: TaxCategory;
  }[];
  degraded: boolean;
}

/** PostgREST trae una relación uno a uno como objeto o como lista. */
const one = <T>(v: T | T[] | null | undefined): T | null =>
  Array.isArray(v) ? (v[0] ?? null) : (v ?? null);

/**
 * Lee el emisor de la entidad legal elegida (`entityId`; sin ella, la
 * principal), los establecimientos y puntos de emisión de SUS sucursales y
 * cajas, las tarifas por fecha, la firma (solo sus metadatos) y la carta
 * (H25). Desde 2026-10-20 la pantalla maneja cualquier entidad del negocio
 * (la de pruebas del SRI, por ejemplo). Las facturas y las notas de crédito
 * están en Gerencia → Facturación desde 3.2 (`lib/invoicing.ts`). Desde D77
 * los puntos llegan de la vista `sri_emission_point_status`, que dice si
 * cada uno ya emitió (antes se adivinaba con el secuencial). Un fallo deja
 * `degraded` (regla C11).
 */
export async function loadBillingData(
  entityId: string | null = null
): Promise<BillingData> {
  const supabase = await createClient();
  const entityQuery = supabase
    .from("legal_entities")
    .select(
      "id, ruc, legal_name, regime, keeps_books, is_default, sri_issuer_settings(*), sri_signing_certificates(subject, expires_on, loaded_at, ruc_in_cert)"
    );
  const [entities, entity, branches, points, periods, dishes] = await Promise.all([
    supabase
      .from("legal_entities")
      .select("id, legal_name, is_default")
      .order("is_default", { ascending: false })
      .order("legal_name"),
    (entityId
      ? entityQuery.eq("id", entityId)
      : entityQuery.eq("is_default", true)
    ).maybeSingle(),
    supabase
      .from("branches")
      .select(
        "id, name, is_default, status, legal_entity_id, sri_establishments(code, address), cash_registers(id, name, kind, active)"
      )
      .neq("status", "closed")
      .order("is_default", { ascending: false }),
    supabase
      .from("sri_emission_point_status")
      .select("cash_register_id, code, environment, doc_type, next_sequential, emitted"),
    supabase
      .from("tax_rate_periods")
      .select("*")
      .order("starts_on", { ascending: false }),
    supabase
      .from("menu_items")
      .select("id, name, sri_code, tax_category")
      .eq("is_active", true)
      .order("sort_order"),
  ]);
  const all = [entities, entity, branches, points, periods, dishes];
  all.forEach((r, i) => r.error && logError(`configuracion.facturacion.${i}`, r.error));

  const e = entity.data;
  return {
    entities: (entities.data ?? []).map((x) => ({
      id: x.id,
      name: x.legal_name,
      isDefault: x.is_default,
    })),
    issuer: e
      ? {
          legal_entity_id: e.id,
          is_default: e.is_default,
          ruc: e.ruc,
          legal_name: e.legal_name,
          regime: e.regime,
          keeps_books: e.keeps_books,
          settings: one(e.sri_issuer_settings) as BillingIssuer["settings"],
        }
      : null,
    // Las sucursales de la entidad elegida: sus cajas y puntos son los suyos.
    branches: (branches.data ?? [])
      .filter((b) => !e || b.legal_entity_id === e.id)
      .map((b) => ({
        id: b.id,
        name: b.name,
        establishment: one(b.sri_establishments),
        registers: (b.cash_registers ?? [])
          .filter((r) => r.active)
          .map((r) => ({
            id: r.id,
            name: r.name,
            kind: r.kind as "pos" | "web",
            ...registerSequences(points.data ?? [], r.id),
          })),
      })),
    periods: (periods.data ?? []) as TaxPeriod[],
    certificate: e
      ? (one(e.sri_signing_certificates) as SigningCertificate | null)
      : null,
    dishes: (dishes.data ?? []) as BillingData["dishes"],
    degraded: all.some((r) => !!r.error),
  };
}
