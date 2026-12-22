#!/usr/bin/env bash
# Respaldo lógico de PostgreSQL (pg_dump, formato custom) con checksum.
# Uso: ./scripts/backup.sh
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_dir"
set -a; source .env; set +a

backup_dir="${BACKUP_DIR:-$project_dir/backups}"
keep="${BACKUP_KEEP:-7}"
file="$backup_dir/parking-$(date -u +%Y%m%dT%H%M%SZ).dump"
mkdir -p "$backup_dir"

echo "Respaldando ${POSTGRES_DB} en $file ..."
docker compose exec -T database \
  pg_dump --format=custom --no-owner -U "$POSTGRES_USER" -d "$POSTGRES_DB" > "$file"

shasum -a 256 "$file" > "$file.sha256"
echo "Listo: $(du -h "$file" | cut -f1), checksum en $file.sha256"

# Conserva solo los últimos $keep respaldos.
ls -1t "$backup_dir"/parking-*.dump | tail -n +$((keep + 1)) | while read -r old; do
  rm -f "$old" "$old.sha256"
done
