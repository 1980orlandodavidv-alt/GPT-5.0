#!/usr/bin/env bash
# Funciones compartidas por los scripts.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

load_env() {
  if [ -f "$ROOT/.env" ]; then
    set -a
    # shellcheck disable=SC1091
    . "$ROOT/.env"
    set +a
  fi
}

apply_migrations() {
  local url="$1" f
  for f in "$ROOT"/sql/*.sql; do
    echo "  -> $(basename "$f")"
    psql "$url" -v ON_ERROR_STOP=1 -q -f "$f"
  done
}

grant_app_role() {
  local url="$1" role="${WMS_APP_ROLE:-wms_app}"
  psql "$url" -v ON_ERROR_STOP=1 -q <<SQL
GRANT USAGE ON SCHEMA public TO $role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO $role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO $role;
SQL
#!/usr/bin/env bash
# Crea el entorno virtual e instala el paquete con dependencias de desarrollo.
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"

cd "$ROOT"
PYTHON="${PYTHON:-python3}"

if [ ! -d .venv ]; then
  "$PYTHON" -m venv .venv
fi
# shellcheck disable=SC1091
. .venv/bin/activate
python -m pip install --upgrade pip >/dev/null
python -m pip install -e ".[dev]"

if [ ! -f .env ]; then
  cp .env.example .env
  echo "Se creó .env a partir de .env.example. Ajuste las credenciales antes de continuar."
fi
echo "Instalación lista. Siguiente paso: scripts/db_setup.sh"
#!/usr/bin/env bash
# Crea el rol de aplicación y la base de datos, aplica migraciones y permisos.
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env

: "${WMS_ADMIN_DATABASE_URL:?Defina WMS_ADMIN_DATABASE_URL}"
: "${WMS_MIGRATION_DATABASE_URL:?Defina WMS_MIGRATION_DATABASE_URL}"
: "${WMS_APP_PASSWORD:?Defina WMS_APP_PASSWORD}"
APP_ROLE="${WMS_APP_ROLE:-wms_app}"
DB_NAME="${WMS_DB_NAME:-wms}"

role_exists=$(psql "$WMS_ADMIN_DATABASE_URL" -tAc "SELECT 1 FROM pg_roles WHERE rolname = '$APP_ROLE'")
if [ "$role_exists" != "1" ]; then
  echo "Creando rol $APP_ROLE"
  psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q \
    -c "CREATE ROLE $APP_ROLE LOGIN PASSWORD '$WMS_APP_PASSWORD'"
fi

db_exists=$(psql "$WMS_ADMIN_DATABASE_URL" -tAc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'")
if [ "$db_exists" != "1" ]; then
  echo "Creando base $DB_NAME"
  psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q -c "CREATE DATABASE $DB_NAME"
fi

echo "Aplicando migraciones:"
apply_migrations "$WMS_MIGRATION_DATABASE_URL"
grant_app_role "$WMS_MIGRATION_DATABASE_URL"
echo "Base de datos lista."
#!/usr/bin/env bash
# Ejecuta la CLI. Ejemplos: scripts/run.sh demo | scripts/run.sh stock --org <uuid>
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env
exec "$ROOT/.venv/bin/python" -m wms.cli "$@"
#!/usr/bin/env bash
# Recrea la base de pruebas desde cero, aplica migraciones y ejecuta pytest.
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env

: "${WMS_ADMIN_DATABASE_URL:?Defina WMS_ADMIN_DATABASE_URL}"
: "${WMS_TEST_MIGRATION_DATABASE_URL:?Defina WMS_TEST_MIGRATION_DATABASE_URL}"
: "${WMS_TEST_DATABASE_URL:?Defina WMS_TEST_DATABASE_URL}"
TEST_DB="${WMS_TEST_DB_NAME:-wms_test}"

echo "Recreando base de pruebas $TEST_DB"
psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q -c "DROP DATABASE IF EXISTS $TEST_DB WITH (FORCE)"
psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q -c "CREATE DATABASE $TEST_DB"

apply_migrations "$WMS_TEST_MIGRATION_DATABASE_URL"
grant_app_role "$WMS_TEST_MIGRATION_DATABASE_URL"

export WMS_TEST_DATABASE_URL
"$ROOT/.venv/bin/python" -m pytest -q "$@"
#!/usr/bin/env bash
# Ejecuta la CLI. Ejemplos: scripts/run.sh demo | scripts/run.sh stock --org <uuid>
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env
exec "$ROOT/.venv/bin/python" -m wms.cli "$@"
#!/usr/bin/env bash
# Recrea la base de pruebas desde cero, aplica migraciones y ejecuta pytest.
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env

: "${WMS_ADMIN_DATABASE_URL:?Defina WMS_ADMIN_DATABASE_URL}"
: "${WMS_TEST_MIGRATION_DATABASE_URL:?Defina WMS_TEST_MIGRATION_DATABASE_URL}"
: "${WMS_TEST_DATABASE_URL:?Defina WMS_TEST_DATABASE_URL}"
TEST_DB="${WMS_TEST_DB_NAME:-wms_test}"

echo "Recreando base de pruebas $TEST_DB"
psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q -c "DROP DATABASE IF EXISTS $TEST_DB WITH (FORCE)"
psql "$WMS_ADMIN_DATABASE_URL" -v ON_ERROR_STOP=1 -q -c "CREATE DATABASE $TEST_DB"

apply_migrations "$WMS_TEST_MIGRATION_DATABASE_URL"
grant_app_role "$WMS_TEST_MIGRATION_DATABASE_URL"

export WMS_TEST_DATABASE_URL
"$ROOT/.venv/bin/python" -m pytest -q "$@"
#!/usr/bin/env bash
# Respaldo en formato custom. Usa un rol con BYPASSRLS: el rol de aplicación vería solo sus filas.
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env

: "${WMS_BACKUP_DATABASE_URL:?Defina WMS_BACKUP_DATABASE_URL (superusuario)}"
DEST="${WMS_BACKUP_DIR:-$ROOT/backups}"
KEEP_DAYS="${WMS_BACKUP_KEEP_DAYS:-14}"
mkdir -p "$DEST"

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="$DEST/wms-$STAMP.dump"
pg_dump --format=custom --no-owner --file "$OUT" "$WMS_BACKUP_DATABASE_URL"
find "$DEST" -name 'wms-*.dump' -mtime +"$KEEP_DAYS" -delete
echo "Respaldo creado: $OUT"
#!/usr/bin/env bash
# Uso: scripts/restore.sh backups/wms-XXXX.dump
set -euo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/_lib.sh"
load_env

FILE="${1:?Indique el archivo .dump}"
: "${WMS_BACKUP_DATABASE_URL:?Defina WMS_BACKUP_DATABASE_URL (superusuario)}"

read -r -p "Esto reemplazará los datos en la base destino. Escriba SI para continuar: " confirm
[ "$confirm" = "SI" ] || { echo "Cancelado."; exit 1; }

pg_restore --clean --if-exists --no-owner --dbname "$WMS_BACKUP_DATABASE_URL" "$FILE"
echo "Restauración completa desde $FILE"
