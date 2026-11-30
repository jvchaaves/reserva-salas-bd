-- =====================================================================
-- 02_funcoes.sql — functions em PL/pgSQL chamadas pela aplicação
-- =====================================================================
-- As functions da aplicação são SECURITY DEFINER: executam com os
-- privilégios do dono do banco. Assim a role app_reservas consegue criar
-- e cancelar reservas SEM ter permissão direta nas tabelas.
-- "SET search_path" fixo impede que alguém troque as tabelas usadas pela
-- function criando objetos com o mesmo nome em outro schema.
-- =====================================================================

-- ---------------------------------------------------------------------
-- horas_disponiveis_mes: horas em que uma sala pode ser usada no mês
-- (dias do mês × 15 h, das 07:00 às 22:00). Usada pela taxa de ocupação.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION horas_disponiveis_mes(p_mes DATE)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    horas_por_dia CONSTANT INTEGER := 15;
    inicio_mes    DATE;
    dias          INTEGER;
BEGIN
    inicio_mes := date_trunc('month', p_mes)::DATE;
    dias := (inicio_mes + INTERVAL '1 month')::DATE - inicio_mes;
    RETURN dias * horas_por_dia;
END
$$;

-- ---------------------------------------------------------------------
-- criar_reserva: valida e insere. Retorna o id da nova reserva.
-- Roda dentro da transação de quem chamou: se qualquer passo falhar,
-- nada fica gravado. As regras que valem para QUALQUER inserção
-- (duração, horário, capacidade, limite) estão no trigger; aqui ficam
-- as regras do ato de reservar, com mensagens claras.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION criar_reserva(
    p_usuario_id        INTEGER,
    p_sala_codigo       VARCHAR,
    p_inicio            TIMESTAMPTZ,
    p_fim               TIMESTAMPTZ,
    p_qtd_participantes INTEGER,
    p_finalidade        VARCHAR
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    varSala      sala%ROWTYPE;
    varPeriodo   reserva.periodo%TYPE;
    varId        reserva.id%TYPE;
BEGIN
    IF p_usuario_id IS NULL OR p_sala_codigo IS NULL OR p_inicio IS NULL
       OR p_fim IS NULL OR p_qtd_participantes IS NULL THEN
        RAISE EXCEPTION 'Dados incompletos: usuário, sala, início, fim e participantes são obrigatórios.';
    END IF;

    IF p_finalidade IS NULL OR length(trim(p_finalidade)) = 0 THEN
        RAISE EXCEPTION 'Informe a finalidade da reserva.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM usuario WHERE id = p_usuario_id) THEN
        RAISE EXCEPTION 'Usuário % não existe.', p_usuario_id;
    END IF;

    SELECT * INTO varSala FROM sala WHERE codigo = upper(trim(p_sala_codigo));
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala "%" não existe. Consulte a lista de salas.', p_sala_codigo;
    END IF;

    IF p_fim <= p_inicio THEN
        RAISE EXCEPTION 'O horário de término (%) deve ser depois do início (%).',
            to_char(p_fim, 'DD/MM/YYYY HH24:MI'), to_char(p_inicio, 'DD/MM/YYYY HH24:MI');
    END IF;

    IF p_inicio <= now() THEN
        RAISE EXCEPTION 'Não é possível reservar no passado (início em %).',
            to_char(p_inicio, 'DD/MM/YYYY HH24:MI');
    END IF;

    varPeriodo := tstzrange(p_inicio, p_fim, '[)');

    -- Conferência para dar uma mensagem clara. Quem GARANTE que não haverá
    -- sobreposição é a constraint EXCLUDE, inclusive com duas sessões ao
    -- mesmo tempo (uma não enxerga a reserva ainda não confirmada da outra).
    IF EXISTS (SELECT 1 FROM reserva
                WHERE sala_id = varSala.id
                  AND status = 'ATIVA'
                  AND periodo && varPeriodo) THEN
        RAISE EXCEPTION 'Conflito de horário: a sala % já está reservada entre % e %. Consulte a agenda da sala.',
            varSala.codigo, to_char(p_inicio, 'DD/MM/YYYY HH24:MI'), to_char(p_fim, 'HH24:MI');
    END IF;

    INSERT INTO reserva (usuario_id, sala_id, periodo, qtd_participantes, finalidade)
    VALUES (p_usuario_id, varSala.id, varPeriodo, p_qtd_participantes, trim(p_finalidade))
    RETURNING id INTO varId;

    RETURN varId;
END
$$;
