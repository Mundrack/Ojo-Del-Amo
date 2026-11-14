/** Namespace de los textos del panel en `messages/*.json`. */
const PANEL_NAMESPACE = "admin";

/**
 * H33 (mensajes por página): los textos que la web pública manda al
 * navegador, sin los del panel, que son dos tercios del archivo. El panel
 * los recibe enteros en `app/admin/layout.tsx`.
 */
export function withoutPanelMessages<T extends Record<string, unknown>>(
  messages: T
): Omit<T, typeof PANEL_NAMESPACE> {
  return Object.fromEntries(
    Object.entries(messages).filter(([namespace]) => namespace !== PANEL_NAMESPACE)
  ) as Omit<T, typeof PANEL_NAMESPACE>;
}
