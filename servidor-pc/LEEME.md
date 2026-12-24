# Servidor de Chat Otaku en tu PC (paso a paso)

**Reglas:** (1) Nunca me mandes contraseñas ni llaves: ni la de la base, ni `.env`, ni el secreto de los webhooks, ni el JSON de Firebase. (2) Si un paso falla, mándame captura del error (con las contraseñas tapadas). (3) Hazlos en orden. (4) Tu PC debe estar **prendida y con internet** mientras la app esté en uso: apaga la suspensión (Configuración de Windows > Sistema > Inicio/apagado y suspensión > "Nunca").

Plan: cada paso termina con un **✔ Comprobación**. Si no pasa, no sigas.

## Paso 1. Instalar lo necesario (30 min)
1. PowerShell como administrador: `wsl --install -d Ubuntu` y reinicia la PC. Al abrir Ubuntu crea un usuario y contraseña (solo para ti).
2. Instala **Docker Desktop** (docker.com). En Settings > Resources > WSL integration, activa **Ubuntu**.
3. Instala **Tailscale** (tailscale.com/download) e inicia sesión.
✔ En Ubuntu: `docker --version` y `docker compose version` muestran un número.

## Paso 2. Bajar Supabase (10 min)
En la terminal de **Ubuntu** (no PowerShell):
```
cd ~
git clone --depth 1 https://github.com/supabase/supabase
mkdir supabase-project
cp -rf supabase/docker/* supabase-project
cp supabase/docker/.env.example supabase-project/.env
cd supabase-project
docker compose pull
```
✔ Termina sin errores (baja varios GB).

## Paso 3. Crear las contraseñas y llaves del servidor (5 min)
```
sh utils/generate-keys.sh --update-env
```
Si el comando no existe en tu versión, mira el archivo `utils` o la guía oficial: https://supabase.com/docs/guides/self-hosting/docker
Esto escribe todas las llaves nuevas en `.env`. **Haz copia de `.env` a un lugar seguro (USB o tu cuenta de Google Drive privada)**: si lo pierdes, pierdes el acceso a todo. No lo subas a GitHub ni me lo mandes.
✔ `grep -c JWT_SECRET .env` muestra 1.

## Paso 4. Dirección pública con Tailscale Funnel (15 min)
1. En login.tailscale.com > DNS: activa **HTTPS Certificates** y MagicDNS.
2. En Settings > Access controls, activa **Funnel** para tu PC (Tailscale te guía).
3. En PowerShell (Windows): `tailscale funnel --bg 8000`. Te muestra una dirección como `https://tu-pc.algo.ts.net`. **Esa es tu URL pública.**
4. Abre `.env` (`nano .env`) y pon esa URL en estas 3 líneas (sin `/` al final):
```
SUPABASE_PUBLIC_URL=https://tu-pc.algo.ts.net
API_EXTERNAL_URL=https://tu-pc.algo.ts.net
SITE_URL=https://tu-pc.algo.ts.net
ADDITIONAL_REDIRECT_URLS=com.chatotaku.app://login
```
5. Arranca todo: `docker compose up -d` (o `sh run.sh start`).
✔ `docker compose ps` muestra todos "running/healthy". Abre `https://tu-pc.algo.ts.net` en el celular con datos móviles: pide usuario y contraseña (`DASHBOARD_USERNAME` y `DASHBOARD_PASSWORD` del `.env`).
Nota: Tailscale avisa que Funnel tiene límites de ancho de banda. Para 30-60 amigos suele alcanzar. Si se pone lento, la alternativa es un túnel de Cloudflare con un dominio (unos 10 USD al año).

## Paso 5. Crear tablas y reglas de la app (15 min)
```
cd ~
git clone https://github.com/cristobalezequielro-ship-it/CHAT-OTAKU.git
cd ~/supabase-project
docker exec -i supabase-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 < ~/CHAT-OTAKU/todo.sql
docker exec -i supabase-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 < ~/CHAT-OTAKU/todo.sql
```
(Se corre dos veces a propósito: es seguro.) Si sale un error, mándame las últimas 15 líneas.
✔ Termina sin "ERROR". En Studio > Table Editor ves las tablas `perfiles`, `mensajes`, `privados`...

## Paso 6. Pasar los datos (usuarios, mensajes, etc.) (30-60 min)
Necesitas la contraseña de la base **de la nube**: Supabase > Project Settings > Database (si no la recuerdas, "Reset database password"). Ve a "Connect" y copia la URI **Session pooler**; reemplaza `[YOUR-PASSWORD]`. Escríbela solo en tu terminal:
```
cd ~/supabase-project
NUBE='postgresql://postgres.xxxx:TU_CONTRASENA@aws-0-xx.pooler.supabase.com:5432/postgres'
docker run --rm -v "$PWD:/v" postgres:17 pg_dump "$NUBE" --data-only --disable-triggers --no-owner --schema=public -f /v/volcado_public.sql
docker run --rm -v "$PWD:/v" postgres:17 pg_dump "$NUBE" --data-only --disable-triggers --no-owner -t auth.users -t auth.identities -f /v/volcado_auth.sql
docker exec -i supabase-db psql -U supabase_admin -d postgres < volcado_auth.sql
docker exec -i supabase-db psql -U supabase_admin -d postgres < volcado_public.sql
```
Las contraseñas de los usuarios se pasan (están cifradas). Todos tendrán que **volver a iniciar sesión** una vez.
✔ Cuenta de perfiles: `docker exec supabase-db psql -U postgres -d postgres -c "select count(*) from public.perfiles"` da el mismo número que en la nube.
Estos archivos `volcado_*.sql` tienen datos de todos: bórralos al terminar y nunca los subas.

