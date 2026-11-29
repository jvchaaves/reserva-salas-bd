#!/usr/bin/env bash
# Para o PostgreSQL do projeto.
set -euo pipefail
source "$(dirname "$0")/env.sh"
pg_ctl -D "$PGDATA" stop -m fast
