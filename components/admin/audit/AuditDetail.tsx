import { getTranslations } from "next-intl/server";
import {
  auditAllergenChange,
  auditDetailParts,
  auditPaymentOptionKey,
  auditPermissionChange,
  auditTargetName,
  type AuditPiece,
  type AuditRow,
} from "@/lib/audit-pure";
import { auditInvoiceTarget, auditTargetKey } from "@/lib/audit-target-pure";
import { auditReasonCode } from "@/lib/order-reasons-pure";

/**
 * Qué dice cada fila de la bitácora (G02b): los trozos de `detail` con
 * nombres y textos traducidos en vez de códigos. Componente de servidor:
 * `admin.management` llega a `audit.*` y a `branches.statuses.*`.
 */
export async function AuditDetail({
  action,
  detail,
}: {
  action: string;
  detail: Record<string, unknown>;
}) {
  const parts = auditDetailParts(action, detail);
  // 3.4: el motivo de la lista (revertir un cobro) con su texto del panel.
  const code = auditReasonCode(detail);
  const reasons = code ? await getTranslations("admin.orders.reasons") : null;
  const reasonText = code && reasons?.has(code) ? reasons(code) : null;
  const allergenText = await allergenChangeText(action, detail);
  const permissionTexts = await permissionChangeTexts(action, detail);
  if (
    parts.length === 0 &&
    !reasonText &&
    !allergenText &&
    permissionTexts.length === 0
  ) {
    return null;
  }
  const t = await getTranslations("admin.management");
  const piece = (p: AuditPiece) => ("text" in p ? p.text : t(p.key, p.values));
  return (
    <>
      {reasonText && <span className="text-ojo-cream/70"> · {reasonText}</span>}
      {allergenText && <span className="text-ojo-cream/70"> · {allergenText}</span>}
      {permissionTexts.map((text) => (
        <span key={text} className="text-ojo-cream/70">
          {" "}
          · {text}
        </span>
      ))}
      {parts.map((part) => {
        const text = part.map(piece).join(" ");
        return (
          <span key={text} className="text-ojo-cream/70">
            {" "}
            · {text}
          </span>
        );
      })}
    </>
  );
}

/** F-54: «Gluten, Huevo → Gluten», con el nombre de cada alérgeno en el idioma del panel. */
async function allergenChangeText(
  action: string,
  detail: Record<string, unknown>
): Promise<string | null> {
  const change = auditAllergenChange(action, detail);
  if (!change) return null;
  const names = await getTranslations("allergens");
  const t = await getTranslations("admin.management.audit");
  const list = (codes: string[]) =>
    codes.length
      ? codes.map((c) => (names.has(c) ? names(c) : c)).join(", ")
      : t("allergens_none");
  return `${list(change.before)} → ${list(change.after)}`;
}

/**
 * F-323: «Permisos agregados: Ver pedidos · Permisos quitados: …», con el
 * nombre de cada permiso en el idioma del panel (el código si no tiene).
 */
async function permissionChangeTexts(
  action: string,
  detail: Record<string, unknown>
): Promise<string[]> {
  const change = auditPermissionChange(action, detail);
  if (!change) return [];
  const names = await getTranslations("admin.permissions.keys");
  const t = await getTranslations("admin.management.audit");
  const list = (keys: string[]) =>
    keys.map((k) => (names.has(k) ? names(k) : k)).join(", ");
  return [
    ...(change.added.length
      ? [t("permissions_added", { list: list(change.added) })]
      : []),
    ...(change.removed.length
      ? [t("permissions_removed", { list: list(change.removed) })]
      : []),
  ];
}

/**
 * Sobre qué fue la acción: el nombre que la base guardó en `detail` (el
 * identificador queda en `title`), el nombre traducido de una forma de pago
 * de la web (1.7) o de una automatización (2.5); desde D110 también el de un
 * módulo, una corrida de la conservación, una cuenta del sistema, el número
 * de una factura y el nombre de una sucursal (`label`, buscado por
 * `lib/audit.ts`). Si no hay, el id o el tipo, como antes.
 */
export async function AuditTarget({ row, label }: { row: AuditRow; label?: string }) {
  const name = auditTargetName(row.detail) ?? auditInvoiceTarget(row) ?? label;
  if (name) {
    return <span title={row.target_id ?? undefined}>{name}</span>;
  }
  const target = auditTargetKey(row);
  if (target) {
    const t = await getTranslations("admin");
    if (t.has(target.key)) {
      return (
        <span title={row.target_id ?? undefined}>{t(target.key, target.values)}</span>
      );
    }
  }
  const optionKey = auditPaymentOptionKey(row);
  if (optionKey) {
    const t = await getTranslations("admin.config.payments.options");
    return <span title={row.target_id ?? undefined}>{t(optionKey)}</span>;
  }
  if (row.target_type === "cron_job" && row.target_id) {
    const t = await getTranslations("admin.config.automations.jobs");
    const key = `${row.target_id}.title`;
    if (t.has(key)) return <span title={row.target_id}>{t(key)}</span>;
  }
  return <>{row.target_id ?? row.target_type ?? ""}</>;
}
