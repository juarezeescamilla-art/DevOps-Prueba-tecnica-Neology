#!/usr/bin/env bash
# Restaura un respaldo de PostgreSQL.
#   ./scripts/restore.sh backups/parking-X.dump          # prueba en una base temporal
#   ./scripts/restore.sh backups/parking-X.dump --apply  # reemplaza la base real
set -euo pipefail

file="${1:?Uso: restore.sh <archivo.dump> [--apply]}"
mode="${2:-check}"

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_dir"
set -a; source .env; set +a

psql() { docker compose exec -T database psql -U "$POSTGRES_USER" -v ON_ERROR_STOP=1 "$@"; }

echo "[1/3] Verificando checksum..."
shasum -a 256 -c "$file.sha256"

counts() {
  psql -d "$1" -At -c "
    select 'vehicles',      count(*) from vehicles union all
    select 'parking_stays', count(*) from parking_stays union all
    select 'flyway_version', max(version)::bigint from flyway_schema_history where success;"
}

if [[ "$mode" != "--apply" ]]; then
  check_db="${POSTGRES_DB}_restore_check"
  echo "[2/3] Restaurando en la base temporal $check_db..."
  psql -d postgres -c "drop database if exists $check_db" -c "create database $check_db" >/dev/null
  docker compose exec -T database pg_restore --no-owner -U "$POSTGRES_USER" -d "$check_db" < "$file"

  echo "[3/3] Conteos del respaldo restaurado:"
  counts "$check_db" | column -t -s '|'
  psql -d postgres -c "drop database $check_db" >/dev/null
  echo "RESTAURACIÓN VERIFICADA. Para aplicarla: $0 $file --apply"
  exit 0
fi

echo "[2/3] Deteniendo el backend y restaurando sobre ${POSTGRES_DB}..."
docker compose stop backend
docker compose exec -T database pg_restore --clean --if-exists --no-owner --single-transaction \
  -U "$POSTGRES_USER" -d "$POSTGRES_DB" < "$file"

echo "[3/3] Iniciando el backend..."
docker compose up -d --wait backend
counts "$POSTGRES_DB" | column -t -s '|'
echo "RESTAURACIÓN APLICADA."
