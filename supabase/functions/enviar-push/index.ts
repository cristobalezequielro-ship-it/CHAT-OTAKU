// Edge Function: manda una notificación push cuando llega un mensaje privado.
// La llama un Database Webhook (tabla privados, evento INSERT).
// Secretos necesarios (Supabase > Edge Functions > Secrets):
//   FIREBASE_SERVICE_ACCOUNT = el contenido completo del .json de la cuenta de servicio
//   WEBHOOK_SECRETO = una contraseña inventada por ti (la misma que pones en el webhook)
import { createClient } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5";

const cuenta = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "{}");
const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

async function tokenGoogle(): Promise<string> {
  const llave = await importPKCS8(cuenta.private_key, "RS256");
  const jwt = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(cuenta.client_email)
    .setSubject(cuenta.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(llave);
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  return (await r.json()).access_token;
}

Deno.serve(async (req) => {
  if (req.headers.get("x-secreto") !== Deno.env.get("WEBHOOK_SECRETO")) {
    return new Response("no autorizado", { status: 401 });
  }
  const { record } = await req.json();
  if (!record?.de || !record?.para) return new Response("sin datos");

  // no avisar si bloqueó o silenció a quien escribe
  const { data: bloq } = await supabase.from("bloqueos").select("quien")
    .or(`and(quien.eq.${record.para},bloqueado.eq.${record.de}),and(quien.eq.${record.de},bloqueado.eq.${record.para})`)
    .limit(1);
  if (bloq && bloq.length) return new Response("bloqueado");
  const { data: sil } = await supabase.from("silenciados").select("quien")
    .eq("quien", record.para).eq("otro", record.de).limit(1);
  if (sil && sil.length) return new Response("silenciado");

  const { data: tokens } = await supabase.from("tokens_push").select("token").eq("usuario", record.para);
  if (!tokens || !tokens.length) return new Response("sin tokens");
  const { data: quien } = await supabase.from("perfiles").select("nombre").eq("id", record.de).maybeSingle();

  const cuerpo = record.tipo
    ? "Te mandó un archivo"
    : (record.sticker ? "Te mandó un sticker" : String(record.texto ?? "").slice(0, 80));
  const acceso = await tokenGoogle();
  for (const { token } of tokens) {
    const r = await fetch(
      `https://fcm.googleapis.com/v1/projects/${cuenta.project_id}/messages:send`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${acceso}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token,
            notification: { title: quien?.nombre ?? "Chat Otaku", body: cuerpo },
            android: { priority: "HIGH" },
          },
        }),
      },
    );
    if (r.status === 404) {
      // token que ya no existe: se borra
      await supabase.from("tokens_push").delete().eq("token", token);
    }
  }
  return new Response("ok");
});
