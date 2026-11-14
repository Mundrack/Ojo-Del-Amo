/**
 * Variables de entorno públicas que la app necesita (H04, docs/21). Antes se
 * leían con `process.env.X!` en tres lugares: si faltaban, el error aparecía
 * lejos y sin pista. Ahora se validan en un solo sitio con un mensaje que
 * dice qué falta y dónde configurarlo.
 *
 * Módulo puro y compatible con el middleware (edge). Las variables se leen
 * escritas tal cual (`process.env.NEXT_PUBLIC_…`) porque Next solo las
 * incrusta en el código del navegador así.
 */
function required(name: string, value: string | undefined): string {
  const v = value?.trim();
  if (!v) {
    throw new Error(
      `Falta la variable de entorno ${name}. Configúrala en .env.local o en Vercel (docs/08).`
    );
  }
  return v;
}

export interface SupabaseEnv {
  url: string;
  anonKey: string;
}

/** URL y clave pública de Supabase, validadas. */
export function supabaseEnv(): SupabaseEnv {
  return {
    url: required("NEXT_PUBLIC_SUPABASE_URL", process.env.NEXT_PUBLIC_SUPABASE_URL),
    anonKey: required(
      "NEXT_PUBLIC_SUPABASE_ANON_KEY",
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
    ),
  };
}
