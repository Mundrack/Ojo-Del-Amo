"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save, Store } from "lucide-react";
import { toast } from "sonner";
import type { Json } from "@/lib/database.types";
import { saveBranch, saveBranchStrong } from "@/lib/services/branches";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import {
  BRANCH_STATUSES,
  type Branch,
  type BranchStatus,
  type CashRegister,
  type LegalEntity,
  type OrgTreeNode,
} from "@/lib/branches-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/accounting/ui";
import { GOLD } from "@/components/admin/branches/ui";
import RegisterChips from "@/components/admin/branches/RegisterChips";
import BranchLocation from "@/components/admin/branches/BranchLocation";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import { cn } from "@/lib/utils";

/** Estados que dejan de atender: se preguntan antes de guardar (G02b). */
const CLOSING_STATUSES: BranchStatus[] = ["closed", "temporarily_closed"];

/**
 * Una sucursal (G02): sus datos y su estado (la principal no se cierra), con
 * pregunta antes de cerrarla (G02b), y desde 6.1 sus mesas, si recibe
 * pedidos de la web (la principal, siempre) y su punto en el mapa
 * (`BranchLocation`, 22-oct); sus cajas van en `RegisterChips`. La base
 * valida y registra cada cambio en la bitácora. Desde B9.1 (S15), moverla a
 * otra entidad legal pide la contraseña, el código de la app y el motivo: la
 * base responde reauth_required y se abre el cuadro.
 */
export default function BranchCard({
  branch,
  registers,
  entities,
  tree,
  multiEnabled,
}: {
  branch: Branch;
  registers: CashRegister[];
  entities: LegalEntity[];
  tree: OrgTreeNode[];
  multiEnabled: boolean;
}) {
  const t = useTranslations("admin.management.branches");
  const ask = useConfirm();
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [pending, setPending] = useState<{ [key: string]: Json } | null>(null);

  async function submit(d: FormData) {
    const status = BRANCH_STATUSES.find((s) => s === d.get("status")) ?? branch.status;
    if (
      status !== branch.status &&
      CLOSING_STATUSES.includes(status) &&
      !(await ask({
        message: t("confirm_close_branch", {
          name: branch.name,
          status: t(`statuses.${status}`),
        }),
        okLabel: t("save_branch"),
      }))
    )
      return;
    const payload: { [key: string]: Json } = {
      id: branch.id,
      name: String(d.get("name") ?? ""),
      address: String(d.get("address") ?? ""),
      city: String(d.get("city") ?? ""),
      status,
      // 6.1: la base revisa que sean de 1 a 200 y que la principal siga en la web.
      table_count: Number(d.get("table_count")),
      web_orders: branch.is_default || d.get("web_orders") === "on",
      legal_entity_id: String(d.get("legal_entity_id") ?? branch.legal_entity_id),
      // Con Sucursales apagado no hay control de nivel: la clave no se manda
      // (ausente = «no cambiar»), para no soltar la sucursal de su nivel.
      ...(multiEnabled
        ? { org_unit_id: String(d.get("org_unit_id") ?? "") || null }
        : {}),
    };
    const result = await run(saveBranch(payload), t("saved"), {
      handled: needsStrongAuth,
    });
    if (needsStrongAuth(result)) setPending(payload);
  }

  return (
    <li
      className="rounded-2xl border border-ojo-line/70 p-4 space-y-4"
      data-testid="branch-card"
    >
      <p className="flex items-center gap-2 text-sm text-ojo-cream">
        <Store className="w-4 h-4 text-ojo-gold" aria-hidden />
        <span className="font-medium">{branch.name}</span>
        <span className="text-[11px] text-ojo-cream/70">
          · {t(`statuses.${branch.status}`)}
        </span>
        {branch.is_default && (
          <span className="text-[11px] text-ojo-gold">· {t("main_branch")}</span>
        )}
      </p>
      <form
        className="grid gap-3 sm:grid-cols-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          void submit(new FormData(ev.currentTarget));
        }}
      >
        <input
          name="name"
          required
          maxLength={120}
          defaultValue={branch.name}
          className={FIELD}
          aria-label={t("name")}
        />
        <select
          name="status"
          defaultValue={branch.status}
          disabled={branch.is_default}
          className={FIELD}
          aria-label={t("status")}
        >
          {BRANCH_STATUSES.map((s) => (
            <option key={s} value={s}>
              {t(`statuses.${s}`)}
            </option>
          ))}
        </select>
        <input
          name="address"
          maxLength={200}
          defaultValue={branch.address ?? ""}
          placeholder={t("address")}
          className={FIELD}
          aria-label={t("address")}
        />
        <input
          name="city"
          maxLength={80}
          defaultValue={branch.city ?? ""}
          placeholder={t("city")}
          className={FIELD}
          aria-label={t("city")}
        />
        <label className="flex items-center gap-2 text-sm text-ojo-cream/80">
          <span className="flex-none">{t("tables")}</span>
          <input
            name="table_count"
            type="number"
            required
            min={1}
            max={200}
            defaultValue={branch.table_count}
            className={FIELD}
            data-testid="branch-tables"
          />
        </label>
        <label className="flex items-center gap-2 text-sm text-ojo-cream/80">
          <input
            name="web_orders"
            type="checkbox"
            defaultChecked={branch.web_orders || branch.is_default}
            disabled={branch.is_default}
            className="h-4 w-4 flex-none accent-ojo-gold"
            data-testid="branch-web-orders"
          />
          <span>{branch.is_default ? t("web_orders_main") : t("web_orders")}</span>
        </label>
        {multiEnabled && (
          <>
            <select
              name="legal_entity_id"
              defaultValue={branch.legal_entity_id}
              className={FIELD}
              aria-label={t("entity")}
            >
              {entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
            <select
              name="org_unit_id"
              defaultValue={branch.org_unit_id ?? ""}
              className={FIELD}
              aria-label={t("org_unit")}
            >
              <option value="">{t("no_unit")}</option>
              {tree.map((u) => (
                <option key={u.id} value={u.id}>
                  {"— ".repeat(u.depth)}
                  {u.name}
                </option>
              ))}
            </select>
          </>
        )}
        <button
          type="submit"
          disabled={busy || pending !== null}
          className={cn(GOLD, "sm:col-span-2")}
        >
          {busy ? (
            <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
          ) : (
            <Save className="w-3.5 h-3.5" aria-hidden />
          )}
          {t("save_branch")}
        </button>
      </form>
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_move_title")}
          summary={t("strong_move_summary")}
          confirmLabel={t("save_branch")}
          run={({ reason, credentials }) =>
            saveBranchStrong({ ...pending, reason }, credentials)
          }
          onDone={() => {
            toast.success(t("saved"));
            router.refresh();
          }}
        />
      )}
      <BranchLocation branch={branch} />
      <RegisterChips branchId={branch.id} registers={registers} />
    </li>
  );
}
