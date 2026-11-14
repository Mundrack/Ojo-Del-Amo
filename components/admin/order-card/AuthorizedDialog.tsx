"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, DANGER, GOLD } from "@/components/admin/branches/ui";
import AuthorizeFields from "@/components/admin/AuthorizeFields";
import type { useAuthorizer } from "@/lib/order-flow/use-authorizer";

/**
 * El cuadro de una acción del pedido que autoriza otra persona con su
 * contraseña (R35): el título, los campos propios de la acción, la
 * autorización, el error de la base tal cual y los botones. Lo usan
 * «Corregir un plato» y «Dar cortesía» (P5); cada uno pone sus campos y su
 * llamada.
 */
export default function AuthorizedDialog({
  testId,
  title,
  summary,
  submitLabel,
  danger = false,
  busy,
  error,
  auth,
  onClose,
  onSubmit,
  children,
}: {
  /** Prefijo de los data-testid: `${testId}-form`, `-submit` y `-error`. */
  testId: string;
  title: string;
  summary: string;
  submitLabel: string;
  danger?: boolean;
  busy: boolean;
  error: string | null;
  auth: ReturnType<typeof useAuthorizer>;
  onClose: () => void;
  onSubmit: () => void;
  children: React.ReactNode;
}) {
  const t = useTranslations("admin.orders");
  const titleId = useId();
  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {title}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">{summary}</p>
      {/* noValidate: el aviso es el del cuadro, en el idioma del panel, y no
          el globo del navegador (como en «Cancelar pedido»). */}
      <form
        className="mt-4 space-y-3"
        data-testid={`${testId}-form`}
        autoComplete="off"
        noValidate
        onSubmit={(ev) => {
          ev.preventDefault();
          onSubmit();
        }}
      >
        {children}
        <AuthorizeFields
          value={auth.credentials}
          onChange={auth.setCredentials}
          needsCode={auth.needsCode}
        />
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid={`${testId}-error`}
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("adjust.back")}
          </button>
          <button
            type="submit"
            disabled={busy}
            data-testid={`${testId}-submit`}
            className={danger ? DANGER : GOLD}
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {submitLabel}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
