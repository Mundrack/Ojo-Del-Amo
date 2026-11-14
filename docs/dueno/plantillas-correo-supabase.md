# Plantillas de los correos de la cuenta (Supabase)

Son los correos que manda Supabase cuando alguien crea su cuenta, cambia su
contraseña o su correo. Se pegan en **Supabase → Authentication → Emails →
Templates**: en cada plantilla, el **asunto** va en «Subject» y el **HTML** en
«Message body» (pestaña «Source»). Guarda cada una con «Save».

- No cambies lo que va entre llaves dobles (`{{ .ConfirmationURL }}`,
  `{{ .Email }}`, `{{ .NewEmail }}`, `{{ .Token }}`): Supabase lo reemplaza
  por el enlace, el correo o el código de cada persona.
- La web confirma con el enlace de Supabase (`{{ .ConfirmationURL }}`), así que
  las plantillas usan ese enlace tal cual.
- El logo se lee de la web publicada (`/marca/app-512.png`): se ve cuando la
  versión nueva esté en producción.
- **Importante:** sin un SMTP propio (Authentication → Emails → SMTP
  Settings), Supabase solo entrega estos correos a los miembros del equipo del
  proyecto y con un tope muy bajo: los clientes no recibirían la confirmación.
  Configura el SMTP antes de abrir el registro al público.

## 1. Confirmar el registro («Confirm signup»)

**Asunto:** `Confirma tu cuenta en El Ojo del Amo`

```html
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fcf9f4;padding:32px 16px;font-family:Georgia,'Times New Roman',serif;">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e9dfcc;border-radius:16px;">
      <tr><td align="center" style="padding:32px 32px 8px;">
        <img src="https://ojo-del-amo.vercel.app/marca/app-512.png" width="88" height="88" alt="El Ojo del Amo" style="display:block;border:0;border-radius:44px;">
        <p style="margin:12px 0 0;font-size:12px;letter-spacing:3px;color:#8a6522;">LA CASA DEL CORDERO</p>
      </td></tr>
      <tr><td style="padding:16px 32px 8px;color:#2b1d14;">
        <h1 style="margin:0 0 12px;font-size:24px;font-weight:normal;">Bienvenido a El Ojo del Amo</h1>
        <p style="margin:0 0 16px;font-size:16px;line-height:1.6;font-family:Arial,Helvetica,sans-serif;color:#3d2c20;">Gracias por crear tu cuenta. Confirma tu correo para empezar a pedir, reservar y guardar tus datos para la próxima vez.</p>
      </td></tr>
      <tr><td align="center" style="padding:8px 32px 24px;">
        <a href="{{ .ConfirmationURL }}" style="display:inline-block;background:#3b2416;color:#fcf9f4;text-decoration:none;font-family:Arial,Helvetica,sans-serif;font-size:16px;padding:14px 28px;border-radius:999px;">Confirmar mi correo</a>
      </td></tr>
      <tr><td style="padding:0 32px 28px;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.6;color:#6b5a4a;">
        <p style="margin:0 0 8px;">Si el botón no funciona, copia este enlace en tu navegador:</p>
        <p style="margin:0 0 16px;word-break:break-all;"><a href="{{ .ConfirmationURL }}" style="color:#8a6522;">{{ .ConfirmationURL }}</a></p>
        <p style="margin:0;">Si no creaste esta cuenta, ignora este correo: no pasará nada.</p>
      </td></tr>
    </table>
    <p style="margin:16px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#8b7b6b;">El Ojo del Amo · Quito, Ecuador</p>
  </td></tr>
</table>
```

## 2. Restablecer la contraseña («Reset password»)

**Asunto:** `Cambia tu contraseña de El Ojo del Amo`

```html
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fcf9f4;padding:32px 16px;font-family:Georgia,'Times New Roman',serif;">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e9dfcc;border-radius:16px;">
      <tr><td align="center" style="padding:32px 32px 8px;">
        <img src="https://ojo-del-amo.vercel.app/marca/app-512.png" width="88" height="88" alt="El Ojo del Amo" style="display:block;border:0;border-radius:44px;">
      </td></tr>
      <tr><td style="padding:16px 32px 8px;color:#2b1d14;">
        <h1 style="margin:0 0 12px;font-size:24px;font-weight:normal;">¿Olvidaste tu contraseña?</h1>
        <p style="margin:0 0 16px;font-size:16px;line-height:1.6;font-family:Arial,Helvetica,sans-serif;color:#3d2c20;">Recibimos un pedido para cambiar la contraseña de tu cuenta. Toca el botón y elige una nueva. El enlace vence en una hora.</p>
      </td></tr>
      <tr><td align="center" style="padding:8px 32px 24px;">
        <a href="{{ .ConfirmationURL }}" style="display:inline-block;background:#3b2416;color:#fcf9f4;text-decoration:none;font-family:Arial,Helvetica,sans-serif;font-size:16px;padding:14px 28px;border-radius:999px;">Elegir una contraseña nueva</a>
      </td></tr>
      <tr><td style="padding:0 32px 28px;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.6;color:#6b5a4a;">
        <p style="margin:0 0 8px;">Si el botón no funciona, copia este enlace en tu navegador:</p>
        <p style="margin:0 0 16px;word-break:break-all;"><a href="{{ .ConfirmationURL }}" style="color:#8a6522;">{{ .ConfirmationURL }}</a></p>
        <p style="margin:0;">Si no lo pediste tú, ignora este correo: tu contraseña sigue igual.</p>
      </td></tr>
    </table>
    <p style="margin:16px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#8b7b6b;">El Ojo del Amo · Quito, Ecuador</p>
  </td></tr>
</table>
```

