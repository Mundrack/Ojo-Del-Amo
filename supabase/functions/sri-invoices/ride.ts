/**
 * RIDE de la factura y de la nota de crédito (H27, docs/22 §5.3): la
 * representación impresa con los campos del Anexo 2 de la ficha técnica.
 * Dos partes:
 *   · rideModel: arma el contenido (puro, se prueba sin PDF);
 *   · renderRide: lo dibuja con pdf-lib (lo recibe por parámetro para que
 *     sirva igual en Deno y en Node).
 */
import { DOC_NAMES, paymentsOf, type InvoiceForXml } from "./xml.ts";

export interface RideAuthorization {
  number: string;
  date: string | null;
}

/** Una fila «etiqueta: valor» de la cabecera o de los totales. */
type Row = [label: string, value: string];

export interface RideModel {
  /** «FACTURA» o «NOTA DE CRÉDITO». */
  title: string;
  issuer: Row[];
  document: Row[];
  buyer: Row[];
  /** Nota de crédito: la factura que modifica y el motivo. */
  modified: Row[];
  lines: {
    code: string;
    quantity: string;
    description: string;
    unit: string;
    discount: string;
    total: string;
  }[];
  extra: Row[];
  payment: Row[];
  totals: Row[];
}

const money = (n: number) => Number(n).toFixed(2);

/** Nombre de la forma de pago (Tabla 24 de la ficha). */
const PAYMENT_NAMES: Record<string, string> = {
  "01": "SIN UTILIZACION DEL SISTEMA FINANCIERO",
  "16": "TARJETA DE DEBITO",
  "19": "TARJETA DE CREDITO",
  "20": "OTROS CON UTILIZACION DEL SISTEMA FINANCIERO",
};

/** Los campos del RIDE. Lo que no aplica (sin contribuyente especial, etc.) no sale. */
export function rideModel(inv: InvoiceForXml, auth: RideAuthorization): RideModel {
  const i = inv.issuer;
  const credit = inv.doc_type === "04";
  const title = (DOC_NAMES[inv.doc_type ?? "01"] ?? DOC_NAMES["01"]).toUpperCase();
  const optional = (rows: (Row | null)[]) => rows.filter((r): r is Row => r !== null);
  const taxRows = inv.totals_by_rate
    .filter((t) => t.rate > 0)
    .map((t): Row => [`IVA ${money(t.rate).replace(/\.00$/, "")}%`, money(t.value)]);
  const baseRows = inv.totals_by_rate.map((t): Row => {
    const label =
      t.code === "6"
        ? "SUBTOTAL NO OBJETO DE IVA"
        : t.code === "7"
          ? "SUBTOTAL EXENTO DE IVA"
          : `SUBTOTAL ${money(t.rate).replace(/\.00$/, "")}%`;
    return [label, money(t.base)];
  });
  return {
    title,
    issuer: optional([
      ["RAZÓN SOCIAL", i.legal_name],
      i.trade_name ? ["NOMBRE COMERCIAL", i.trade_name] : null,
      ["DIRECCIÓN MATRIZ", i.head_office_address],
      ["DIRECCIÓN SUCURSAL", i.establishment_address],
      i.special_taxpayer ? ["CONTRIBUYENTE ESPECIAL NRO", i.special_taxpayer] : null,
      ["OBLIGADO A LLEVAR CONTABILIDAD", i.keeps_books ? "SI" : "NO"],
      i.withholding_agent
        ? ["AGENTE DE RETENCIÓN RESOLUCIÓN NRO", i.withholding_agent]
        : null,
      i.rimpe_legend ? [i.rimpe_legend, ""] : null,
    ]),
    document: [
      ["R.U.C.", i.ruc],
      [
        `${title} No.`,
        `${inv.establishment_code}-${inv.emission_point_code}-${String(inv.sequential).padStart(9, "0")}`,
      ],
      ["NÚMERO DE AUTORIZACIÓN", auth.number],
      ["FECHA Y HORA DE AUTORIZACIÓN", auth.date ?? ""],
      ["AMBIENTE", inv.environment === 2 ? "PRODUCCIÓN" : "PRUEBAS"],
      ["EMISIÓN", "NORMAL"],
      ["CLAVE DE ACCESO", inv.access_key],
    ],
    buyer: optional([
      ["RAZÓN SOCIAL / NOMBRES Y APELLIDOS", inv.buyer_name],
      ["IDENTIFICACIÓN", inv.buyer_id],
      ["FECHA DE EMISIÓN", inv.issue_date.split("-").reverse().join("/")],
      inv.buyer_address ? ["DIRECCIÓN", inv.buyer_address] : null,
    ]),
    modified: credit
      ? [
          ["COMPROBANTE QUE SE MODIFICA", `FACTURA ${inv.modified_number ?? ""}`],
          [
            "FECHA DE EMISIÓN (COMPROBANTE A MODIFICAR)",
            (inv.modified_issue_date ?? "").split("-").reverse().join("/"),
          ],
          ["RAZÓN DE MODIFICACIÓN", inv.reason ?? ""],
        ]
      : [],
    lines: inv.lines.map((l) => ({
      code: l.main_code,
      quantity: Number(l.quantity).toFixed(2),
      description: l.description,
      unit: Number(l.unit_price).toFixed(4),
      discount: money(l.discount),
      total: money(l.subtotal),
    })),
    extra: optional([
      inv.buyer_email ? ["Email", inv.buyer_email] : null,
      i.provider_ruc ? ["RUC Proveedor", i.provider_ruc] : null,
    ]),
    // La nota de crédito no lleva forma de pago ni propina (su esquema no las
    // tiene); la cuenta de una reserva con anticipo lleva dos (6.1 B).
    payment: credit
      ? []
      : paymentsOf(inv).map((p): Row => [
          PAYMENT_NAMES[p.code] ?? p.code,
          money(p.total),
        ]),
    totals: optional([
      ...baseRows,
      ["SUBTOTAL SIN IMPUESTOS", money(inv.subtotal)],
      ["TOTAL DESCUENTO", money(inv.total_discount)],
      ...taxRows,
      credit ? null : ["PROPINA", money(inv.tip)],
      ["VALOR TOTAL", money(inv.total)],
    ]),
  };
}

