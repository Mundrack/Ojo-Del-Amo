import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { invoiceMoment, sriAnswer } from "@/lib/invoicing-pure";
import { formatDate } from "@/lib/utils";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Gerencia → Facturación: las fechas y la respuesta del SRI, a la vista
 * (pedido del dueño del 28-oct, «es algo necesario visualmente»). La
 * migración 20261028018000 copia la `invoices_list` de P6b y solo le suma
 * campos: en cada comprobante, cuándo lo autorizó el SRI, con qué número y
 * la primera vez que lo devolvió o no lo autorizó; en cada solicitud de nota
 * de crédito, además, la emisión y los intentos de su factura. Esta prueba no
 * necesita base: lee las migraciones. Lo que muestra la pantalla sale de
 * `sriAnswer`.
 */
const NEW = "20261028018000_facturacion_fechas.sql";
const P6B = "20261016120000_nota_de_credito_parcial.sql";

/**
 * Lo único que suma la versión nueva, en el orden en que se quita (la parte
 * de las facturas también está dentro de la de las solicitudes).
 */
const ADDED = [
  // La factura de cada solicitud: su emisión, la respuesta del SRI y sus
  // intentos, con la forma y el límite de las filas de facturas.
  `, 'issue_date', pg.issue_date,
     'authorized_at', pg.authorized_at,
     'authorization_number', pg.authorization_number,
     'rejected_at', pg.rejected_at,
     'attempts', coalesce((
       select jsonb_agg(jsonb_build_object('at', a.at, 'service', a.service, 'outcome', a.outcome,
                                           'origin', a.origin) order by a.at desc)
         from (select * from public.electronic_invoice_attempts x
                where x.invoice_id = pg.invoice_id order by x.at desc limit c_attempts) a), '[]'::jsonb)`,
  // Las columnas de la factura que la solicitud trae para eso.
  ", ei.issue_date, ei.authorized_at, ei.authorization_number, ei.rejected_at",
  // Cada factura o nota de crédito de la lista.
  `'authorized_at', pg.authorized_at,
   'authorization_number', pg.authorization_number,
   'rejected_at', pg.rejected_at,`,
];

/** El cuerpo de invoices_list en una migración, hasta su `end $$;` (sin el comentario). */
function bodyIn(file: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf("create or replace function public.invoices_list(");
  if (start < 0) throw new Error(`${file} no define invoices_list`);
  const end = sql.indexOf("end $$;", start);
  return sql.slice(start, end + "end $$;".length);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("invoices_list v3 (migración 20261028018000): las fechas del SRI, sin cambiar nada más", () => {
  it("la versión vigente es la nueva y reemplaza a la de P6b", () => {
    const [signature, ...others] = functionHistory(events, "invoices_list");
    expect(others).toHaveLength(0);
    expect(signature.definition?.file).toBe(NEW);
    const before = migrationFiles.filter(
      (f) =>
        f < NEW &&
        migrationText(f).includes("create or replace function public.invoices_list(")
    );
    expect(before.at(-1)).toBe(P6B);
    expect(latestFunctionBody("invoices_list")).toContain(
      "'authorization_number', pg.authorization_number"
    );
  });

  it("el cuerpo nuevo es el de P6b más los campos nuevos, y nada más", () => {
    let current = code(bodyIn(NEW));
    for (const lines of ADDED) {
      const snippet = code(lines);
      expect(current.split(snippet).length - 1, snippet).toBe(1);
      current = current.replace(snippet, "").replace(/\s+/g, " ");
    }
    expect(current).toBe(code(bodyIn(P6B)));
  });

  it("la factura de cada solicitud trae sus intentos con el mismo límite que las filas de facturas", () => {
    const body = bodyIn(NEW);
    expect(body).toContain("c_attempts  constant int := 10;");
    expect(body.split("order by x.at desc limit c_attempts").length - 1).toBe(2);
    expect(body).toContain("where x.invoice_id = pg.invoice_id");
  });

  it("la firma, SECURITY DEFINER, el search_path y los permisos siguen iguales; el comentario suma una frase", () => {
    const body = bodyIn(NEW);
    expect(body).toContain(
      "create or replace function public.invoices_list(p jsonb default '{}'::jsonb)"
    );
    expect(body).toMatch(
      /\bstable\s+security definer\s+set search_path = public\s+as \$\$/
    );
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.invoices_list(jsonb) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.invoices_list(jsonb) to authenticated;"
    );
    const [signature] = functionHistory(events, "invoices_list");
    const comment = signature.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain(
      "P6b: el monto de cada solicitud de nota de crédito."
    );
    expect(comment?.text).toContain(
      "Desde el 28-oct, cuándo autorizó el SRI cada comprobante y con qué número"
    );
  });

  it("cada causa de una solicitud tiene su fecha en español y en inglés", () => {
    // La última migración que fija las causas (hoy, la de D100: corregir la
    // forma de pago suma «payment_fix», con su fecha en los dos idiomas).
    const sql =
      [...migrationFiles]
        .reverse()
        .map(migrationText)
        .find((s) => s.includes("add constraint credit_note_requests_cause_check")) ?? "";
    const causesCheck =
      /credit_note_requests_cause_check\s+check \(cause in \(([^)]*)\)\)/;
    const list = causesCheck.exec(sql)?.[1] ?? "";
    const causes = [...list.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]);
    expect(causes).toEqual(["cancelada", "reembolsada", "item_removed", "payment_fix"]);
    for (const messages of [es, en]) {
      const when: Record<string, string> = messages.admin.invoicing.request.when;
      for (const cause of causes) expect(when[cause], cause).toContain("{time}");
    }
  });
});

