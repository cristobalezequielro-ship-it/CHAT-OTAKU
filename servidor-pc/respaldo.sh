#!/bin/bash
# Respaldo diario de la base de datos y los archivos del servidor en tu PC.
# Uso (dentro de WSL, en la carpeta supabase-project):  bash respaldo.sh
# Guarda en ~/respaldos-chatotaku y borra los de mas de 14 dias.
set -e
DEST="$HOME/respaldos-chatotaku"
FECHA=$(date +%Y-%m-%d_%H%M)
mkdir -p "$DEST"
docker exec supabase-db pg_dump -U postgres -d postgres --no-owner | gzip > "$DEST/base_$FECHA.sql.gz"
tar -czf "$DEST/archivos_$FECHA.tar.gz" -C "$(pwd)/volumes" storage 2>/dev/null || true
find "$DEST" -type f -mtime +14 -delete
echo "Respaldo listo en $DEST"
ls -lh "$DEST" | tail -4
