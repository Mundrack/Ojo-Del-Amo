"use client";

import { useId } from "react";
import { Plus, X, Loader2 } from "lucide-react";
import { useTranslations } from "next-intl";
import Dialog from "@/components/ui/Dialog";
import type { MenuItem } from "@/lib/types";
import MenuItemFormFields from "./MenuItemFormFields";
import MenuItemComponentsEditor from "./MenuItemComponentsEditor";
import ModelUploadField from "./ModelUploadField";
import { useMenuItemEditor } from "./use-menu-item-editor";

type Mode = "create" | "edit";

/**
 * Crear o editar un plato. H28 lo partió: los campos viven en
 * `MenuItemFormFields` y los ingredientes personalizables en
 * `MenuItemComponentsEditor`; el estado y el guardado (el plato, sus
 * alérgenos y después sus ingredientes; desde la fila 2.4 también la
 * traducción) en `useMenuItemEditor`. Aquí queda el marco del modal: desde
 * B9.4 el `Dialog` común (foco atrapado, Esc, fondo quieto y título
 * enlazado; regla F2).
 */
export default function MenuItemForm({
  mode = "create",
  item,
  trigger,
}: {
  mode?: Mode;
  item?: MenuItem;
  trigger?: React.ReactNode;
}) {
  const tt = useTranslations("admin.translate");
  const t = useTranslations("admin.menu.form");
  const editor = useMenuItemEditor(mode, item);
  const { open, saving, draft, opened } = editor;
  const titleId = useId();

  return (
    <>
      {trigger ? (
        <span onClick={editor.openEditor} className="inline-flex">
          {trigger}
        </span>
      ) : (
        <button
          onClick={editor.openEditor}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium transition-all"
        >
          <Plus className="w-4 h-4" /> {t("new")}
        </button>
      )}

      <Dialog
        open={open}
        onClose={editor.close}
        labelledBy={titleId}
        variant="sheet"
        // text-left: al editar, el cuadro vive dentro de la columna derecha
        // de la fila (text-right) y heredaba la alineación. Cabecera y pie
        // fijos: solo el medio se desplaza.
        panelClassName="w-full md:max-w-2xl text-left bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden"
      >
        <div className="flex items-center justify-between p-5 md:p-6 border-b border-ojo-line">
          <div>
            <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
              {t("kicker")}
            </p>
            <h2
              id={titleId}
              className="font-display text-xl md:text-2xl text-ojo-cream mt-1"
            >
              {mode === "edit" ? t("edit") : t("new")}
            </h2>
          </div>
          <button
            onClick={editor.close}
            aria-label={t("close")}
            className="w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto p-5 md:p-6 space-y-4">
          {/* Montado siempre (TR-10): el lector anuncia el aviso cuando llega. */}
          <p
            role="status"
            data-testid={editor.refreshed ? "dish-refreshed" : undefined}
            className={
              editor.refreshed
                ? "rounded-xl border border-ojo-gold/30 bg-ojo-gold/5 px-4 py-3 text-xs text-ojo-cream/80"
                : "sr-only"
            }
          >
            {editor.refreshed ? tt("refreshed") : ""}
          </p>
          <MenuItemFormFields
            draft={draft}
            update={editor.update}
            item={opened}
            errors={editor.errors}
          />
          <MenuItemComponentsEditor
            value={editor.components}
            onChange={editor.setComponents}
            errors={editor.errors}
          />
          <ModelUploadField
            menuItemId={opened?.id ?? null}
            sizeKb={opened?.model?.size_kb ?? null}
          />
        </div>

        <div className="p-5 md:p-6 border-t border-ojo-line">
          <button
            onClick={editor.save}
            disabled={saving}
            className="w-full h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
          >
            {saving && <Loader2 className="w-4 h-4 animate-spin" />}
            {mode === "edit" ? t("save") : t("create")}
          </button>
        </div>
      </Dialog>

      <style jsx global>{`
        .input {
          width: 100%;
          height: 2.75rem;
          padding: 0 1rem;
          background: transparent;
          border: 1px solid var(--ojo-line);
          border-radius: 0.75rem;
          color: var(--ojo-cream);
          transition: border 0.2s;
          font-size: 15px;
        }
        .input:focus {
          outline: none;
          border-color: var(--ojo-gold);
        }
      `}</style>
    </>
  );
}
