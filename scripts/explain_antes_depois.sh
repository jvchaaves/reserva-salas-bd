#!/usr/bin/env bash
# Mede as consultas-alvo SEM os índices do 08_indices.sql e depois COM eles.
# Saída em docs/explain/antes.txt e docs/explain/depois.txt.
set -euo pipefail
source "$(dirname "$0")/env.sh"
OUT="$RAIZ/docs/explain"; mkdir -p "$OUT"

CONSULTAS=$(cat <<'SQL'
\echo '=== Q1: reservas de um usuário (v_reservas_usuario) ==='
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT * FROM v_reservas_usuario WHERE usuario_id = 42 ORDER BY inicio DESC;

\echo '=== Q2: contagem feita pelo trigger a cada nova reserva ==='
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT count(*) FROM reserva
 WHERE usuario_id = 42 AND status = 'ATIVA' AND lower(periodo) > now();

\echo '=== Q3: reservas de uma semana em todas as salas ==='
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT r.id, s.codigo, r.periodo
  FROM reserva r JOIN sala s ON s.id = r.sala_id
 WHERE lower(r.periodo) >= current_date - 30
   AND lower(r.periodo) <  current_date - 23
 ORDER BY lower(r.periodo);
SQL
)

rodar() {  # aquece o cache uma vez e mede na segunda execução
  printf '%s\n' "$CONSULTAS" | psql "$OWNER_URL" -q -f - >/dev/null
  printf '%s\n' "$CONSULTAS" | psql "$OWNER_URL" -q -f -
}

echo ">> ANTES: removendo índices"
psql "$OWNER_URL" -q -c "DROP INDEX IF EXISTS idx_reserva_usuario_inicio, idx_reserva_inicio; ANALYZE reserva;"
{ echo "-- índices existentes em reserva:"; psql "$OWNER_URL" -At -c "SELECT indexname FROM pg_indexes WHERE tablename='reserva'"; echo; rodar; } > "$OUT/antes.txt" 2>&1

echo ">> DEPOIS: criando índices"
psql "$OWNER_URL" -q -f "$RAIZ/sql/08_indices.sql"
{ echo "-- índices existentes em reserva:"; psql "$OWNER_URL" -At -c "SELECT indexname FROM pg_indexes WHERE tablename='reserva'"; echo; rodar; } > "$OUT/depois.txt" 2>&1

grep -E "===|Execution Time|Scan on|Scan using" "$OUT/antes.txt"  | sed 's/^/ANTES  /'
grep -E "===|Execution Time|Scan on|Scan using" "$OUT/depois.txt" | sed 's/^/DEPOIS /'
