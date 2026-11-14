"use client";

import { useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Archive, ArchiveRestore, Bookmark, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { archiveSavedQuery, saveExplorerQuery } from "@/lib/services/saved-queries";
import {
  savedQueryParams,
  type ExplorerQuery,
  type SavedQuery,
} from "@/lib/explorer-pure";
import type { MarketingFilters } from "@/lib/marketing-pure";

const NAME_MAX = 80;
const PATH = "/admin/marketing/explorador";

/**
 * Consultas guardadas del explorador (H12): guardar la consulta actual con
 * un nombre (`mkt_save_query`, que la valida en la base) y abrir o archivar
 * las ya guardadas (R6b-2: no se borran; `mkt_archive_query`). Las
 * archivadas quedan plegadas al final y se restauran.
 */
export default function SavedQueries({
  saved,
  filters,
  query,
}: {
  saved: SavedQuery[];
  filters: MarketingFilters;
  query: ExplorerQuery;
}) {
  const te = useTranslations("admin.marketing.explorer");
  const router = useRouter();
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    const trimmed = name.trim();
    if (!trimmed) return toast.error(te("name_required"));
    setBusy(true);
    const { result, error } = await saveExplorerQuery(trimmed, filters, query);
    setBusy(false);
    if (error || !result?.ok) {
      return toast.error(result && !result.ok ? result.message : friendlyError(error));
    }
    setName("");
    toast.success(te("saved"));
    router.refresh();
  }

  async function archive(id: string, archived: boolean) {
    setBusy(true);
    const { result, error } = await archiveSavedQuery(id, archived);
    setBusy(false);
    if (error || !result?.ok) {
      return toast.error(result && !result.ok ? result.message : friendlyError(error));
    }
    toast.success(te(archived ? "archived_done" : "restored_done"));
    router.refresh();
  }

  const active = saved.filter((s) => !s.archived_at);
  const archived = saved.filter((s) => !!s.archived_at);

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="saved-queries">
      <h2 className="font-display text-xl text-ojo-cream">{te("saved_title")}</h2>
      <form onSubmit={save} className="mt-4 flex flex-wrap items-end gap-2">
        <div className="flex-1 min-w-[12rem]">
          <label
            htmlFor="saved-name"
            className="block text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1"
          >
            {te("save_label")}
          </label>
          <input
            id="saved-name"
            value={name}
            maxLength={NAME_MAX}
            onChange={(e) => setName(e.target.value)}
            placeholder={te("save_placeholder")}
            className="w-full rounded-xl border border-ojo-line bg-transparent px-3 py-2 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none"
          />
        </div>
        <button
          type="submit"
          disabled={busy}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
          ) : (
            <Bookmark className="w-4 h-4" aria-hidden />
          )}
          {te("save")}
        </button>
      </form>
      {active.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{te("saved_empty")}</p>
      ) : (
        <ul className="mt-4 divide-y divide-ojo-line/60 text-sm">
          {active.map((s) => (
            <li key={s.id} className="flex items-center justify-between gap-3 py-2">
              <Link
                href={`${PATH}?${savedQueryParams(s).toString()}`}
                className="text-ojo-cream hover:text-ojo-gold"
              >
                {s.name}
              </Link>
              <button
                type="button"
                onClick={() => void archive(s.id, true)}
                disabled={busy}
                aria-label={`${te("archive")}: ${s.name}`}
                className="inline-flex items-center gap-1 text-xs text-ojo-cream/70 hover:text-ojo-warn disabled:opacity-50"
              >
                <Archive className="w-4 h-4" aria-hidden />
                {te("archive")}
              </button>
            </li>
          ))}
        </ul>
      )}
      {archived.length > 0 && (
        <details className="mt-4 text-sm" data-testid="saved-queries-archived">
          <summary className="cursor-pointer text-xs text-ojo-cream/70">
            {te("archived_title", { count: archived.length })}
          </summary>
          <ul className="mt-2 divide-y divide-ojo-line/60">
            {archived.map((s) => (
              <li key={s.id} className="flex items-center justify-between gap-3 py-2">
                <span className="text-ojo-cream/70">{s.name}</span>
                <button
                  type="button"
                  onClick={() => void archive(s.id, false)}
                  disabled={busy}
                  aria-label={`${te("restore")}: ${s.name}`}
                  className="inline-flex items-center gap-1 text-xs text-ojo-cream/70 hover:text-ojo-gold disabled:opacity-50"
                >
                  <ArchiveRestore className="w-4 h-4" aria-hidden />
                  {te("restore")}
                </button>
              </li>
            ))}
          </ul>
        </details>
      )}
    </section>
  );
}
