import { createHmac } from "node:crypto";
import { expect, type APIRequestContext } from "@playwright/test";

/**
 * La facturación del ambiente de pruebas con las RPC del dueño (revisión de
 * P2, P2-04), compartida desde el lote 6 (r4) por `cobro.spec.ts`,
 * `corregir-cobro.spec.ts` y `facturacion-secuencial.spec.ts`: antes vivía en
 * cobro.spec y corregir-cobro se saltaba si la base no traía lo que había
 * dejado verify:schema. Lee cómo estaba todo antes de cambiar nada; `apply`
 * siembra solo lo que falta y `restore` lo deja como estaba aunque `apply`
 * haya fallado a mitad: apaga el módulo si estaba apagado, devuelve la ficha
 * del negocio y borra lo que alcanzó a crear (con service_role: el dueño no lo
 * borra desde el panel).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** RUC con formato válido (no es de nadie): el que usa verify:schema §8o. */
export const TEST_RUC = "1790000000001";
/** El tope de fábrica de Configuración → Facturación, si hay que crear el emisor. */
const DEFAULT_CAP = 50;
/** Códigos de prueba del establecimiento y del punto de emisión que se crean. */
const TEST_ESTABLISHMENT = "001";
const TEST_EMISSION_POINT = "002";
/** Vida del token de service_role de la limpieza, en segundos. */
const SERVICE_TOKEN_SECONDS = 300;

type Json = Record<string, unknown>;

/** Lo que hace falta del dueño: sus RPC y sus lecturas por PostgREST. */
export interface OwnerApi {
  rpc: (fn: string, data: object) => Promise<unknown>;
  get: (path: string) => Promise<unknown>;
}

/** La sucursal principal, su entidad legal y su caja «pos» activa más vieja. */
export interface InvoicingPlace {
  branchId: string;
  legalEntityId: string;
  registerId: string;
}

/** La facturación de prueba: sembrar lo que falta y dejar todo como estaba. */
export interface InvoicingSeed {
  place: InvoicingPlace;
  apply: () => Promise<void>;
  restore: () => Promise<void>;
}

/**
 * Borra con service_role (firmado con el secreto del Supabase local) lo que
 * el dueño no puede borrar desde el panel, en el orden dado. Sin el secreto
 * no toca nada.
 */
export async function serviceDelete(
  request: APIRequestContext,
  paths: string[]
): Promise<void> {
  const secret = process.env.SUPABASE_JWT_SECRET;
  if (!secret || !paths.length) return;
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    role: "service_role",
    iss: "supabase-demo",
    iat: now,
    exp: now + SERVICE_TOKEN_SECONDS,
  });
  const signature = createHmac("sha256", secret)
    .update(`${head}.${body}`)
    .digest("base64url");
  const headers = { apikey: KEY, Authorization: `Bearer ${head}.${body}.${signature}` };
  for (const path of paths) await request.delete(`${URL}/rest/v1/${path}`, { headers });
}

/**
 * El módulo, el RUC del negocio, el emisor, el establecimiento de la sucursal
 * principal y el punto de emisión de su caja.
 */
