"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import { useTranslations } from "next-intl";
import {
  loadDishForTranslation,
  saveMenuItem,
  saveMenuItemComponents,
} from "@/lib/services/menu";
import { isPositivePrice } from "@/lib/admin-forms-pure";
import { friendlyError } from "@/lib/errors";
import type { MenuItem } from "@/lib/types";
import {
  componentToDraft,
  draftsToPayload,
  firstInvalidComponent,
  invalidComponentPart,
  type ComponentDraft,
} from "@/lib/customization-drafts-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import { deleteMenuImage } from "@/lib/services/images";
import {
  draftToPayload,
  draftToSource,
  emptyMenuItemDraft,
  isNewerVersion,
  menuItemToDraft,
  menuItemToSource,
  rebaseDraft,
  threeWay,
  withFreshText,
  type MenuItemDraft,
} from "@/lib/menu-item-draft-pure";
import { translatableLocales } from "@/lib/translate";
import { decideDishTranslation } from "@/lib/translate/dish-marks";
import { useDishTranslationActions } from "./DishTranslationProvider";

function componentsOf(item?: MenuItem): ComponentDraft[] {
  return (item?.components ?? []).map(componentToDraft);
}

/**
 * El estado y el guardado del editor de platos (`MenuItemForm`, H28; fila
 * 2.4). El borrador se arma al abrir, no con cada refresco de la pantalla
 * (revisión TR-01): el traductor del panel refresca Menú al terminar y antes
 * eso devolvía el formulario abierto a lo que había en la base. Si llega una
 * versión más nueva del plato con el editor abierto, los campos que el dueño
 * no tocó toman lo nuevo y lo que escribió se conserva (`rebaseDraft`), con
 * un aviso. Si al guardar sus traducciones el plato cambió (TR-03), se relee,
 * se rehace la mezcla y el editor queda abierto para volver a guardar.
 * Desde B9.4, el dato que no sirve marca su campo, deja el aviso debajo y
 * le da el foco; solo «sin variantes», que no tiene campo, va como aviso.
 */
