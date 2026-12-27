"""
Bot revisor de imágenes de Chat Otaku (corre en TU PC).

- Mira stickers, fotos del muro y fotos del chat general que esperan aprobación.
- Si una imagen es CLARAMENTE limpia, la aprueba sola.
- Si parece mala o dudosa, NO la toca: se queda en tu panel de Admin para que decidas tú.
- Fotos y portadas de perfil: no esperan aprobación, pero el bot las revisa después.
  Si parece desnudo claro, las quita y avisa al Admin; si es dudosa, solo avisa al Admin.
- Limpieza (cada 30 min): borra archivos viejos que nadie reportó
  (de una vez: 7 días, videos: 3 días, fotos del chat general al salir de los últimos 60 mensajes).
- Nunca suspende a nadie.
"""
import io
import json
import os
import sys
import time
from datetime import datetime, timedelta, timezone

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
UMBRAL_QUITAR = float(ENV.get("UMBRAL_QUITAR", "0.85"))  # perfil: desde aquí se quita sola
UMBRAL_AVISO = float(ENV.get("UMBRAL_AVISO", "0.30"))    # perfil: desde aquí avisa al Admin
LIMPIEZA_CADA = int(ENV.get("SEGUNDOS_ENTRE_LIMPIEZAS", "1800"))
DIAS_UNA_VEZ = int(ENV.get("DIAS_UNA_VEZ", "7"))
DIAS_VIDEOS = int(ENV.get("DIAS_VIDEOS", "3"))
MENSAJES_VISIBLES = 60  # el chat general muestra los últimos 60
SOLO_MOSTRAR = ENV.get("SOLO_MOSTRAR", "no").lower() == "si"  # "si" = no borra, solo cuenta lo que borraría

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


ARCHIVO_VISTOS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vistos.json")


def cargar_vistos():
    try:
        return set(json.load(open(ARCHIVO_VISTOS, encoding="utf-8")))
    except Exception:
        return set()


def guardar_vistos(conjunto):
    try:
        json.dump(sorted(conjunto), open(ARCHIVO_VISTOS, "w", encoding="utf-8"))
    except Exception as e:
        print("No se pudo guardar vistos.json:", e)


def pedir(ruta):
    r = requests.get(f"{URL}/rest/v1/{ruta}", headers=CABECERAS, timeout=30)
    r.raise_for_status()
    return r.json()


def cambiar(tabla, filtro, datos):
    r = requests.patch(f"{URL}/rest/v1/{tabla}?{filtro}", headers={**CABECERAS, "Content-Type": "application/json"},
                       json=datos, timeout=20)
    r.raise_for_status()


def borrar_fila(tabla, filtro):
    r = requests.delete(f"{URL}/rest/v1/{tabla}?{filtro}", headers=CABECERAS, timeout=20)
    r.raise_for_status()


def borrar_archivo(bucket, ruta):
    r = requests.delete(f"{URL}/storage/v1/object/{bucket}/{ruta}", headers=CABECERAS, timeout=20)
    if r.status_code not in (200, 204, 400, 404):  # 404 = ya no estaba
        r.raise_for_status()


def avisar_admin(usuario, motivo):
    r = requests.post(f"{URL}/rest/v1/alertas_admin", headers={**CABECERAS, "Content-Type": "application/json"},
                      json={"usuario": usuario, "motivo": motivo}, timeout=20)
    r.raise_for_status()


