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

    -- Limites das colunas (DOMAIN quantidade_positiva e VARCHAR(200)): sem
    -- estas conferências o usuário veria o erro interno do PostgreSQL.
    IF p_qtd_participantes <= 0 THEN
        RAISE EXCEPTION 'A quantidade de participantes deve ser maior que zero (informado: %).',
            p_qtd_participantes;
    END IF;

    IF length(trim(p_finalidade)) > 200 THEN
        RAISE EXCEPTION 'A finalidade deve ter no máximo 200 caracteres (informados: %).',
            length(trim(p_finalidade));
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

    -- Com duas sessões ao mesmo tempo, a conferência acima não vê a reserva
    -- ainda não confirmada da outra e quem recusa é o EXCLUDE. O bloco
    -- EXCEPTION só troca a mensagem interna da constraint por uma clara; o
    -- código do erro (exclusion_violation) e o nome da constraint continuam.
    BEGIN
        INSERT INTO reserva (usuario_id, sala_id, periodo, qtd_participantes, finalidade)
        VALUES (p_usuario_id, varSala.id, varPeriodo, p_qtd_participantes, trim(p_finalidade))
        RETURNING id INTO varId;
    EXCEPTION
        WHEN exclusion_violation THEN
            RAISE EXCEPTION 'Conflito de horário: a sala % acabou de ser reservada por outra pessoa entre % e %. Consulte a agenda da sala.',
                varSala.codigo, to_char(p_inicio, 'DD/MM/YYYY HH24:MI'), to_char(p_fim, 'HH24:MI')
                USING ERRCODE = 'exclusion_violation', CONSTRAINT = 'sem_conflito';
    END;

    RETURN varId;
END
$$;

-- ---------------------------------------------------------------------
-- cancelar_reserva: só o dono (ou um ADMIN) cancela, e só antes do início.
-- Não apaga a linha: muda o status. O EXCLUDE só considera reservas
-- ATIVAS, então o horário fica livre na hora.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION cancelar_reserva(
    p_reserva_id  INTEGER,
    p_usuario_id  INTEGER,
    p_motivo      VARCHAR DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    varReserva  reserva%ROWTYPE;
    varTipo     usuario.tipo%TYPE;
BEGIN
    IF length(trim(p_motivo)) > 200 THEN
        RAISE EXCEPTION 'O motivo do cancelamento deve ter no máximo 200 caracteres (informados: %).',
            length(trim(p_motivo));
    END IF;

    -- FOR UPDATE trava a linha: dois cancelamentos ao mesmo tempo não se atropelam.
    SELECT * INTO varReserva FROM reserva WHERE id = p_reserva_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva % não existe.', p_reserva_id;
    END IF;

    SELECT tipo INTO varTipo FROM usuario WHERE id = p_usuario_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Usuário % não existe.', p_usuario_id;
    END IF;

    IF varReserva.usuario_id <> p_usuario_id AND varTipo <> 'ADMIN' THEN
        RAISE EXCEPTION 'A reserva % pertence a outro usuário; só o dono ou um administrador pode cancelá-la.',
            p_reserva_id;
    ELSIF varReserva.status = 'CANCELADA' THEN
        RAISE EXCEPTION 'A reserva % já está cancelada.', p_reserva_id;
    ELSIF lower(varReserva.periodo) <= now() THEN
        RAISE EXCEPTION 'A reserva % já começou ou terminou e não pode mais ser cancelada.', p_reserva_id;
    END IF;

    UPDATE reserva
       SET status = 'CANCELADA',
           cancelada_em = now(),
           motivo_cancelamento = nullif(trim(p_motivo), '')
     WHERE id = p_reserva_id;
END
$$;

-- ---------------------------------------------------------------------
-- taxa_ocupacao: % das horas de funcionamento do mês em que a sala ficou
-- reservada (só reservas ATIVAS). Como toda reserva começa e termina no
-- mesmo dia, ela pertence ao mês em que começa.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION taxa_ocupacao(p_sala_id INTEGER, p_mes DATE)
RETURNS NUMERIC
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    inicioMes  TIMESTAMPTZ;
    fimMes     TIMESTAMPTZ;
    horas      NUMERIC;
BEGIN
    IF p_mes IS NULL THEN
        RAISE EXCEPTION 'Informe o mês.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
        RAISE EXCEPTION 'Sala % não existe.', p_sala_id;
    END IF;

    -- O mês começa à meia-noite de Fortaleza, como na mv_ocupacao_mensal,
    -- e não no fuso de quem está conectado.
    inicioMes := date_trunc('month', p_mes)::TIMESTAMP AT TIME ZONE 'America/Fortaleza';
    fimMes    := (date_trunc('month', p_mes) + INTERVAL '1 month')::TIMESTAMP AT TIME ZONE 'America/Fortaleza';

    SELECT COALESCE(SUM(extract(epoch FROM upper(periodo) - lower(periodo))), 0) / 3600
      INTO horas
      FROM reserva
     WHERE sala_id = p_sala_id
       AND status  = 'ATIVA'
       AND lower(periodo) >= inicioMes
       AND lower(periodo) <  fimMes;

    RETURN round(100 * horas / horas_disponiveis_mes(p_mes), 2);
END
$$;
