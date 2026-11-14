/*
 * 6.9 · El service worker de los avisos con el teléfono bloqueado. Recibe el
 * aviso que manda la Edge Function `push-order` (cifrado: el navegador ya lo
 * entrega descifrado) y lo muestra; al tocarlo, abre el seguimiento del
 * pedido. No guarda nada ni intercepta peticiones: solo avisa.
 */

/** Lo que trae el aviso, o null si no tiene la forma esperada. */
function readPayload(event) {
  try {
    const data = event.data ? event.data.json() : null;
    if (!data || typeof data.title !== "string" || typeof data.body !== "string")
      return null;
    const url =
      typeof data.url === "string" && data.url.startsWith("/pedido/") ? data.url : "/";
    return {
      title: data.title,
      body: data.body,
      url,
      tag: typeof data.tag === "string" ? data.tag : undefined,
    };
  } catch {
    return null;
  }
}

self.addEventListener("push", (event) => {
  const payload = readPayload(event);
  // El navegador exige mostrar algo por cada aviso (userVisibleOnly); el
  // servidor siempre manda título y texto.
  if (!payload) return;
  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      tag: payload.tag,
      renotify: Boolean(payload.tag),
      // Los de BRAND_ICONS (lib/brand.ts): aquí no se puede importar.
      icon: "/marca/app-192.png",
      badge: "/marca/insignia-aviso.png",
      data: { url: payload.url },
    })
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || "/";
  event.waitUntil(
    self.clients
      .matchAll({ type: "window", includeUncontrolled: true })
      .then((windows) => {
        for (const client of windows) {
          if (new URL(client.url).pathname === url && "focus" in client)
            return client.focus();
        }
        return self.clients.openWindow(url);
      })
  );
});