## Paso 7. Pasar fotos, stickers y archivos (20-60 min)
1. En `~/CHAT-OTAKU/servidor-pc/` crea un archivo `.env` con:
```
NUBE_URL=https://ftadildzufairflfofqg.supabase.co
NUBE_LLAVE_SECRETA=(la llave secreta de tu bot, la que ya tienes)
LOCAL_URL=https://tu-pc.algo.ts.net
LOCAL_LLAVE_SECRETA=(el valor de SERVICE_ROLE_KEY del .env del servidor)
```
2. `python3 ~/CHAT-OTAKU/servidor-pc/copiar_archivos.py`
✔ Termina con "Listo. Copiados: N. Fallos: 0". Se puede repetir el día del cambio para copiar lo nuevo.

## Paso 8. Entrar con Google (20 min)
1. Abre `docker-compose.yml`, busca el servicio `auth:` y en su `environment:` agrega:
```
      GOTRUE_EXTERNAL_GOOGLE_ENABLED: "true"
      GOTRUE_EXTERNAL_GOOGLE_CLIENT_ID: ${GOOGLE_CLIENT_ID}
      GOTRUE_EXTERNAL_GOOGLE_SECRET: ${GOOGLE_SECRET}
      GOTRUE_EXTERNAL_GOOGLE_REDIRECT_URI: ${API_EXTERNAL_URL}/auth/v1/callback
      GOTRUE_URI_ALLOW_LIST: ${ADDITIONAL_REDIRECT_URLS}
```
2. En `.env` agrega `GOOGLE_CLIENT_ID=...` y `GOOGLE_SECRET=...` (los mismos que tienes en Supabase de la nube: Authentication > Providers > Google).
3. En Google Cloud Console > Credenciales > tu cliente OAuth: agrega en "URI de redireccionamiento" `https://tu-pc.algo.ts.net/auth/v1/callback` (sin quitar la anterior).
4. `docker compose up -d`.

## Paso 9. Notificaciones (20 min)
1. Copia la función: `mkdir -p volumes/functions/enviar-push && cp ~/CHAT-OTAKU/supabase/functions/enviar-push/index.ts volumes/functions/enviar-push/`
2. En `.env` agrega (el JSON de Firebase en **una sola línea**, entre comillas simples):
```
WEBHOOK_SECRETO=una-contrasena-larga-que-inventes
FIREBASE_SERVICE_ACCOUNT='{...el JSON en una linea...}'
```
3. En `docker-compose.yml`, servicio `functions:`, en `environment:` agrega:
```
      WEBHOOK_SECRETO: ${WEBHOOK_SECRETO}
      FIREBASE_SERVICE_ACCOUNT: ${FIREBASE_SERVICE_ACCOUNT}
      VERIFY_JWT: "false"
```
4. `docker compose up -d` y pega `webhooks.sql` (cambiando `TU_SECRETO`) con:
`docker exec -i supabase-db psql -U supabase_admin -d postgres < ~/CHAT-OTAKU/servidor-pc/webhooks.sql`
✔ Mensaje privado entre dos celulares con la app cerrada: llega la notificación (si no, mándame `docker compose logs functions --tail 50`).

## Paso 10. El cambio (el día D) (30 min)
1. En GitHub edita `docs/config.json` y pon `"mantenimiento": "Estamos cambiando de servidor. Vuelve en 1 hora"`. (Quienes abran la app verán ese aviso.)
2. Repite los pasos 6 y 7 (datos y archivos) para copiar lo último.
3. En `docs/config.json` pon `"url"` = tu URL de Tailscale, `"clave"` = el `ANON_KEY` del `.env` (es pública), y `"mantenimiento": ""`.
4. Prueba con tu celular y con otro: iniciar sesión, mandar mensajes, foto, notificación.
**Marcha atrás:** si algo grave falla, vuelve a poner en `docs/config.json` la dirección de la nube (`https://ftadildzufairflfofqg.supabase.co` y su clave pública). Funciona **solo hasta el 26 de diciembre** salvo que pagues Pro.

## Paso 11. Respaldos (importante)
- `bash respaldo.sh` guarda base y archivos en `~/respaldos-chatotaku`. Prográmalo diario con el Programador de tareas de Windows: `wsl -d Ubuntu -e bash -lc "cd ~/supabase-project && bash respaldo.sh"`.
- Copia esa carpeta a un USB o a Google Drive cada semana.
- Una vez, haz una prueba de restauración (te ayudo).
