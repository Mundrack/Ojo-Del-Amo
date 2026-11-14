/**
 * Qué campo, al enfocarlo, abre el teclado o la rueda del celular (fila 2.1
 * del plan de la fase 2). Mientras eso pasa, la barra «Abrir pedido» se
 * aparta: en el iPhone una barra fija abajo queda encima del campo o del
 * teclado. Sin DOM: lo usa `useEditingField` y lo prueban las unitarias.
 */

/** Tipos de `<input>` que se tocan sin abrir teclado ni rueda. */
const NO_KEYBOARD = new Set([
  "checkbox",
  "radio",
  "range",
  "color",
  "file",
  "button",
  "submit",
  "reset",
  "image",
  "hidden",
]);

/**
 * true si un elemento con esta etiqueta (`INPUT`, `TEXTAREA`…) y este
 * atributo `type` abre el teclado o la rueda de opciones del celular. Un
 * `<input>` sin `type` es de texto; las listas (`SELECT`) y las fechas abren
 * la rueda, que también ocupa la parte de abajo de la pantalla.
 */
export function isEditingField(tagName: string, type: string | null): boolean {
  const tag = tagName.toUpperCase();
  if (tag === "TEXTAREA" || tag === "SELECT") return true;
  if (tag !== "INPUT") return false;
  return !NO_KEYBOARD.has((type ?? "text").toLowerCase());
}
