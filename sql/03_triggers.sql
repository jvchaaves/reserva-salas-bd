-- =====================================================================
-- 03_triggers.sql — gatilho de regra de negócio e gatilho de auditoria
-- =====================================================================
-- No PostgreSQL um gatilho tem duas partes: uma function que RETURNS
-- TRIGGER (a ação) e o CREATE TRIGGER que a liga à tabela (momento,
-- evento e tipo).

-- ---------------------------------------------------------------------
-- (b) GATILHO DE REGRA DE NEGÓCIO — BEFORE INSERT OR UPDATE, FOR EACH ROW
-- Vale para QUALQUER caminho de escrita (function, psql, carga), por isso
-- as regras ficam aqui e não na aplicação:
--   1. duração entre 30 min e 4 h;
--   2. dentro do horário de funcionamento (07:00–22:00) e no mesmo dia;
--   3. sala ativa e com capacidade para os participantes;
--   4. usuário ativo;
--   5. no máximo 3 reservas ATIVAS FUTURAS por usuário;
--   6. reserva cancelada não volta a ficar ativa.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_reserva_regras()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    duracaoMinima  CONSTANT INTERVAL := INTERVAL '30 minutes';
    duracaoMaxima  CONSTANT INTERVAL := INTERVAL '4 hours';
    abertura       CONSTANT TIME     := TIME '07:00';
    fechamento     CONSTANT TIME     := TIME '22:00';
    maxFuturas     CONSTANT INTEGER  := 3;
    varSala        sala%ROWTYPE;
    varAtivo       usuario.ativo%TYPE;
    varInicio      TIMESTAMP;   -- hora local, para comparar com 07:00 e 22:00
    varFim         TIMESTAMP;
    varDuracao     INTERVAL;
    varFuturas     INTEGER;
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.status = 'CANCELADA' AND NEW.status = 'ATIVA' THEN
        RAISE EXCEPTION 'A reserva % foi cancelada e não pode ser reativada; crie uma nova.', OLD.id;
    END IF;

    -- 1. Duração
    varDuracao := upper(NEW.periodo) - lower(NEW.periodo);
    IF varDuracao < duracaoMinima OR varDuracao > duracaoMaxima THEN
        RAISE EXCEPTION 'Duração inválida (%): uma reserva deve durar entre 30 minutos e 4 horas.',
            to_char(varDuracao, 'HH24"h"MI');
    END IF;

    -- 2. Horário de funcionamento, no fuso da instituição
    varInicio := lower(NEW.periodo) AT TIME ZONE 'America/Fortaleza';
    varFim    := upper(NEW.periodo) AT TIME ZONE 'America/Fortaleza';
    IF varInicio::DATE <> varFim::DATE
       OR varInicio::TIME < abertura
       OR varFim::TIME > fechamento THEN
        RAISE EXCEPTION 'Fora do horário de funcionamento: reservas só entre 07:00 e 22:00, no mesmo dia.';
    END IF;

    -- 3. Sala ativa e capacidade
    SELECT * INTO varSala FROM sala WHERE id = NEW.sala_id;
    IF NOT varSala.ativa THEN
        RAISE EXCEPTION 'A sala % está desativada e não aceita reservas.', varSala.codigo;
    ELSIF NEW.qtd_participantes > varSala.capacidade THEN
        RAISE EXCEPTION 'Capacidade excedida: a sala % comporta % pessoas e foram informados % participantes.',
            varSala.codigo, varSala.capacidade, NEW.qtd_participantes;
    END IF;

    -- 4. Usuário ativo.
    -- FOR UPDATE trava a linha do usuário até o fim da transação. Assim, duas
    -- reservas simultâneas do MESMO usuário são feitas uma depois da outra:
    -- sem isso, as duas poderiam contar 2 reservas ao mesmo tempo e ambas
    -- inserir a 3ª, deixando o usuário com 4.
    SELECT ativo INTO varAtivo FROM usuario WHERE id = NEW.usuario_id FOR UPDATE;
    IF NOT varAtivo THEN
        RAISE EXCEPTION 'O usuário % está inativo e não pode reservar.', NEW.usuario_id;
    END IF;

    -- 5. Limite de reservas futuras
    IF lower(NEW.periodo) > now() THEN
        SELECT COUNT(*) INTO varFuturas
          FROM reserva
         WHERE usuario_id = NEW.usuario_id
           AND status = 'ATIVA'
           AND lower(periodo) > now()
           AND id <> NEW.id;

        IF varFuturas >= maxFuturas THEN
            RAISE EXCEPTION 'Limite atingido: o usuário % já tem % reservas ativas futuras (máximo %). Cancele uma antes de criar outra.',
                NEW.usuario_id, varFuturas, maxFuturas;
        END IF;
    END IF;

    RETURN NEW;
END
$$;

-- WHEN: o gatilho só roda para reservas ATIVAS; UPDATE OF: só quando muda
-- uma coluna que afeta as regras.
CREATE TRIGGER reserva_regras
    BEFORE INSERT OR UPDATE OF periodo, sala_id, usuario_id, qtd_participantes, status
    ON reserva
    FOR EACH ROW
    WHEN (NEW.status = 'ATIVA')
    EXECUTE FUNCTION trg_reserva_regras();

-- ---------------------------------------------------------------------
-- (a) GATILHO DE AUDITORIA — AFTER INSERT OR UPDATE OR DELETE, FOR EACH ROW
-- AFTER: só registra o que foi de fato gravado (se a regra barrar no
-- BEFORE ou o EXCLUDE recusar, não há log). O log faz parte da mesma
-- transação: se ela sofrer ROLLBACK, o log some junto.
-- TG_OP diz qual comando disparou o gatilho (INSERT, UPDATE ou DELETE).
-- session_user grava quem conectou (ex.: app_reservas). "user" gravaria o
-- dono do banco, porque a escrita acontece dentro de uma function
-- SECURITY DEFINER.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_reserva_auditoria()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO log_reserva (reserva_id, operacao, status_novo, periodo_novo)
        VALUES (NEW.id, 'INSERCAO', NEW.status, NEW.periodo);
        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'ATIVA' AND NEW.status = 'CANCELADA' THEN
            INSERT INTO log_reserva (reserva_id, operacao, status_anterior, status_novo,
                                     periodo_anterior, periodo_novo)
            VALUES (NEW.id, 'CANCELAMENTO', OLD.status, NEW.status, OLD.periodo, NEW.periodo);
        ELSE
            INSERT INTO log_reserva (reserva_id, operacao, status_anterior, status_novo,
                                     periodo_anterior, periodo_novo)
            VALUES (NEW.id, 'ALTERACAO', OLD.status, NEW.status, OLD.periodo, NEW.periodo);
        END IF;
        RETURN NEW;

    ELSE -- DELETE
        INSERT INTO log_reserva (reserva_id, operacao, status_anterior, periodo_anterior)
        VALUES (OLD.id, 'EXCLUSAO', OLD.status, OLD.periodo);
        RETURN OLD;
    END IF;
END
$$;

CREATE TRIGGER reserva_auditoria
    AFTER INSERT OR UPDATE OR DELETE
    ON reserva
    FOR EACH ROW
    EXECUTE FUNCTION trg_reserva_auditoria();
