-- =====================================================================
-- 05_seguranca.sql — permissões da role app_reservas
-- =====================================================================
-- Objetivo: a aplicação NÃO enxerga tabelas. Ela só pode:
--   * SELECT nas visões (v_agenda_dia, v_reservas_usuario, v_salas,
--     v_usuarios, mv_ocupacao_mensal);
--   * EXECUTE nas functions da aplicação (criar_reserva, cancelar_reserva,
--     taxa_ocupacao, atualizar_ocupacao_mensal).
-- Se a aplicação for invadida (ex.: SQL injection), o atacante não
-- consegue apagar reservas nem burlar regras com INSERT direto.
-- =====================================================================

-- Banco: só quem foi autorizado conecta.
REVOKE ALL     ON DATABASE reservas FROM PUBLIC;
GRANT  CONNECT ON DATABASE reservas TO app_reservas;

-- Schema: a app pode usar o schema, mas não criar nada nele.
REVOKE ALL   ON SCHEMA public FROM PUBLIC;
GRANT  USAGE ON SCHEMA public TO app_reservas;

-- Tabelas e sequências: nada para ninguém além do dono.
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;

-- Functions: por padrão o PostgreSQL dá EXECUTE a todos (PUBLIC).
-- Retiramos de todas as functions do projeto...
REVOKE EXECUTE ON FUNCTION
    horas_disponiveis_mes(DATE),
    criar_reserva(INTEGER, VARCHAR, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER, VARCHAR),
    cancelar_reserva(INTEGER, INTEGER, VARCHAR),
    taxa_ocupacao(INTEGER, DATE),
    atualizar_ocupacao_mensal(),
    trg_reserva_regras(),
    trg_reserva_auditoria()
FROM PUBLIC;

-- ...e devolvemos só o que a aplicação usa.
GRANT SELECT ON v_agenda_dia, v_reservas_usuario, v_salas, v_usuarios, mv_ocupacao_mensal
    TO app_reservas;

GRANT EXECUTE ON FUNCTION
    criar_reserva(INTEGER, VARCHAR, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER, VARCHAR),
    cancelar_reserva(INTEGER, INTEGER, VARCHAR),
    taxa_ocupacao(INTEGER, DATE),
    atualizar_ocupacao_mensal()
TO app_reservas;
