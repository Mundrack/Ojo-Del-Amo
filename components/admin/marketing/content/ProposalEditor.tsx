"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import type { ContentProposal } from "@/lib/content-pure";
import {
  FIELD_MAX,
  PROPOSAL_EFFORTS,
  PROPOSAL_FORMATS,
  proposalEditPayload,
  proposalForm,
  type ProposalField,
  type ProposalForm,
} from "@/lib/content-history-pure";
import { editProposal } from "@/lib/services/content";
import { cn } from "@/lib/utils";

/** La clase de los campos fija la altura; un área de texto crece con sus filas. */
const AREA = cn(FIELD, "h-auto py-2");

/** Los campos de texto del editor y si llevan varias líneas. */
const TEXTS: {
  field: Exclude<ProposalField, "format" | "effort" | "menu_item_id">;
  rows?: number;
}[] = [
  { field: "title" },
  { field: "hook", rows: 2 },
  { field: "script_outline", rows: 5 },
  { field: "best_time" },
  { field: "why", rows: 4 },
  // D85: el texto listo para pegar en la red.
  { field: "post_text", rows: 6 },
];

/**
 * Corregir una propuesta (B8.3): título, formato, gancho, guion resumido,
 * horario, esfuerzo, plato, porqué y, desde D85, el texto listo para pegar
 * en la red (las redes no se corrigen aquí). Se manda solo lo que cambió y la
 * versión a la vista; la base guarda la versión nueva (la de la IA no se
 * pierde), lo anota en la bitácora y rechaza una edición vieja con su
 * mensaje.
 */
export default function ProposalEditor({
  proposal,
  dishes,
  open,
  onClose,
}: {
  proposal: ContentProposal;
  dishes: { id: string; name: string }[];
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.content");
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  const baseId = useId();
  const [before] = useState(() => proposalForm(proposal));
  const [form, setForm] = useState<ProposalForm>(before);
  const set = (field: ProposalField, value: string) =>
    setForm((f) => ({ ...f, [field]: value }));
  // Cancelar deja el formulario como estaba (quien lo abre lo vuelve a montar con cada versión).
  const close = () => {
    setForm(before);
    onClose();
  };

  async function save() {
    const { fields, p } = proposalEditPayload(before, form, proposal.version);
    if (!fields.length) {
      toast.message(t("edit.no_changes"));
      return close();
    }
    const done = await run(editProposal(proposal.id, p));
    if (!done?.ok) return;
    toast.success(t("edit.saved", { version: Number(done.version) }));
    onClose();
  }

  const select = (
    field: "format" | "effort" | "menu_item_id",
    empty: string,
    options: { value: string; label: string }[]
  ) => (
    <label className="block space-y-1" htmlFor={`${baseId}-${field}`}>
      <span className={LABEL}>{t(`field.${field}`)}</span>
      <select
        id={`${baseId}-${field}`}
        value={form[field]}
        onChange={(e) => set(field, e.target.value)}
        className={FIELD}
        data-testid={`edit-${field}`}
      >
        <option value="">{empty}</option>
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
    </label>
  );

  return (
    <Dialog
      open={open}
      onClose={close}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-xl card-elevated rounded-3xl p-5 md:p-6 space-y-3"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("edit.title")}
      </h2>
      <p className="text-xs text-ojo-muted">{t("edit.hint")}</p>
      {TEXTS.map(({ field, rows }) => (
        <label key={field} className="block space-y-1" htmlFor={`${baseId}-${field}`}>
          <span className={LABEL}>{t(`field.${field}`)}</span>
          {rows ? (
            <textarea
              id={`${baseId}-${field}`}
              rows={rows}
              value={form[field]}
              maxLength={FIELD_MAX[field]}
              onChange={(e) => set(field, e.target.value)}
              className={AREA}
              data-testid={`edit-${field}`}
            />
          ) : (
            <input
              id={`${baseId}-${field}`}
              value={form[field]}
              maxLength={FIELD_MAX[field]}
              required={field === "title"}
              onChange={(e) => set(field, e.target.value)}
              className={FIELD}
              data-testid={`edit-${field}`}
            />
          )}
          {field === "script_outline" && (
            <span className="text-[11px] text-ojo-muted">{t("edit.outline_hint")}</span>
          )}
          {field === "post_text" && (
            <span className="text-[11px] text-ojo-muted">{t("edit.post_text_hint")}</span>
          )}
        </label>
      ))}
      <div className="grid gap-3 sm:grid-cols-3">
        {select(
          "format",
          t("edit.no_format"),
          PROPOSAL_FORMATS.map((f) => ({ value: f, label: t(`format_option.${f}`) }))
        )}
        {select(
          "effort",
          t("edit.no_effort"),
          PROPOSAL_EFFORTS.map((e) => ({ value: e, label: t(`effort_option.${e}`) }))
        )}
        {select(
          "menu_item_id",
          t("edit.no_dish"),
          dishes.map((d) => ({ value: d.id, label: d.name }))
        )}
      </div>
      <div className="flex flex-wrap justify-end gap-2 pt-1">
        <button type="button" onClick={close} className={BUTTON}>
          {t("edit.cancel")}
        </button>
        <button
          type="button"
          disabled={busy || !form.title.trim()}
          onClick={() => void save()}
          className={PRIMARY}
          data-testid="edit-save"
        >
          {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />}
          {t("edit.save")}
        </button>
      </div>
    </Dialog>
  );
}
