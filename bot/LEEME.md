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