## 3. Cambiar el correo («Change email address»)

**Asunto:** `Confirma tu nuevo correo en El Ojo del Amo`

```html
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fcf9f4;padding:32px 16px;font-family:Georgia,'Times New Roman',serif;">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e9dfcc;border-radius:16px;">
      <tr><td align="center" style="padding:32px 32px 8px;">
        <img src="https://ojo-del-amo.vercel.app/marca/app-512.png" width="88" height="88" alt="El Ojo del Amo" style="display:block;border:0;border-radius:44px;">
      </td></tr>
      <tr><td style="padding:16px 32px 8px;color:#2b1d14;">
        <h1 style="margin:0 0 12px;font-size:24px;font-weight:normal;">Confirma tu nuevo correo</h1>
        <p style="margin:0 0 16px;font-size:16px;line-height:1.6;font-family:Arial,Helvetica,sans-serif;color:#3d2c20;">Pediste cambiar el correo de tu cuenta de <strong>{{ .Email }}</strong> a <strong>{{ .NewEmail }}</strong>. Confírmalo con el botón.</p>
      </td></tr>
      <tr><td align="center" style="padding:8px 32px 24px;">
        <a href="{{ .ConfirmationURL }}" style="display:inline-block;background:#3b2416;color:#fcf9f4;text-decoration:none;font-family:Arial,Helvetica,sans-serif;font-size:16px;padding:14px 28px;border-radius:999px;">Confirmar el cambio</a>
      </td></tr>
      <tr><td style="padding:0 32px 28px;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.6;color:#6b5a4a;">
        <p style="margin:0 0 8px;">Si el botón no funciona, copia este enlace en tu navegador:</p>
        <p style="margin:0 0 16px;word-break:break-all;"><a href="{{ .ConfirmationURL }}" style="color:#8a6522;">{{ .ConfirmationURL }}</a></p>
        <p style="margin:0;">Si no lo pediste tú, ignora este correo y cambia tu contraseña.</p>
      </td></tr>
    </table>
    <p style="margin:16px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#8b7b6b;">El Ojo del Amo · Quito, Ecuador</p>
  </td></tr>
</table>
```

## 4. Invitar a una persona del equipo («Invite user»)

**Asunto:** `Te invitaron al panel de El Ojo del Amo`

```html
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fcf9f4;padding:32px 16px;font-family:Georgia,'Times New Roman',serif;">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e9dfcc;border-radius:16px;">
      <tr><td align="center" style="padding:32px 32px 8px;">
        <img src="https://ojo-del-amo.vercel.app/marca/app-512.png" width="88" height="88" alt="El Ojo del Amo" style="display:block;border:0;border-radius:44px;">
      </td></tr>
      <tr><td style="padding:16px 32px 8px;color:#2b1d14;">
        <h1 style="margin:0 0 12px;font-size:24px;font-weight:normal;">Te damos la bienvenida al equipo</h1>
        <p style="margin:0 0 16px;font-size:16px;line-height:1.6;font-family:Arial,Helvetica,sans-serif;color:#3d2c20;">Te crearon una cuenta para el panel de El Ojo del Amo. Acepta la invitación y elige tu contraseña.</p>
      </td></tr>
      <tr><td align="center" style="padding:8px 32px 24px;">
        <a href="{{ .ConfirmationURL }}" style="display:inline-block;background:#3b2416;color:#fcf9f4;text-decoration:none;font-family:Arial,Helvetica,sans-serif;font-size:16px;padding:14px 28px;border-radius:999px;">Aceptar la invitación</a>
      </td></tr>
      <tr><td style="padding:0 32px 28px;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.6;color:#6b5a4a;">
        <p style="margin:0 0 8px;">Si el botón no funciona, copia este enlace en tu navegador:</p>
        <p style="margin:0 0 16px;word-break:break-all;"><a href="{{ .ConfirmationURL }}" style="color:#8a6522;">{{ .ConfirmationURL }}</a></p>
        <p style="margin:0;">Si no esperabas esta invitación, ignora este correo.</p>
      </td></tr>
    </table>
    <p style="margin:16px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#8b7b6b;">El Ojo del Amo · Quito, Ecuador</p>
  </td></tr>
</table>
```

## 5. Código para confirmar que eres tú («Reauthentication»)

**Asunto:** `Tu código de El Ojo del Amo`

```html
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fcf9f4;padding:32px 16px;font-family:Georgia,'Times New Roman',serif;">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e9dfcc;border-radius:16px;">
      <tr><td align="center" style="padding:32px 32px 8px;">
        <img src="https://ojo-del-amo.vercel.app/marca/app-512.png" width="88" height="88" alt="El Ojo del Amo" style="display:block;border:0;border-radius:44px;">
      </td></tr>
      <tr><td align="center" style="padding:16px 32px 8px;color:#2b1d14;">
        <h1 style="margin:0 0 12px;font-size:24px;font-weight:normal;">Tu código</h1>
        <p style="margin:0 0 16px;font-size:16px;line-height:1.6;font-family:Arial,Helvetica,sans-serif;color:#3d2c20;">Escribe este código para confirmar que eres tú:</p>
        <p style="margin:0 0 24px;font-family:'Courier New',monospace;font-size:32px;letter-spacing:8px;color:#3b2416;">{{ .Token }}</p>
      </td></tr>
      <tr><td style="padding:0 32px 28px;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.6;color:#6b5a4a;">
        <p style="margin:0;">Si no lo pediste tú, ignora este correo y cambia tu contraseña.</p>
      </td></tr>
    </table>
    <p style="margin:16px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#8b7b6b;">El Ojo del Amo · Quito, Ecuador</p>
  </td></tr>
</table>
```
