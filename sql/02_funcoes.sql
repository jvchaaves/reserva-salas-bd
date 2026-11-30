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