export async function invoicingSeed(
  request: APIRequestContext,
  owner: OwnerApi,
  prefix: string
): Promise<InvoicingSeed> {
  const switches = (await owner.rpc("get_module_switches", {})) as {
    data?: Record<string, boolean>;
  };
  const wasOn = switches.data?.module_facturacion === true;
  const profile = ((await owner.get("business_profile?select=*")) as Json[])[0];
  const hours = (await owner.get(
    "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday"
  )) as Json[];
  const payload = {
    ...profile,
    founded_year: profile.founded_year ?? "",
    lat: profile.lat ?? "",
    lng: profile.lng ?? "",
    hours: hours.map((h) => ({
      weekday: h.weekday,
      closed: h.closed,
      opens: h.opens_at ? String(h.opens_at).slice(0, 5) : "",
      closes: h.closes_at ? String(h.closes_at).slice(0, 5) : "",
    })),
  };
  const first = async (path: string) => ((await owner.get(path)) as Json[])[0];
  const main = await first("branches?select=id,legal_entity_id&is_default=eq.true");
  const issuer = await first(
    `sri_issuer_settings?select=legal_entity_id&legal_entity_id=eq.${main.legal_entity_id}`
  );
  const establishment = await first(
    `sri_establishments?select=id&branch_id=eq.${main.id}`
  );
  const register = await first(
    `cash_registers?select=id&branch_id=eq.${main.id}&kind=eq.pos&active=eq.true&order=created_at&limit=1`
  );
  const point = await first(
    `sri_emission_points?select=id&cash_register_id=eq.${register.id}&environment=eq.1&doc_type=eq.01`
  );
  const ok = async (fn: string, p: object) =>
    expect(((await owner.rpc(fn, { p })) as Json).ok, fn).toBe(true);
  // Lo que se crea, del más nuevo al más viejo (así se borra).
  const created: string[] = [];

  return {
    place: {
      branchId: main.id as string,
      legalEntityId: main.legal_entity_id as string,
      registerId: register.id as string,
    },
    async apply() {
      await owner.rpc("set_module_switch", {
        p_key: "module_facturacion",
        p_enabled: true,
      });
      if (!profile.ruc)
        await ok("update_business_profile", {
          ...payload,
          ruc: TEST_RUC,
          legal_name: profile.legal_name || prefix,
        });
      if (!issuer) {
        created.unshift(`sri_issuer_settings?legal_entity_id=eq.${main.legal_entity_id}`);
        await ok("save_sri_issuer", {
          head_office_address: `${prefix} matriz`,
          final_consumer_cap: DEFAULT_CAP,
        });
      }
      if (!establishment) {
        created.unshift(`sri_establishments?branch_id=eq.${main.id}`);
        await ok("save_sri_establishment", {
          branch_id: main.id,
          code: TEST_ESTABLISHMENT,
          address: `${prefix} local`,
        });
      }
      if (!point) {
        created.unshift(`sri_emission_points?cash_register_id=eq.${register.id}`);
        await ok("save_sri_emission_point", {
          cash_register_id: register.id,
          code: TEST_EMISSION_POINT,
          next_sequential: 1,
        });
      }
    },
    async restore() {
      if (!profile.ruc) await owner.rpc("update_business_profile", { p: payload });
      await owner.rpc("set_module_switch", {
        p_key: "module_facturacion",
        p_enabled: wasOn,
      });
      await serviceDelete(request, created);
    },
  };
}

/** Un punto de emisión de facturas (01) con su establecimiento y su siguiente número. */
export interface SalesPoint {
  id: string;
  establishment: string;
  code: string;
  next: number;
}

/**
 * Los puntos de emisión de facturas de venta (01), por id, con el código de su
 * establecimiento y el siguiente secuencial: lo que `prepare_invoice` usa al
 * numerar. Así la prueba compara la factura con el punto que la base eligió.
 */
export async function salesPoints(owner: OwnerApi): Promise<Map<string, SalesPoint>> {
  const rows = (await owner.get(
    "sri_emission_points?select=id,code,next_sequential,establishment:sri_establishments(code)&doc_type=eq.01"
  )) as Json[];
  return new Map(
    rows.map((r) => [
      r.id as string,
      {
        id: r.id as string,
        establishment: String((r.establishment as Json | null)?.code ?? ""),
        code: String(r.code),
        next: Number(r.next_sequential),
      },
    ])
  );
}

/** La factura de venta (01) de un pedido: su punto y su número. */
export interface SalesInvoice {
  id: string;
  pointId: string;
  establishment: string;
  code: string;
  sequential: number;
}

/** La factura de venta de un pedido, o null si no salió. */
export async function salesInvoice(
  owner: OwnerApi,
  orderId: string
): Promise<SalesInvoice | null> {
  const [row] = (await owner.get(
    `electronic_invoices?order_id=eq.${orderId}&doc_type=eq.01&select=id,emission_point_id,establishment_code,emission_point_code,sequential`
  )) as Json[];
  if (!row) return null;
  return {
    id: row.id as string,
    pointId: row.emission_point_id as string,
    establishment: String(row.establishment_code),
    code: String(row.emission_point_code),
    sequential: Number(row.sequential),
  };
}