/** Solo lo que la fuente estándar del PDF (WinAnsi) puede escribir. */
export function pdfSafe(text: string): string {
  // Con `u`, un emoji (dos unidades UTF-16) cuenta como un solo carácter.
  return text.replace(/[^ -~ -ÿ]/gu, "?");
}

/** Lo mínimo de pdf-lib que se usa (así no depende de cómo se importe). */
interface PdfLib {
  PDFDocument: { create(): Promise<PdfDoc> };
  StandardFonts: { Helvetica: string; HelveticaBold: string };
  rgb(r: number, g: number, b: number): unknown;
}
interface PdfDoc {
  addPage(size: [number, number]): PdfPage;
  embedFont(name: string): Promise<PdfFont>;
  setTitle(title: string): void;
  save(): Promise<Uint8Array>;
}
interface PdfPage {
  drawText(
    text: string,
    opts: { x: number; y: number; size: number; font: PdfFont; color?: unknown }
  ): void;
  drawLine(opts: {
    start: { x: number; y: number };
    end: { x: number; y: number };
    thickness: number;
    color?: unknown;
  }): void;
}
interface PdfFont {
  widthOfTextAtSize(text: string, size: number): number;
}

const A4: [number, number] = [595, 842];
const MARGIN = 36;
const SIZE = 8;
const LINE = 11;

/** Dibuja el RIDE en una o más páginas A4. */
export async function renderRide(model: RideModel, lib: PdfLib): Promise<Uint8Array> {
  const doc = await lib.PDFDocument.create();
  doc.setTitle(pdfSafe(`RIDE ${model.document[1][1]}`));
  const font = await doc.embedFont(lib.StandardFonts.Helvetica);
  const bold = await doc.embedFont(lib.StandardFonts.HelveticaBold);
  const gray = lib.rgb(0.4, 0.4, 0.4);
  let page = doc.addPage(A4);
  let y = A4[1] - MARGIN;
  const ensure = (needed: number) => {
    if (y - needed < MARGIN) {
      page = doc.addPage(A4);
      y = A4[1] - MARGIN;
    }
  };
  const text = (value: string, x: number, f = font, size = SIZE) =>
    page.drawText(pdfSafe(value), { x, y, size, font: f });
  const rule = () => {
    page.drawLine({
      start: { x: MARGIN, y: y + 4 },
      end: { x: A4[0] - MARGIN, y: y + 4 },
      thickness: 0.5,
      color: gray,
    });
  };
  const rows = (title: string, list: Row[], x = MARGIN) => {
    ensure(LINE * (list.length + 2));
    text(title, x, bold, SIZE + 1);
    y -= LINE;
    for (const [label, value] of list) {
      text(value ? `${label}: ${value}` : label, x);
      y -= LINE;
    }
    y -= LINE / 2;
  };

  text(model.title, MARGIN, bold, 14);
  y -= LINE * 2;
  rows("EMISOR", model.issuer);
  rows("COMPROBANTE", model.document);
  rows("COMPRADOR", model.buyer);
  if (model.modified.length > 0) rows("MODIFICA", model.modified);

  ensure(LINE * 3);
  rule();
  const cols = [
    MARGIN,
    MARGIN + 70,
    MARGIN + 110,
    MARGIN + 340,
    MARGIN + 400,
    MARGIN + 460,
  ];
  ["Cod. Principal", "Cant.", "Descripción", "P. Unitario", "Descuento", "Total"].forEach(
    (h, k) => text(h, cols[k], bold)
  );
  y -= LINE;
  for (const l of model.lines) {
    ensure(LINE);
    [l.code, l.quantity, l.description.slice(0, 55), l.unit, l.discount, l.total].forEach(
      (v, k) => text(v, cols[k])
    );
    y -= LINE;
  }
  y -= LINE / 2;
  rule();
  if (model.extra.length > 0) rows("INFORMACIÓN ADICIONAL", model.extra);
  if (model.payment.length > 0) rows("FORMA DE PAGO", model.payment);
  rows("TOTALES", model.totals, A4[0] / 2);
  return doc.save();
}