describe("sriAnswer: lo que se muestra de la respuesta del SRI", () => {
  const AT = "2026-10-27T20:02:31Z";
  // Una clave de acceso inventada: fecha, factura (01), RUC ficticio,
  // ambiente, serie, secuencial, código numérico, emisión normal y dígito.
  const KEY = [
    "27102026",
    "01",
    "0999999999001",
    "1",
    "001001",
    "000000123",
    "12345678",
    "1",
    "7",
  ].join("");
  const none = {
    status: "recibida",
    authorized_at: null,
    authorization_number: null,
    rejected_at: null,
  };

  it("autorizada: cuándo y con qué número", () => {
    expect(
      sriAnswer({
        ...none,
        status: "autorizada",
        authorized_at: AT,
        authorization_number: KEY,
      })
    ).toEqual({ kind: "authorized", at: AT, number: KEY });
  });

  it("anulada después de autorizada: sigue diciendo cuándo la autorizó", () => {
    expect(
      sriAnswer({
        ...none,
        status: "anulada",
        authorized_at: AT,
        authorization_number: KEY,
      })
    ).toEqual({ kind: "authorized", at: AT, number: KEY });
  });

  it("autorizada sin número guardado: la fecha igual", () => {
    expect(sriAnswer({ ...none, status: "autorizada", authorized_at: AT })).toEqual({
      kind: "authorized",
      at: AT,
      number: null,
    });
  });

  it("devuelta o no autorizada: cuándo, para leerla junto al plazo", () => {
    expect(sriAnswer({ ...none, status: "devuelta", rejected_at: AT })).toEqual({
      kind: "rejected",
      status: "devuelta",
      at: AT,
    });
    expect(sriAnswer({ ...none, status: "no_autorizada", rejected_at: AT })).toEqual({
      kind: "rejected",
      status: "no_autorizada",
      at: AT,
    });
  });

  it("dos rechazos, del mismo tipo o de distinto tipo: la fecha es la del primero y el texto no la junta con el estado de hoy", () => {
    // record_invoice_result deja rejected_at en el primer rechazo (coalesce).
    // Devuelta a las 10:00, corregida, reenviada y no autorizada a las 11:01;
    // al revés; o devuelta dos veces (reenviada sin cambios). La fila sigue
    // con la fecha del primero, de donde corren las 24 horas del plazo; el
    // rechazo más nuevo está en «Intentos con el SRI».
    const FIRST = "2026-10-28T15:00:00Z";
    for (const status of ["no_autorizada", "devuelta"] as const) {
      expect(sriAnswer({ ...none, status, rejected_at: FIRST })).toEqual({
        kind: "rejected",
        status,
        at: FIRST,
      });
    }
    // Un solo texto para los dos tipos, que dice lo que es la fecha: no
    // nombra el estado, que puede no ser el que tenía ese día.
    const texts = [
      [es.admin.invoicing.sri.first_rejection, ["Devuelta", "No autorizada"]],
      [en.admin.invoicing.sri.first_rejection, ["Returned", "Not authorized"]],
    ] as const;
    for (const [text, statuses] of texts) {
      expect(text).toContain("{time}");
      for (const s of statuses) expect(text.toLowerCase()).not.toContain(s.toLowerCase());
    }
  });

  it("reenviada después de devuelta: rejected_at queda, pero ya no se muestra", () => {
    expect(sriAnswer({ ...none, status: "recibida", rejected_at: AT })).toEqual({
      kind: "none",
    });
    expect(sriAnswer({ ...none, status: "reemplazada", rejected_at: AT })).toEqual({
      kind: "none",
    });
  });

  it("autorizada después de una devuelta: manda la autorización", () => {
    expect(
      sriAnswer({
        status: "autorizada",
        authorized_at: AT,
        authorization_number: KEY,
        rejected_at: "2026-10-27T15:00:00Z",
      })
    ).toEqual({ kind: "authorized", at: AT, number: KEY });
  });

  it("devuelta sin fecha (de antes de 3.1) o una base sin la migración: nada", () => {
    expect(sriAnswer({ ...none, status: "devuelta" })).toEqual({ kind: "none" });
    expect(sriAnswer({ status: "autorizada" })).toEqual({ kind: "none" });
    expect(sriAnswer({})).toEqual({ kind: "none" });
  });
});

describe("invoiceMoment: el día y la hora de Ecuador", () => {
  it("19:30 UTC son las 14:30 en Quito (UTC-5, sin horario de verano)", () => {
    expect(invoiceMoment("2026-10-28T19:30:00Z", "es")).toMatch(/^28\D.*\b14:30$/);
  });

  it("el día también es el de Ecuador: 03:30 UTC del 29 todavía es el 28", () => {
    expect(invoiceMoment("2026-10-29T03:30:00Z", "es")).toMatch(/^28\D.*\b22:30$/);
    expect(invoiceMoment("2026-10-29T03:30:00Z", "en")).toMatch(/\b28\b.*\b22:30$/);
  });
});

describe("invoiceMoment escribe como el resto del panel (D109)", () => {
  it("con el año y sin el guion de es-EC: «28 oct 2026, 11:25»", () => {
    const iso = "2026-10-28T16:25:00Z";
    expect(invoiceMoment(iso, "es")).toBe("28 oct 2026, 11:25");
    expect(invoiceMoment(iso, "es")).toBe(formatDate(iso, "es"));
    expect(invoiceMoment(iso, "en")).toBe(formatDate(iso, "en"));
  });
});
