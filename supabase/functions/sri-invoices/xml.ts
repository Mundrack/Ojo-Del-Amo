/**
 * XML de la factura 1.1.0 (H26) y de la nota de crédito 1.1.0 (H27) del SRI
 * (docs/22 §3.5). Puro y sin dependencias: lo usan la Edge Function (Deno) y
 * las pruebas (Node), que lo validan contra los XSD oficiales de `xsd/`.
 * Los montos ya vienen calculados por la base (`prepare_invoice` e
 * `issue_credit_note`): aquí solo se escriben en el orden que exige el
 * esquema.
 */

/** Lo que la base entrega para armar el XML (`invoice_for_signing`). */
export interface InvoiceForXml {
  environment: number;
  /** 01 factura (por omisión) o 04 nota de crédito. */
  doc_type?: string;
  access_key: string;
  establishment_code: string;
  emission_point_code: string;
  sequential: number;
  issue_date: string;
  issuer: {
    ruc: string;
    legal_name: string;
    trade_name: string | null;
    head_office_address: string;
    establishment_address: string;
    keeps_books: boolean;
    rimpe_legend: string | null;
    special_taxpayer: string | null;
    withholding_agent: string | null;
    provider_ruc: string | null;
  };
  buyer_id_type: string;
  buyer_id: string;
  buyer_name: string;
  buyer_address: string | null;
  buyer_email: string | null;
  subtotal: number;
  total_discount: number;
  tip: number;
  total: number;
  payment_code: string;
  /**
   * 6.1 B: varias formas de pago, que suman el total (la cuenta de una
   * reserva: lo que pagó el anticipo y lo de ahora). Sin ellas, una sola.
   */
  payments?: { code: string; total: number }[] | null;
  /** Nota de crédito: la factura que modifica (`000-000-000000000`), su fecha y el motivo. */
  modified_number?: string | null;
  modified_issue_date?: string | null;
  reason?: string | null;
  totals_by_rate: { code: string; rate: number; base: number; value: number }[];
  lines: {
    main_code: string;
    description: string;
    quantity: number;
    unit_price: number;
    discount: number;
    subtotal: number;
    tax_code: string;
    rate_code: string;
    rate: number;
    tax_base: number;
    tax_value: number;
  }[];
}

/** Escapa lo que el XML no admite suelto (el `&` rompe el comprobante, error 35). */
export function escapeXml(value: string): string {
  return (
    value
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&apos;")
      // Caracteres de control que XML 1.0 no admite.
      .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, "")
  );
}

const money = (n: number) => Number(n).toFixed(2);
const six = (n: number) => Number(n).toFixed(6);

/** `AAAA-MM-DD` → `dd/mm/aaaa`, como pide el SRI. */
export function sriDate(dateKey: string): string {
  const [y, m, d] = dateKey.slice(0, 10).split("-");
  return `${d}/${m}/${y}`;
}

/** Un elemento con texto, o nada si el valor no existe. */
function el(name: string, value: string | number | null | undefined): string {
  if (value === null || value === undefined || value === "") return "";
  return `<${name}>${escapeXml(String(value))}</${name}>`;
}

/** Las formas de pago de la factura: las que trae la base o una por el total. */
export function paymentsOf(inv: InvoiceForXml): { code: string; total: number }[] {
  return inv.payments && inv.payments.length > 0
    ? inv.payments
    : [{ code: inv.payment_code, total: inv.total }];
}

/** Nombre de cada comprobante (asunto del correo, título del RIDE). */
export const DOC_NAMES: Record<string, string> = {
  "01": "Factura",
  "04": "Nota de crédito",
};

/** `infoTributaria`: igual en la factura y en la nota de crédito, cambia `codDoc`. */
function infoTributaria(inv: InvoiceForXml, codDoc: string): string {
  const i = inv.issuer;
  return (
    `<infoTributaria>` +
    `${el("ambiente", inv.environment)}${el("tipoEmision", 1)}` +
    `${el("razonSocial", i.legal_name)}${el("nombreComercial", i.trade_name)}` +
    `${el("ruc", i.ruc)}${el("claveAcceso", inv.access_key)}${el("codDoc", codDoc)}` +
    `${el("estab", inv.establishment_code)}${el("ptoEmi", inv.emission_point_code)}` +
    `${el("secuencial", String(inv.sequential).padStart(9, "0"))}` +
    `${el("dirMatriz", i.head_office_address)}${el("agenteRetencion", i.withholding_agent)}` +
    `${el("contribuyenteRimpe", i.rimpe_legend)}` +
    `</infoTributaria>`
  );
}

/** Los totales por tarifa (`totalImpuesto`, siempre IVA: código 2). */
function taxTotals(inv: InvoiceForXml): string {
  return inv.totals_by_rate
    .map(
      (t) =>
        `<totalImpuesto><codigo>2</codigo>${el("codigoPorcentaje", t.code)}` +
        `${el("baseImponible", money(t.base))}${el("valor", money(t.value))}</totalImpuesto>`
    )
    .join("");
}

