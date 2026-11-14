// Aviso por Telegram. Nunca imprime el token ni el chat; si falta el chat, usa
// el último que le escribió al bot. Nunca falla el build.
const token = process.env.TG_TOKEN ?? "";
const texto = process.env.TG_TEXTO ?? "";
let chat = process.env.TG_CHAT ?? "";

async function avisar() {
  if (!token || token === "PENDIENTE") {
    console.log("Telegram sin configurar: no se envía el aviso.");
    return;
  }
  const api = `https://api.telegram.org/bot${token}`;
  if (!chat || chat === "PENDIENTE") {
    const r = await fetch(`${api}/getUpdates`)
      .then((x) => x.json())
      .catch(() => null);
    const mensajes = r?.ok ? r.result.filter((u) => u.message) : [];
    chat = mensajes.length ? String(mensajes[mensajes.length - 1].message.chat.id) : "";
    if (!chat) {
      console.log("Telegram: escríbele primero al bot para saber a qué chat avisar.");
      return;
    }
  }
  const res = await fetch(`${api}/sendMessage`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ chat_id: chat, text: texto }),
  });
  console.log(res.ok ? "Aviso enviado a Telegram." : `Telegram respondió ${res.status}.`);
}

avisar().catch((e) => console.log(`No se pudo avisar a Telegram: ${e.name}`));
