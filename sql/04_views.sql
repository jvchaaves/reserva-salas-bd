-- =====================================================================
-- 04_views.sql — visões e visão materializada
-- =====================================================================
-- Visão = tabela virtual: a consulta roda de novo a cada SELECT, então os
-- dados estão sempre atualizados. Ela executa com os privilégios do DONO
-- da visão: por isso a app_reservas lê a visão sem ter SELECT nas tabelas.
-- As datas são convertidas para o horário local com AT TIME ZONE.
-- =====================================================================

-- ---------------------------------------------------------------------
-- v_agenda_dia — agenda de cada sala por dia (funcionalidade 1 da app)
-- Uso: SELECT * FROM v_agenda_dia WHERE sala_codigo = 'LAB-01' AND dia = '2026-12-03';
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_agenda_dia AS
SELECT
    S.codigo                                                   AS sala_codigo,
    S.nome                                                     AS sala_nome,
    (lower(R.periodo) AT TIME ZONE 'America/Fortaleza')::DATE  AS dia,
    (lower(R.periodo) AT TIME ZONE 'America/Fortaleza')::TIME  AS inicio,
    (upper(R.periodo) AT TIME ZONE 'America/Fortaleza')::TIME  AS fim,
    R.id                                                       AS reserva_id,
    U.nome                                                     AS responsavel,
    R.finalidade,
    R.qtd_participantes
FROM reserva R
INNER JOIN sala    S ON S.id = R.sala_id
INNER JOIN usuario U ON U.id = R.usuario_id
WHERE R.status = 'ATIVA';

-- ---------------------------------------------------------------------
-- v_reservas_usuario — histórico e reservas futuras de cada usuário.
-- "situacao" é calculada na consulta (não é coluna): guardá-la geraria um
-- dado que fica desatualizado sozinho com o passar do tempo.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_reservas_usuario AS
SELECT
    R.id                                                 AS reserva_id,
    U.id                                                 AS usuario_id,
    U.nome                                               AS usuario_nome,
    U.tipo                                               AS usuario_tipo,
    S.codigo                                             AS sala_codigo,
    S.nome                                               AS sala_nome,
    lower(R.periodo) AT TIME ZONE 'America/Fortaleza'    AS inicio,
    upper(R.periodo) AT TIME ZONE 'America/Fortaleza'    AS fim,
    R.finalidade,
    R.qtd_participantes,
    R.status,
    CASE
        WHEN R.status = 'CANCELADA'      THEN 'CANCELADA'
        WHEN lower(R.periodo) > now()    THEN 'FUTURA'
        WHEN upper(R.periodo) > now()    THEN 'EM ANDAMENTO'
        ELSE                                  'REALIZADA'
    END                                                  AS situacao,
    R.motivo_cancelamento
FROM reserva R
INNER JOIN usuario U ON U.id = R.usuario_id
INNER JOIN sala    S ON S.id = R.sala_id;

-- ---------------------------------------------------------------------
-- v_salas e v_usuarios — listas para a aplicação montar os formulários
-- (a app não tem acesso às tabelas, só às visões).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_salas AS
SELECT S.codigo, S.nome, S.tipo, S.bloco, S.capacidade,
       (SELECT COUNT(*) FROM sala_recurso SR WHERE SR.sala_id = S.id) AS qtd_recursos
FROM sala S
WHERE S.ativa;

CREATE OR REPLACE VIEW v_usuarios AS
SELECT id, nome, matricula, tipo
FROM usuario
WHERE ativo;