/** Las líneas; la factura usa `codigoPrincipal` y la nota de crédito, `codigoInterno`. */
function details(inv: InvoiceForXml, codeTag: string): string {
  return inv.lines
    .map(
      (l) =>
        `<detalle>${el(codeTag, l.main_code)}${el("descripcion", l.description)}` +
        `${el("cantidad", six(l.quantity))}${el("precioUnitario", six(l.unit_price))}` +
        `${el("descuento", money(l.discount))}${el("precioTotalSinImpuesto", money(l.subtotal))}` +
        `<impuestos><impuesto>${el("codigo", l.tax_code)}${el("codigoPorcentaje", l.rate_code)}` +
        `${el("tarifa", money(l.rate))}${el("baseImponible", money(l.tax_base))}` +
        `${el("valor", money(l.tax_value))}</impuesto></impuestos></detalle>`
    )
    .join("");
}

/** Hasta 15 campos adicionales; nada de teléfono ni datos de más (docs/22 §3.5). */
function extraFields(inv: InvoiceForXml): string {
  const extra = [
    inv.buyer_email ? ["Email", inv.buyer_email] : null,
    inv.issuer.provider_ruc ? ["RUC Proveedor", inv.issuer.provider_ruc] : null,
  ]
    .filter((x): x is [string, string] => x !== null)
    .map(
      ([name, value]) =>
        `<campoAdicional nombre="${escapeXml(name)}">${escapeXml(value)}</campoAdicional>`
    )
    .join("");
  return extra ? `<infoAdicional>${extra}</infoAdicional>` : "";
}

/** Arma la factura 1.1.0 sin firmar: raíz `factura` con `id="comprobante"`. */
export function buildInvoiceXml(inv: InvoiceForXml): string {
  const i = inv.issuer;
  return (
    `<?xml version="1.0" encoding="UTF-8"?>` +
    `<factura id="comprobante" version="1.1.0">` +
    infoTributaria(inv, "01") +
    `<infoFactura>` +
    `${el("fechaEmision", sriDate(inv.issue_date))}${el("dirEstablecimiento", i.establishment_address)}` +
    `${el("contribuyenteEspecial", i.special_taxpayer)}` +
    `${el("obligadoContabilidad", i.keeps_books ? "SI" : "NO")}` +
    `${el("tipoIdentificacionComprador", inv.buyer_id_type)}` +
    `${el("razonSocialComprador", inv.buyer_name)}${el("identificacionComprador", inv.buyer_id)}` +
    `${el("direccionComprador", inv.buyer_address)}` +
    `${el("totalSinImpuestos", money(inv.subtotal))}${el("totalDescuento", money(inv.total_discount))}` +
    `<totalConImpuestos>${taxTotals(inv)}</totalConImpuestos>` +
    `${el("propina", money(inv.tip))}${el("importeTotal", money(inv.total))}${el("moneda", "DOLAR")}` +
    `<pagos>${paymentsOf(inv)
      .map((p) => `<pago>${el("formaPago", p.code)}${el("total", money(p.total))}</pago>`)
      .join("")}</pagos>` +
    `</infoFactura>` +
    `<detalles>${details(inv, "codigoPrincipal")}</detalles>` +
    extraFields(inv) +
    `</factura>`
  );
}

/**
 * Arma la nota de crédito 1.1.0 sin firmar (raíz `notaCredito`). Modifica una
 * factura (`codDocModificado` 01) por el total sin propina: el esquema no
 * tiene ese campo. No hay forma de pago.
 */
export function buildCreditNoteXml(inv: InvoiceForXml): string {
  const i = inv.issuer;
  if (!inv.modified_number || !inv.modified_issue_date || !inv.reason)
    throw new Error("La nota de crédito necesita la factura que modifica y su motivo.");
  return (
    `<?xml version="1.0" encoding="UTF-8"?>` +
    `<notaCredito id="comprobante" version="1.1.0">` +
    infoTributaria(inv, "04") +
    `<infoNotaCredito>` +
    `${el("fechaEmision", sriDate(inv.issue_date))}${el("dirEstablecimiento", i.establishment_address)}` +
    `${el("tipoIdentificacionComprador", inv.buyer_id_type)}` +
    `${el("razonSocialComprador", inv.buyer_name)}${el("identificacionComprador", inv.buyer_id)}` +
    `${el("contribuyenteEspecial", i.special_taxpayer)}` +
    `${el("obligadoContabilidad", i.keeps_books ? "SI" : "NO")}` +
    `${el("codDocModificado", "01")}${el("numDocModificado", inv.modified_number)}` +
    `${el("fechaEmisionDocSustento", sriDate(inv.modified_issue_date))}` +
    `${el("totalSinImpuestos", money(inv.subtotal))}${el("valorModificacion", money(inv.total))}` +
    `${el("moneda", "DOLAR")}` +
    `<totalConImpuestos>${taxTotals(inv)}</totalConImpuestos>` +
    `${el("motivo", inv.reason)}` +
    `</infoNotaCredito>` +
    `<detalles>${details(inv, "codigoInterno")}</detalles>` +
    extraFields(inv) +
    `</notaCredito>`
  );
}

/** El XML que corresponde al comprobante (factura o nota de crédito). */
export function buildDocumentXml(inv: InvoiceForXml): string {
  return inv.doc_type === "04" ? buildCreditNoteXml(inv) : buildInvoiceXml(inv);
}
