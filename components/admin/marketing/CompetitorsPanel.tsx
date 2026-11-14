"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Archive, ArchiveRestore, Loader2, Plus } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { PLATFORMS, type Competitor, type Platform } from "@/lib/competition-pure";
import {
  addCompetitor,
  archiveCompetitor,
  setCompetitorActive,
  type WriteAction,
} from "@/lib/services/competition";
import { useConfirm } from "@/lib/use-confirm";
import ConfigField from "@/components/admin/config/ConfigField";

const EMPTY = { name: "", platform: "instagram" as Platform, handle: "", is_own: false };

/**
 * Cuentas vigiladas (H21): las de la competencia y las propias. Solo
 * nombre, red y usuario públicos de la marca; nunca datos de personas.
 * R6b-2: una cuenta no se borra; se archiva (deja de seguirse y de verse,
 * sus publicaciones se guardan) y se restaura desde «Archivadas».
 */
export default function CompetitorsPanel({ competitors }: { competitors: Competitor[] }) {
  const t = useTranslations("admin.competition");
  const router = useRouter();
  const ask = useConfirm();
  const [v, setV] = useState(EMPTY);
  const [busy, setBusy] = useState(false);

  async function run(action: WriteAction, success: string) {
    setBusy(true);
    const { error } = await action();
    setBusy(false);
    if (error) {
      toast.error(friendlyError(error));
      return false;
    }
    toast.success(success);
    router.refresh();
    return true;
  }

  async function add(e: React.FormEvent) {
    e.preventDefault();
    if (
      await run(() => addCompetitor(v), t("competitor_saved", { name: v.name.trim() }))
    ) {
      setV(EMPTY);
    }
  }

  async function archive(c: Competitor) {
    if (!(await ask({ message: t("confirm_archive", { name: c.name }), danger: true })))
      return;
    await run(() => archiveCompetitor(c.id, true), t("archived_done"));
  }

  const current = competitors.filter((c) => !c.archived_at);
  const archived = competitors.filter((c) => !!c.archived_at);

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("accounts_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("accounts_hint")}</p>
      </div>
      {current.length > 0 && (
        <ul className="divide-y divide-ojo-line/60" data-testid="competitors-list">
          {current.map((c) => (
            <li key={c.id} className="flex items-center justify-between gap-3 py-2.5">
              <div className="min-w-0">
                <p className="text-sm text-ojo-cream">
                  {c.name}
                  {c.is_own && (
                    <span className="ml-2 text-xs text-ojo-gold">{t("own")}</span>
                  )}
                </p>
                <p className="text-xs text-ojo-muted">
                  {t(`labels.platform.${c.platform}`)} · @{c.handle} ·{" "}
                  {c.active ? t("active") : t("inactive")}
                </p>
              </div>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    run(() => setCompetitorActive(c.id, !c.active), t("saved"))
                  }
                  className="rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50"
                >
                  {c.active ? t("pause") : t("resume")}
                </button>
                <button
                  type="button"
                  disabled={busy}
                  aria-label={t("archive_competitor", { name: c.name })}
                  onClick={() => void archive(c)}
                  className="text-ojo-muted hover:text-ojo-ember disabled:opacity-50"
                >
                  <Archive className="w-4 h-4" />
                </button>
              </div>
            </li>
          ))}
        </ul>
      )}
      {archived.length > 0 && (
        <details className="text-sm" data-testid="competitors-archived">
          <summary className="cursor-pointer text-xs text-ojo-cream/70">
            {t("archived_title", { count: archived.length })}
          </summary>
          <ul className="mt-2 divide-y divide-ojo-line/60">
            {archived.map((c) => (
              <li key={c.id} className="flex items-center justify-between gap-3 py-2">
                <span className="text-ojo-cream/70">
                  {c.name} · {t(`labels.platform.${c.platform}`)} · @{c.handle}
                </span>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    run(() => archiveCompetitor(c.id, false), t("restored_done"))
                  }
                  className="inline-flex items-center gap-1 text-xs text-ojo-cream/70 hover:text-ojo-gold disabled:opacity-50"
                >
                  <ArchiveRestore className="w-4 h-4" aria-hidden />
                  {t("restore")}
                </button>
              </li>
            ))}
          </ul>
        </details>
      )}
      <form
        onSubmit={add}
        className="grid gap-3 sm:grid-cols-[1fr_9rem_1fr_auto] items-end"
      >
        <ConfigField
          id="competitor-name"
          label={t("name")}
          required
          maxLength={120}
          value={v.name}
          onChange={(name) => setV((d) => ({ ...d, name }))}
        />
        <label className="block">
          <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
            {t("platform")}
          </span>
          <select
            value={v.platform}
            onChange={(e) =>
              setV((d) => ({ ...d, platform: e.target.value as Platform }))
            }
            className="w-full h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm"
          >
            {PLATFORMS.map((p) => (
              <option key={p} value={p} className="bg-ojo-charcoal">
                {t(`labels.platform.${p}`)}
              </option>
            ))}
          </select>
        </label>
        <ConfigField
          id="competitor-handle"
          label={t("handle")}
          required
          maxLength={120}
          value={v.handle}
          onChange={(handle) => setV((d) => ({ ...d, handle }))}
        />
        <button
          type="submit"
          disabled={busy}
          className="h-11 inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 text-sm font-medium disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Plus className="w-4 h-4" />
          )}
          {t("add_account")}
        </button>
        <label className="sm:col-span-4 flex items-center gap-2 text-xs text-ojo-cream/75 cursor-pointer">
          <input
            type="checkbox"
            checked={v.is_own}
            onChange={(e) => setV((d) => ({ ...d, is_own: e.target.checked }))}
            className="accent-ojo-gold w-4 h-4"
          />
          {t("is_own")}
        </label>
      </form>
    </section>
  );
}