export function useMenuItemEditor(mode: "create" | "edit", item?: MenuItem) {
  const router = useRouter();
  const tt = useTranslations("admin.translate");
  const t = useTranslations("admin.menu.form");
  const translator = useDishTranslationActions();
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  /** El plato como se abrió (o como quedó tras mezclar una versión nueva). */
  const [opened, setOpened] = useState<MenuItem | undefined>(item);
  const [draft, setDraft] = useState<MenuItemDraft>(() =>
    item ? menuItemToDraft(item) : emptyMenuItemDraft()
  );
  const [components, setComponents] = useState<ComponentDraft[]>(() =>
    componentsOf(item)
  );
  const [refreshed, setRefreshed] = useState(false);
  /** D59 (F-319): el plato nuevo que ya se creó, oculto, y no terminó de guardarse. */
  const [createdId, setCreatedId] = useState<string | null>(null);
  const errors = useFieldErrors();

  // Una versión más nueva del plato llegó con el editor abierto: se mezcla
  // durante el render (el patrón de React para ajustar el estado a una prop).
  if (open && !saving && item && opened && isNewerVersion(opened, item)) {
    setDraft(rebaseDraft(draft, menuItemToDraft(opened), menuItemToDraft(item)));
    setComponents(threeWay(components, componentsOf(opened), componentsOf(item)));
    setOpened(item);
    setRefreshed(true);
  }

  function openEditor() {
    setOpened(item);
    setDraft(item ? menuItemToDraft(item) : emptyMenuItemDraft());
    setComponents(componentsOf(item));
    setRefreshed(false);
    setCreatedId(null);
    errors.clear();
    setOpen(true);
  }

  function update<K extends keyof MenuItemDraft>(key: K, value: MenuItemDraft[K]) {
    setDraft((d) => ({ ...d, [key]: value }));
  }

  /** TR-03: relee el plato y mezcla lo que el dueño escribió sobre lo nuevo. */
  async function reloadAfterConflict(base: MenuItem) {
    const fresh = await loadDishForTranslation(base.id).catch(() => null);
    if (fresh) {
      const next = withFreshText(base, fresh);
      setDraft((d) => rebaseDraft(d, menuItemToDraft(base), menuItemToDraft(next)));
      setOpened(next);
    }
    router.refresh();
  }

  /** El primer dato que no sirve y el campo que se marca (sin campo: «sin variantes»). */
  function firstProblem(): { field: string | null; message: string } | null {
    if (!draft.name.trim()) return { field: "name", message: t("errors.name") };
    if (draft.hasVariants && draft.variants.length === 0)
      return { field: null, message: t("errors.no_variants") };
    if (draft.hasVariants) {
      for (const [i, v] of draft.variants.entries()) {
        if (!v.label.trim())
          return { field: `variant_${i}_label`, message: t("errors.variant_label") };
        if (!isPositivePrice(v.price))
          return { field: `variant_${i}_price`, message: t("errors.variant_price") };
      }
    } else if (!isPositivePrice(draft.price)) {
      // Un plato a $0 se vería en la carta y create_order lo rechazaría con
      // «ya no está disponible» (hallazgo validacion-entradas-4).
      return { field: "price", message: t("errors.price") };
    }
    const bad = firstInvalidComponent(components);
    if (bad < 0) return null;
    return {
      field: `component_${bad}_${invalidComponentPart(components[bad])}`,
      message: t("errors.component", { n: bad + 1 }),
    };
  }

  async function save() {
    errors.clear();
    const problem = firstProblem();
    if (problem?.field) return errors.show(problem.field, problem.message);
    if (problem) return toast.error(problem.message);
    setSaving(true);
    // Fila 2.4: el español se guarda primero; las traducciones solo si el
    // dueño las tocó, y entonces solo si el plato no cambió mientras tanto.
    const base = draftToPayload(draft);
    const decision = decideDishTranslation(
      opened ? menuItemToSource(opened) : null,
      draftToSource(draft, base, opened),
      translatableLocales()
    );
    const writesTranslations =
      decision.patch.translations !== undefined ||
      decision.patch.translations_auto !== undefined;
    const payload = { ...base, ...decision.patch };

    // Crea o actualiza el plato, reemplaza sus alérgenos y después sus ingredientes (H28).
    // D59 (F-319): uno nuevo se escribe oculto y se muestra con sus alérgenos
    // guardados; si algo falla, el editor sigue sobre el que ya se creó.
    const editing = mode === "edit" && opened ? opened : null;
    const isNew = editing === null;
    const { id, error, conflict } = await saveMenuItem(
      editing ? editing.id : createdId,
      payload,
      draft.allergens,
      writesTranslations ? opened?.updated_at : undefined,
      isNew
    );
    if (conflict && opened) {
      await reloadAfterConflict(opened);
      setSaving(false);
      return toast.error(tt("conflict"));
    }
    if (error) {
      setSaving(false);
      toast.error(friendlyError(error));
      if (isNew && id) {
        // Ya existe, oculto: volver a guardar lo termina, no crea otro.
        setCreatedId(id);
        toast.warning(t("created_hidden"));
        router.refresh();
      }
      return;
    }
    if (id && (components.length > 0 || (opened?.components?.length ?? 0) > 0)) {
      const saved = await saveMenuItemComponents(id, draftsToPayload(components));
      if (saved.error) {
        setSaving(false);
        if (isNew) setCreatedId(id);
        // F-360 y F-362: el mensaje de la base tal cual; lo técnico, con texto propio.
        return toast.error(friendlyError(saved.error, t("errors.components_failed")));
      }
    }
    setSaving(false);
    setCreatedId(null);
    // La foto reemplazada se borra del bucket recién después de guardar (H05b).
    if (opened?.image_url !== payload.image_url) await deleteMenuImage(opened?.image_url);
    toast.success(mode === "edit" ? t("updated") : t("created"));
    // En una computadora se traduce ya (aviso en la esquina); en el celular
    // queda pendiente y lo traduce el panel abierto en una computadora.
    if (id && (decision.needsTranslation || opened?.translation_pending)) {
      const how = translator.afterSave(id);
      if (how === "deferred") toast.info(tt("deferred"));
      else if (how === "server") toast.info(tt("server"));
    }
    setOpen(false);
    router.refresh();
  }

  return {
    open,
    openEditor,
    close: () => {
      setOpen(false);
      errors.clear();
    },
    saving,
    save,
    draft,
    update,
    components,
    setComponents,
    opened,
    refreshed,
    errors,
  };
}
