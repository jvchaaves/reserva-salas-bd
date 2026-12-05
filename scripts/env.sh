# Variáveis comuns aos scripts. Uso: source scripts/env.sh
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Pasta dos binários do PostgreSQL 16. Se PG_BIN não foi definida, procura nos
# locais padrão de cada sistema: Homebrew (macOS), apt (Linux) e o instalador
# oficial (Windows, pelo Git Bash). Se não achar, usa o que estiver no PATH.
if [ -z "${PG_BIN:-}" ]; then
  for dir in /opt/homebrew/opt/postgresql@16/bin /usr/local/opt/postgresql@16/bin \
             /usr/lib/postgresql/16/bin "/c/Program Files/PostgreSQL/16/bin"; do
    if [ -d "$dir" ]; then PG_BIN="$dir"; break; fi
  done
fi
if [ -n "${PG_BIN:-}" ]; then export PATH="$PG_BIN:$PATH"; fi
export PGDATA="${PGDATA:-$RAIZ/.pgdata}"
export PGHOST=127.0.0.1
export PGPORT="${PGPORT:-55432}"
export PGDATABASE=reservas
# Senhas de DESENVOLVIMENTO (definidas em sql/00_roles.sql)
export SU_URL="postgresql://postgres:postgres_dev@127.0.0.1:$PGPORT/postgres"
export OWNER_URL="postgresql://reservas_owner:owner_dev_123@127.0.0.1:$PGPORT/reservas"
export APP_URL="postgresql://app_reservas:app_dev_123@127.0.0.1:$PGPORT/reservas"
export PGCLIENTENCODING=UTF8             # os .sql estão em UTF-8 (no Windows o padrão do cliente é outro)
if [ "$(uname -s)" = "Darwin" ]; then    # macOS: o postmaster exige um locale válido
  export LC_ALL="${LC_ALL:-en_US.UTF-8}"
fi
