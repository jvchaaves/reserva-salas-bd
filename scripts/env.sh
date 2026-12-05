# Variáveis comuns aos scripts. Uso: source scripts/env.sh
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PG_BIN="${PG_BIN:-/opt/homebrew/opt/postgresql@16/bin}"
export PATH="$PG_BIN:$PATH"
export PGDATA="${PGDATA:-$RAIZ/.pgdata}"
export PGHOST=127.0.0.1
export PGPORT="${PGPORT:-55432}"
export PGDATABASE=reservas
# Senhas de DESENVOLVIMENTO (definidas em sql/00_roles.sql)
export SU_URL="postgresql://postgres:postgres_dev@127.0.0.1:$PGPORT/postgres"
export OWNER_URL="postgresql://reservas_owner:owner_dev_123@127.0.0.1:$PGPORT/reservas"
export APP_URL="postgresql://app_reservas:app_dev_123@127.0.0.1:$PGPORT/reservas"
export LC_ALL="${LC_ALL:-en_US.UTF-8}"   # macOS: o postmaster exige um locale válido
