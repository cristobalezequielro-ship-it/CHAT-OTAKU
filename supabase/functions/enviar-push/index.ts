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

async function mandar(token: string, acceso: string, titulo: string, cuerpo: string, etiqueta?: string): Promise<boolean> {
  const r = await fetch(
    `https://fcm.googleapis.com/v1/projects/${cuenta.project_id}/messages:send`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${acceso}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: { token, notification: { title: titulo, body: cuerpo }, android: { priority: "HIGH", notification: etiqueta ? { tag: etiqueta } : {} } },
      }),
    },
  );
  if (r.status === 404) await supabase.from("tokens_push").delete().eq("token", token);
  if (!r.ok) console.log("FCM respondio", r.status, await r.text());
  return r.ok;
}

// ¿esta persona tiene "no molestar" o "durmiendo"?
async function noMolestar(id: string): Promise<boolean> {
  const { data } = await supabase.from("presencia").select("modo").eq("usuario", id).maybeSingle();
  return data?.modo === "no_molestar" || data?.modo === "durmiendo";
}

async function bloqueados(a: string, b: string): Promise<boolean> {
  const { data } = await supabase.from("bloqueos").select("quien")
    .or(`and(quien.eq.${a},bloqueado.eq.${b}),and(quien.eq.${b},bloqueado.eq.${a})`).limit(1);
  return !!(data && data.length);
}

Deno.serve(async (req) => {
  let table: string;
  let record: any;
  if (req.headers.get("x-secreto") === Deno.env.get("WEBHOOK_SECRETO")) {
    // Modo webhook de la base de datos
    ({ table, record } = await req.json());
    console.log("webhook de", table);
  } else {
    // Modo celular: la app de quien manda el mensaje nos avisa justo después de enviarlo
    const jwt = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data: u } = await supabase.auth.getUser(jwt);
    if (!u?.user) return new Response("no autorizado", { status: 401 });
    const cuerpoPeticion = await req.json();
    table = cuerpoPeticion.tabla;
    if (table !== "privados" && table !== "mensajes") return new Response("tabla no esperada", { status: 400 });
    const columna = table === "privados" ? "de" : "autor";
    const { data: fila } = await supabase.from(table).select("*")
      .eq("id", cuerpoPeticion.id).eq(columna, u.user.id).maybeSingle();
    if (!fila) return new Response("no encontrado");
    if (Date.now() - new Date(fila.creado).getTime() > 2 * 60 * 1000) return new Response("muy viejo");
    record = fila;
    console.log("aviso desde el celular de", table);
  }
  if (!record) return new Response("sin datos");
  // Autoprueba: si la función no puede leer sus tablas, aquí se ve el motivo
  const llave = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const prueba = await supabase.from("tokens_push").select("token", { count: "exact", head: true });
  console.log("autoprueba tokens_push:", prueba.count, prueba.error ? prueba.error.message : "sin error",
    "| llave:", llave.slice(0, 6), llave.length);
  if (table === "privados" && record.entregado === true) return new Response("ya entregado");

  if (table === "privados") {
    if (!record.de || !record.para) return new Response("sin datos");
    const { data: aj } = await supabase.from("ajustes_push").select("privados").eq("usuario", record.para).maybeSingle();
    if (aj && aj.privados === false) return new Response("apagado");
    if (await bloqueados(record.para, record.de)) return new Response("bloqueado");
    const { data: sil } = await supabase.from("silenciados").select("quien")
      .eq("quien", record.para).eq("otro", record.de).limit(1);
    if (sil && sil.length) return new Response("silenciado");
    if (await noMolestar(record.para)) return new Response("no molestar");
    const { data: tokens, error: errTokens } = await supabase.from("tokens_push").select("token").eq("usuario", record.para);
    if (errTokens) console.log("error leyendo tokens:", errTokens.message);
    if (!tokens || !tokens.length) { console.log("sin tokens para", record.para); return new Response("sin tokens"); }
    const { data: quien } = await supabase.from("perfiles").select("nombre").eq("id", record.de).maybeSingle();
    const cuerpo = record.tipo
      ? "Te mandó un archivo"
      : (record.sticker ? "Te mandó un sticker" : String(record.texto ?? "").slice(0, 80));
    const acceso = await tokenGoogle();
    let alguno = false;
    for (const { token } of tokens) {
      if (await mandar(token, acceso, quien?.nombre ?? "Chat Otaku", cuerpo, "p-" + record.id)) alguno = true;
    }
    // si el aviso llegó al celular, el mensaje cuenta como "entregado" (segunda palomita)
    if (alguno && record.id) await supabase.from("privados").update({ entregado: true }).eq("id", record.id);
    return new Response("ok");
  }

  if (table === "mensajes") {
    if (record.sistema || record.borrado) return new Response("nada que avisar");
    if (record.archivo && record.aprobado === false) return new Response("foto en revision");
    const { data: quien } = await supabase.from("perfiles").select("nombre").eq("id", record.autor).maybeSingle();
    const cuerpo = record.archivo
      ? "mandó una foto"
      : (record.sticker ? "mandó un sticker" : String(record.texto ?? "").slice(0, 80));
    // Todos los que tienen celular registrado, menos quien lo apagó, quien escribió
    // y quien ya recibió un aviso del general en los últimos 5 minutos
    const hace5 = new Date(Date.now() - 5 * 60 * 1000).toISOString();
    const { data: ajustes } = await supabase.from("ajustes_push").select("usuario, general, ultimo_general").limit(5000);
    const fuera = new Set<string>([record.autor]);
    for (const x of ajustes ?? []) {
      if (x.general === false || (x.ultimo_general && x.ultimo_general > hace5)) fuera.add(x.usuario);
    }
    const { data: todos, error: errTodos } = await supabase.from("tokens_push").select("usuario, token").limit(2000);
    if (errTodos) console.log("error leyendo tokens:", errTodos.message);
    const porUsuario = new Map<string, string[]>();
    for (const t of todos ?? []) {
      if (fuera.has(t.usuario)) continue;
      porUsuario.set(t.usuario, [...(porUsuario.get(t.usuario) ?? []), t.token]);
    }
    if (!porUsuario.size) return new Response("nadie");
    const acceso = await tokenGoogle();
    let enviados = 0;
    await Promise.all([...porUsuario].map(async ([usuario, tokens]) => {
      if (await bloqueados(usuario, record.autor) || await noMolestar(usuario)) return;
      let alguno = false;
      for (const token of tokens) {
        if (await mandar(token, acceso, "Chat general", `${quien?.nombre ?? "Alguien"}: ${cuerpo}`)) alguno = true;
      }
      if (alguno) {
        enviados++;
        await supabase.from("ajustes_push").upsert({ usuario, ultimo_general: new Date().toISOString() }, { onConflict: "usuario" });
      }
    }));
    console.log("avisos del general enviados:", enviados);
    return new Response("ok");
  }
  return new Response("tabla no esperada");
});
