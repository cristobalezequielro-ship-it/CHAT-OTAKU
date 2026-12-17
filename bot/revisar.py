"""
Bot revisor de imágenes de Chat Otaku (corre en TU PC).

- Mira stickers, fotos del muro y fotos del chat general que esperan aprobación.
- Si una imagen es CLARAMENTE limpia, la aprueba sola.
- Si parece mala o dudosa, NO la toca: se queda en tu panel de Admin para que decidas tú.
- Nunca borra nada ni suspende a nadie.
"""
import io
import os
import sys
import time

import requests
from PIL import Image
from transformers import pipeline

# --- Configuración (viene del archivo .env) ---
def leer_env():
    ruta = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env")
    datos = {}
    if os.path.exists(ruta):
        for linea in open(ruta, encoding="utf-8"):
            linea = linea.strip()
            if linea and not linea.startswith("#") and "=" in linea:
                k, v = linea.split("=", 1)
                datos[k.strip()] = v.strip().strip('"').strip("'")
    return datos

ENV = leer_env()
URL = ENV.get("SUPABASE_URL", "").rstrip("/")
LLAVE = ENV.get("SUPABASE_SERVICE_KEY", "")
UMBRAL_LIMPIO = float(ENV.get("UMBRAL_LIMPIO", "0.03"))  # menos de esto = limpia
ESPERA = int(ENV.get("SEGUNDOS_ENTRE_REVISIONES", "20"))

if not URL or not LLAVE:
    sys.exit("Falta SUPABASE_URL o SUPABASE_SERVICE_KEY en el archivo .env")

CABECERAS = {"apikey": LLAVE, "Authorization": f"Bearer {LLAVE}"}

print("Cargando el modelo (la primera vez baja ~350 MB)...")
try:
    import torch
    dispositivo = 0 if torch.cuda.is_available() else -1
except Exception:
    dispositivo = -1
print("Usando", "la tarjeta de video (GPU)" if dispositivo == 0 else "el procesador (CPU)")
clasificador = pipeline("image-classification", model="Falconsai/nsfw_image_detection", device=dispositivo)


def puntaje_nsfw(imagen):
    """Devuelve la probabilidad (0 a 1) de que la imagen sea sexual/explícita."""
    for r in clasificador(imagen):
        if r["label"].lower() == "nsfw":
            return float(r["score"])
    return 1.0  # si el modelo no responde como esperamos, mejor que lo revise una persona


def pendientes():
    """Lista de (tabla, id, bucket, ruta, filtro_para_aprobar)."""
    cola = []
    def pedir(tabla, filtro, columnas):
        r = requests.get(f"{URL}/rest/v1/{tabla}?{filtro}&select={columnas}&limit=30",
                         headers=CABECERAS, timeout=20)
        r.raise_for_status()
        return r.json()
    for f in pedir("stickers", "aprobado=eq.false", "id,ruta"):
        cola.append(("stickers", f["id"], "stickers", f["ruta"]))
    for f in pedir("medios", "aprobado=eq.false&tipo=eq.foto", "id,ruta"):
        cola.append(("medios", f["id"], "medios", f["ruta"]))
    for f in pedir("mensajes", "aprobado=eq.false&archivo=not.is.null", "id,archivo"):
        cola.append(("mensajes", f["id"], "general", f["archivo"]))
    return cola


def descargar(bucket, ruta):
    r = requests.get(f"{URL}/storage/v1/object/{bucket}/{ruta}", headers=CABECERAS, timeout=30)
    r.raise_for_status()
    imagen = Image.open(io.BytesIO(r.content))
    imagen = imagen.convert("RGB")
    return imagen


def aprobar(tabla, i):
    r = requests.patch(f"{URL}/rest/v1/{tabla}?id=eq.{i}", headers={**CABECERAS, "Content-Type": "application/json"},
                       json={"aprobado": True}, timeout=20)
    r.raise_for_status()


vistos = {}  # lo dudoso no se vuelve a revisar en cada vuelta
while True:
    try:
        for tabla, i, bucket, ruta in pendientes():
            if (tabla, i) in vistos:
                continue
            try:
                p = puntaje_nsfw(descargar(bucket, ruta))
            except Exception as e:
                print(f"[{tabla} {i}] no se pudo leer la imagen ({e}); lo revisa una persona")
                vistos[(tabla, i)] = "error"
                continue
            if p < UMBRAL_LIMPIO:
                aprobar(tabla, i)
                print(f"[{tabla} {i}] limpia ({p:.3f}) -> APROBADA")
            else:
                print(f"[{tabla} {i}] dudosa/mala ({p:.3f}) -> la dejo para el Admin")
            vistos[(tabla, i)] = p
    except Exception as e:
        print("Error de conexión, reintento:", e)
    time.sleep(ESPERA)
