import { redirect } from "next/navigation";
import { PANEL_LOGIN } from "@/lib/login-pure";

/**
 * Login único (G01, R18): el panel ya no tiene pantalla propia de ingreso.
 * La dirección vieja sigue existiendo para quien la tenga guardada y lleva al
 * login de todos, que después manda al panel según el rol.
 */
export default function AdminLoginRedirect() {
  redirect(PANEL_LOGIN);
}
