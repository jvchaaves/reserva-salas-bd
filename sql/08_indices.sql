-- =====================================================================
-- 08_indices.sql — índices criados a partir da análise de EXPLAIN ANALYZE
-- (ver docs/desempenho.md e scripts/explain_antes_depois.sh)
-- =====================================================================
-- O PostgreSQL cria índice sozinho só para PRIMARY KEY, UNIQUE e EXCLUDE.
-- Foreign keys NÃO ganham índice automático.

-- 1. Reservas de um usuário, em ordem de data.
--    Atende v_reservas_usuario (WHERE usuario_id = ? ORDER BY inicio) e a
--    contagem de reservas futuras feita pelo trigger a cada nova reserva.
CREATE INDEX IF NOT EXISTS idx_reserva_usuario_inicio
    ON reserva (usuario_id, lower(periodo));

-- 2. Reservas por data de início, em todas as salas.
--    Índice de EXPRESSÃO: só é usado quando a consulta filtra por
--    lower(periodo) exatamente assim. Atende relatórios por período.
CREATE INDEX IF NOT EXISTS idx_reserva_inicio
    ON reserva (lower(periodo));

ANALYZE reserva;
