"""Copia todos los archivos (fotos, stickers, privados...) del Supabase en la nube
al Supabase de tu PC. Se corre en TU computadora (dentro de WSL/Ubuntu).

Uso:
    python3 copiar_archivos.py

Lee las llaves del archivo .env que esta en esta misma carpeta (NO se sube a GitHub):
    NUBE_URL=https://ftadildzufairflfofqg.supabase.co
    NUBE_LLAVE_SECRETA=sb_secret_...      (la misma que usa el bot)
    LOCAL_URL=https://TU-PC.tu-red.ts.net
    LOCAL_LLAVE_SECRETA=eyJ...            (SERVICE_ROLE_KEY del .env del servidor)
Se puede correr varias veces: lo que ya existe se sobreescribe igual.
"""
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

AQUI = os.path.dirname(os.path.abspath(__file__))


def leer_env():
    datos = {}
    ruta = os.path.join(AQUI, ".env")
    if not os.path.exists(ruta):
        sys.exit("Falta el archivo .env en esta carpeta (mira LEEME.md, paso 7)")
    for linea in open(ruta, encoding="utf-8"):
        linea = linea.strip()
        if not linea or linea.startswith("#") or "=" not in linea:
            continue
        k, v = linea.split("=", 1)
        datos[k.strip()] = v.strip().strip('"').strip("'")
    return datos


ENV = leer_env()
for clave in ("NUBE_URL", "NUBE_LLAVE_SECRETA", "LOCAL_URL", "LOCAL_LLAVE_SECRETA"):
    if not ENV.get(clave):
        sys.exit("Falta %s en el archivo .env" % clave)
NUBE = ENV["NUBE_URL"].rstrip("/")
LOCAL = ENV["LOCAL_URL"].rstrip("/")


def cabeceras(llave, extra=None):
    h = {"apikey": llave}
    # Las llaves nuevas (sb_secret_...) no son JWT: solo van en apikey
    if not llave.startswith("sb_"):
        h["Authorization"] = "Bearer " + llave
    if extra:
        h.update(extra)
    return h


def pedir(metodo, url, llave, cuerpo=None, tipo=None, extra=None, binario=False):
    h = cabeceras(llave, extra)
    datos = None
    if cuerpo is not None:
        if isinstance(cuerpo, (dict, list)):
            datos = json.dumps(cuerpo).encode()
            h["Content-Type"] = "application/json"
        else:
            datos = cuerpo
            h["Content-Type"] = tipo or "application/octet-stream"
    req = urllib.request.Request(url, data=datos, headers=h, method=metodo)
    with urllib.request.urlopen(req, timeout=120) as r:
        crudo = r.read()
        return crudo if binario else json.loads(crudo or b"null")


def listar(bucket, prefijo=""):
    """Devuelve todas las rutas de archivos dentro del bucket (recorre carpetas)."""
    rutas = []
    offset = 0
    while True:
        pagina = pedir(
            "POST",
            "%s/storage/v1/object/list/%s" % (NUBE, bucket),
            ENV["NUBE_LLAVE_SECRETA"],
            {"prefix": prefijo, "limit": 1000, "offset": offset,
             "sortBy": {"column": "name", "order": "asc"}},
        )
        for it in pagina:
            nombre = prefijo + it["name"]
            if it.get("id") is None:  # es una carpeta
                rutas += listar(bucket, nombre + "/")
            else:
                rutas.append((nombre, (it.get("metadata") or {}).get("mimetype")))
        if len(pagina) < 1000:
            break
        offset += 1000
    return rutas


def asegurar_bucket(b):
    try:
        pedir("POST", LOCAL + "/storage/v1/bucket", ENV["LOCAL_LLAVE_SECRETA"], {
            "id": b["id"], "name": b["name"], "public": b.get("public", False),
            "file_size_limit": b.get("file_size_limit"),
            "allowed_mime_types": b.get("allowed_mime_types"),
        })
        print("  bucket creado:", b["id"])
    except urllib.error.HTTPError as e:
        if e.code not in (400, 409):  # ya existe
            raise


def main():
    buckets = pedir("GET", NUBE + "/storage/v1/bucket", ENV["NUBE_LLAVE_SECRETA"])
    total = fallos = 0
    for b in buckets:
        print("Bucket:", b["id"])
        asegurar_bucket(b)
        for ruta, tipo in listar(b["id"]):
            try:
                contenido = pedir(
                    "GET",
                    "%s/storage/v1/object/%s/%s" % (NUBE, b["id"], urllib.parse.quote(ruta)),
                    ENV["NUBE_LLAVE_SECRETA"], binario=True)
                pedir(
                    "POST",
                    "%s/storage/v1/object/%s/%s" % (LOCAL, b["id"], urllib.parse.quote(ruta)),
                    ENV["LOCAL_LLAVE_SECRETA"], contenido, tipo or "application/octet-stream",
                    {"x-upsert": "true"})
                total += 1
                if total % 25 == 0:
                    print("  ...%d archivos" % total)
            except Exception as e:  # sigue con los demas
                fallos += 1
                print("  FALLO", b["id"], ruta, e)
    print("Listo. Copiados: %d. Fallos: %d" % (total, fallos))


if __name__ == "__main__":
    main()
