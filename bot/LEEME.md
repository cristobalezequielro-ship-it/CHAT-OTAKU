# Bot revisor de imágenes (para tu PC)

Aprueba solo las imágenes claramente limpias. Lo dudoso se queda en el panel de Admin.

## Pasos (Windows)
1. Instala Python 3.11 desde python.org (marca "Add Python to PATH").
2. Abre la carpeta `bot` en el Explorador, escribe `cmd` en la barra de arriba y Enter.
3. Escribe, uno por uno:
   - `python -m venv venv`
   - `venv\Scripts\activate`
   - `pip install -r requirements.txt`
   (Para usar la GTX 1660 instala torch con CUDA: pip install torch --index-url https://download.pytorch.org/whl/cu121)
4. Copia `.env.example` como `.env`. Abre `.env` con el Bloc de notas y pon:
   - `SUPABASE_URL`: Supabase > Project Settings > API > Project URL.
   - `SUPABASE_SERVICE_KEY`: la llave **secret** de esa misma pantalla. Solo va en este archivo.
5. Corre: `python revisar.py`. Déjalo abierto. Para parar: Ctrl+C.

## Qué hace el bot (v2)
- **Stickers, fotos del muro y del chat general:** aprueba solas las claramente limpias; lo dudoso queda en Admin > Pendientes.
- **Fotos y portadas de perfil:** se publican sin esperar. El bot las revisa después: si parecen desnudo claro las quita y avisa en Admin > Alertas; si son dudosas solo avisa.
- **Limpieza cada 30 min** (nada reportado se borra): fotos/audios de una vez a los 7 días, videos a los 3 días, fotos del chat general cuando salen de los últimos 60 mensajes.
- La primera vez pon `SOLO_MOSTRAR=si` en `.env` para ver cuánto borraría sin borrar nada. Luego cámbialo a `no`.
- Necesita la PC prendida. Si no corre, nada se borra (solo se acumula) y los stickers nuevos esperan en Pendientes.