def revisar_perfiles(vistos):
    """Fotos y portadas de perfil: se publican sin esperar, el bot las revisa después."""
    filas = pedir("perfiles?select=id,foto,fondo&or=(foto.not.is.null,fondo.not.is.null)&limit=2000")
    for f in filas:
        for columna, nombre in (("foto", "foto de perfil"), ("fondo", "portada")):
            ruta = f.get(columna)
            if not ruta or ruta.startswith("http"):
                continue
            clave = f"{columna}:{ruta}"
            if clave in vistos:
                continue
            try:
                p = puntaje_nsfw(descargar("fotos", ruta))
            except Exception as e:
                print(f"[{nombre} {f['id']}] no se pudo leer ({e})")
                continue
            vistos.add(clave)
            if p >= UMBRAL_QUITAR:
                print(f"[{nombre} {f['id']}] posible desnudo ({p:.2f}) -> la quito y aviso al Admin")
                if not SOLO_MOSTRAR:
                    cambiar("perfiles", f"id=eq.{f['id']}", {columna: None})
                    borrar_archivo("fotos", ruta)
                    if columna == "foto":
                        i = ruta.rfind(".")
                        borrar_archivo("fotos", (ruta[:i] if i >= 0 else ruta) + "_s.jpg")
                    avisar_admin(f["id"], f"El bot quitó la {nombre} por posible desnudo (puntaje {p:.2f})")
            elif p >= UMBRAL_AVISO:
                print(f"[{nombre} {f['id']}] dudosa ({p:.2f}) -> aviso al Admin")
                if not SOLO_MOSTRAR:
                    avisar_admin(f["id"], f"Revisa su {nombre}: el bot la ve dudosa (puntaje {p:.2f})")
    guardar_vistos(vistos)


def iso(dias):
    return (datetime.now(timezone.utc) - timedelta(days=dias)).strftime("%Y-%m-%dT%H:%M:%SZ")


def limpieza():
    """Borra archivos viejos. Lo que alguien reportó NO se toca."""
    cuenta = {"una_vez": 0, "videos": 0, "general": 0, "muro": 0}

    def reportado_privado(i):
        return bool(pedir(f"reportes_privado?mensaje=eq.{i}&select=id&limit=1"))

    # Privados: de una vez (7 días) y videos (3 días)
    consultas = [
        ("una_vez", f"privados?una_vez=eq.true&archivo=not.is.null&borrado=eq.false&creado=lt.{iso(DIAS_UNA_VEZ)}&select=id,archivo&limit=200"),
        ("videos", f"privados?tipo=eq.video&archivo=not.is.null&borrado=eq.false&creado=lt.{iso(DIAS_VIDEOS)}&select=id,archivo&limit=200"),
    ]
    for etiqueta, q in consultas:
        for f in pedir(q):
            if reportado_privado(f["id"]):
                continue
            cuenta[etiqueta] += 1
            if not SOLO_MOSTRAR:
                borrar_archivo("privados", f["archivo"])
                cambiar("privados", f"id=eq.{f['id']}", {"borrado": True})

    # Videos del muro / galería (3 días)
    for f in pedir(f"medios?tipo=eq.video&creado=lt.{iso(DIAS_VIDEOS)}&select=id,ruta&limit=200"):
        if pedir(f"reportes_medio?medio=eq.{f['id']}&select=id&limit=1"):
            continue
        cuenta["muro"] += 1
        if not SOLO_MOSTRAR:
            borrar_archivo("medios", f["ruta"])
            borrar_fila("medios", f"id=eq.{f['id']}")

    # Fotos del chat general: cuando salen de los últimos 60 mensajes
    corte = pedir(f"mensajes?select=id&order=id.desc&limit=1&offset={MENSAJES_VISIBLES}")
    if corte:
        for f in pedir(f"mensajes?archivo=not.is.null&id=lte.{corte[0]['id']}&select=id,archivo&limit=200"):
            if pedir(f"reportes?mensaje=eq.{f['id']}&select=id&limit=1"):
                continue
            cuenta["general"] += 1
            if not SOLO_MOSTRAR:
                borrar_archivo("general", f["archivo"])
                cambiar("mensajes", f"id=eq.{f['id']}", {"archivo": None, "tipo": None})

    verbo = "borraría" if SOLO_MOSTRAR else "borré"
    print(f"[limpieza] {verbo}: de una vez {cuenta['una_vez']}, videos {cuenta['videos']}, muro {cuenta['muro']}, chat general {cuenta['general']}")


vistos = {}  # lo dudoso no se vuelve a revisar en cada vuelta
vistos_perfil = cargar_vistos()
ultima_limpieza = 0.0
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
        revisar_perfiles(vistos_perfil)
    except Exception as e:
        print("Error de conexión, reintento:", e)
    if time.time() - ultima_limpieza > LIMPIEZA_CADA:
        try:
            limpieza()
            ultima_limpieza = time.time()
        except Exception as e:
            print("Error en la limpieza, reintento luego:", e)
            ultima_limpieza = time.time() - LIMPIEZA_CADA + 300
    time.sleep(ESPERA)
