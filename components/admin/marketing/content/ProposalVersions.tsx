"use client";

import { useEffect, useId, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import Dialog from "@/components/ui/Dialog";
import { BUTTON } from "@/components/admin/branches/ui";
import {
  PROPOSAL_FIELDS,
  SCRIPT_FIELDS,
  versionChanges,
  type ProposalVersion,
} from "@/lib/content-history-pure";
import { loadProposalVersions } from "@/lib/services/content";
import { formatDate } from "@/lib/utils";

type Load =
  | { state: "loading" }
  | { state: "failed" }
  | { state: "ready"; versions: ProposalVersion[] };

/** Un valor guardado en una versión, como texto para leerlo (las escenas, una por línea; el plato, por su nombre). */
function shown(field: string, value: unknown, dishes: Map<string, string>): string {
  if (value == null || value === "") return "—";
  if (field === "menu_item_id") return dishes.get(String(value)) ?? String(value);
  if (field === "scenes" && Array.isArray(value))
    return value
      .map(
        (s: { from_s?: number; to_s?: number; shot?: string }) =>
          `${s.from_s}–${s.to_s} s · ${s.shot ?? ""}`
      )
      .join("\n");
  // B8.4: cada prompt de imagen con su escena (desde 1, como en el editor).
  if (field === "image_prompts" && Array.isArray(value))
    return value
      .map(
        (img: { scene_index?: number; prompt?: string }) =>
          `${(img.scene_index ?? 0) + 1}: ${img.prompt ?? ""}`
      )
      .join("\n");
  if (Array.isArray(value)) return value.join(" ");
  return String(value);
}

/**
 * Las versiones de una propuesta y de su guion (B8.3): quién escribió cada
 * una (la IA o el equipo), cuándo, qué cambió y la foto completa. Se leen al
 * abrir (solo el dueño las ve; `proposal_versions` con RLS).
 */
export default function ProposalVersions({
  proposalId,
  title,
  dishes,
  open,
  onClose,
}: {
  proposalId: string;
  title: string;
  dishes: { id: string; name: string }[];
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.content");
  const locale = useLocale();
  const titleId = useId();
  const [load, setLoad] = useState<Load>({ state: "loading" });
  const dishNames = new Map(dishes.map((d) => [d.id, d.name]));

  useEffect(() => {
    if (!open) return;
    let alive = true;
    void loadProposalVersions(proposalId).then(({ versions, error }) => {
      if (alive) setLoad(error ? { state: "failed" } : { state: "ready", versions });
    });
    return () => {
      alive = false;
    };
  }, [open, proposalId]);

  const section = (kind: "proposal" | "script", fields: readonly string[]) => {
    if (load.state !== "ready") return null;
    const list = load.versions.filter((v) => v.kind === kind);
    if (!list.length) return null;
    return (
      <section className="space-y-2">
        <h3 className="text-[10px] tracking-widest uppercase text-ojo-gold">
          {t(`versions.${kind}`)}
        </h3>
        <ol className="space-y-2">
          {list.map((v, i) => {
            const changed = versionChanges(
              list[i - 1]?.content ?? null,
              v.content,
              fields
            );
            return (
              <li
                key={v.version}
                className="rounded-2xl border border-ojo-line/70 p-3 space-y-1"
                data-testid={`version-${kind}-${v.version}`}
              >
                <p className="text-xs text-ojo-cream">
                  {t("versions.item", {
                    version: v.version,
                    author: t(`versions.author_${v.author}`),
                    when: formatDate(v.created_at, locale),
                  })}
                </p>
                {changed.length > 0 && (
                  <p className="text-xs text-ojo-gold">
                    {t("versions.changed", {
                      fields: changed.map((f) => t(`field.${f}`)).join(", "),
                    })}
                  </p>
                )}
                <details className="text-xs text-ojo-cream/75">
                  <summary className="cursor-pointer text-ojo-muted">
                    {t("versions.content")}
                  </summary>
                  <dl className="mt-1 space-y-1">
                    {fields.map((f) => (
                      <div key={f}>
                        <dt className="text-ojo-muted">{t(`field.${f}`)}</dt>
                        <dd className="whitespace-pre-line">
                          {shown(f, v.content[f], dishNames)}
                        </dd>
                      </div>
                    ))}
                  </dl>
                </details>
              </li>
            );
          })}
        </ol>
      </section>
    );
  };

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-xl card-elevated rounded-3xl p-5 md:p-6 space-y-3"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("versions.title", { title })}
      </h2>
      {load.state === "loading" && (
        <p className="text-sm text-ojo-muted">{t("versions.loading")}</p>
      )}
      {load.state === "failed" && (
        <p className="text-sm text-ojo-ember">{t("versions.failed")}</p>
      )}
      {load.state === "ready" && load.versions.length === 0 && (
        <p className="text-sm text-ojo-cream/70" data-testid="versions-empty">
          {t("versions.empty")}
        </p>
      )}
      {section("proposal", PROPOSAL_FIELDS)}
      {section("script", SCRIPT_FIELDS)}
      <div className="flex justify-end pt-1">
        <button type="button" onClick={onClose} className={BUTTON}>
          {t("versions.close")}
        </button>
      </div>
    </Dialog>
  );
}
