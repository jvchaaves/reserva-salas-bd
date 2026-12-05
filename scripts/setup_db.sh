#!/usr/bin/env bash
# Cria (se preciso) e inicia um cluster PostgreSQL só deste projeto, na
# pasta .pgdata e porta 55432, e recria o banco "reservas" do zero rodando
# todos os scripts SQL em ordem. Não toca em nenhum outro PostgreSQL.
# Funciona em macOS, Linux e Windows (Git Bash). Nas chamadas ao psql a URL
# de conexão vai por último: no Windows, o psql ignora as opções escritas
# depois dela.
set -euo pipefail
source "$(dirname "$0")/env.sh"

if [ ! -f "$PGDATA/PG_VERSION" ]; then
  echo ">> initdb em .pgdata"
  PWFILE="$(mktemp)"; echo postgres_dev > "$PWFILE"
  initdb -D "$PGDATA" -U postgres --auth=scram-sha-256 --pwfile="$PWFILE" \
         --encoding=UTF8 --locale=C >/dev/null
  rm -f "$PWFILE"
  cat >> "$PGDATA/postgresql.conf" <<CONF
listen_addresses = '127.0.0.1'
port = $PGPORT
unix_socket_directories = ''
timezone = 'America/Fortaleza'
log_timezone = 'America/Fortaleza'
CONF
fi

if ! pg_ctl -D "$PGDATA" status >/dev/null 2>&1; then
  echo ">> iniciando PostgreSQL na porta $PGPORT"
  pg_ctl -D "$PGDATA" -l "$PGDATA/server.log" -w start >/dev/null 2>&1 </dev/null \
    || { echo "ERRO: o PostgreSQL não iniciou. Veja $PGDATA/server.log" >&2; exit 1; }
fi

# Recria o banco do projeto (só o "reservas" deste cluster).
dropdb --if-exists --force --maintenance-db="$SU_URL" reservas
# Cria as roles só se ainda não existem (o servidor pode já ter sido usado antes).
if [ -z "$(psql -Atc "SELECT 1 FROM pg_roles WHERE rolname = 'reservas_owner'" "$SU_URL")" ]; then
  psql -q -v ON_ERROR_STOP=1 -f "$RAIZ/sql/00_roles.sql" "$SU_URL"
fi
psql -q -v ON_ERROR_STOP=1 -c "CREATE DATABASE reservas OWNER reservas_owner" "$SU_URL"
psql -q -v ON_ERROR_STOP=1 -c "ALTER DATABASE reservas SET timezone = 'America/Fortaleza'" "$SU_URL"
# No PG15+ o schema public pertence a pg_database_owner, isto é, ao dono do banco.

for f in 01_schema 02_funcoes 03_triggers 04_views 05_seguranca 06_seed 08_indices; do
  echo ">> $f.sql"
  psql -q -v ON_ERROR_STOP=1 -f "$RAIZ/sql/$f.sql" "$OWNER_URL" >/dev/null
done

psql -At -c "SELECT 'reservas: ' || count(*) || ' | logs de auditoria: ' || (SELECT count(*) FROM log_reserva) FROM reserva" "$OWNER_URL"
echo ">> pronto."
