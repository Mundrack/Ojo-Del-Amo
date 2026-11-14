/**
 * Piezas de presentación del resumen de Finanzas (H31a parte la página). Sin
 * textos propios: cada sección les pasa sus etiquetas ya traducidas.
 */
export function Cell({
  label,
  value,
  color,
}: {
  label: string;
  value: string;
  color: string;
}) {
  return (
    <div>
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className={`mt-2 font-display text-2xl md:text-3xl ${color}`}>{value}</p>
    </div>
  );
}

export function Mini({
  label,
  value,
  color,
}: {
  label: string;
  value: string;
  color?: string;
}) {
  return (
    <div className="rounded-2xl border border-ojo-line p-4">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className={`mt-2 font-display text-xl ${color ?? "text-ojo-cream"}`}>{value}</p>
    </div>
  );
}

export function Split({
  label,
  value,
  share,
  color,
}: {
  label: string;
  value: string;
  share: string;
  color: string;
}) {
  return (
    <div className="rounded-xl border border-ojo-line/60 p-3">
      <p className="text-[9px] tracking-widest uppercase text-ojo-muted">{label}</p>
      <p className={`mt-1 font-display text-base ${color}`}>{value}</p>
      <p className="mt-0.5 text-[10px] text-ojo-cream/65">{share}</p>
    </div>
  );
}

const GOAL_COLOR = {
  neutral: "text-ojo-cream",
  good: "text-ojo-gold",
  great: "text-ojo-ok",
} as const;

export function GoalCard({
  label,
  value,
  hint,
  tone,
}: {
  label: string;
  value: string;
  hint: string;
  tone: keyof typeof GOAL_COLOR;
}) {
  return (
    <div className="rounded-2xl border border-ojo-line p-4">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className={`mt-2 font-display text-2xl ${GOAL_COLOR[tone]}`}>{value}</p>
      <p className="mt-1 text-[10px] text-ojo-cream/65">{hint}</p>
    </div>
  );
}

export function SectionHeader({
  title,
  hint,
  children,
}: {
  title: string;
  hint?: React.ReactNode;
  children?: React.ReactNode;
}) {
  return (
    <div className="flex justify-between items-baseline mb-4 flex-wrap gap-2">
      <div>
        <h2 className="font-display text-xl md:text-2xl text-ojo-cream">{title}</h2>
        {hint && <p className="text-xs text-ojo-cream/70 mt-1">{hint}</p>}
      </div>
      {children}
    </div>
  );
}
