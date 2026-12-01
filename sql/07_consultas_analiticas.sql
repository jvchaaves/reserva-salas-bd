-- =====================================================================
-- 07_consultas_analiticas.sql — 5 consultas documentadas
-- Recursos cobertos: JOIN, GROUP BY/HAVING, subconsulta, CTE, window function.
-- Rodar como reservas_owner. Resultados comentados em docs/consultas.md.
-- =====================================================================

-- ---------------------------------------------------------------------
-- C1 — JOIN + GROUP BY + HAVING
-- Pergunta: quais salas passaram de 400 horas reservadas nos últimos 90
-- dias, e quantos usuários diferentes as usaram?
-- ---------------------------------------------------------------------
-- @C1
SELECT s.codigo,
       s.tipo,
       count(*)                                                              AS reservas,
       count(DISTINCT r.usuario_id)                                          AS usuarios_distintos,
       round(sum(extract(epoch FROM upper(r.periodo) - lower(r.periodo))) / 3600, 1) AS horas
FROM reserva r
JOIN sala s ON s.id = r.sala_id
WHERE r.status = 'ATIVA'
  AND lower(r.periodo) >= current_date - 90
  AND lower(r.periodo) <  current_date
GROUP BY s.codigo, s.tipo
HAVING sum(extract(epoch FROM upper(r.periodo) - lower(r.periodo))) / 3600 > 400
ORDER BY horas DESC;

-- ---------------------------------------------------------------------
-- C2 — SUBCONSULTA (escalar e correlacionada)
-- Pergunta: quais usuários fizeram mais reservas que a média geral, e qual
-- a sala preferida de cada um?
-- ---------------------------------------------------------------------
-- @C2
SELECT u.matricula,
       u.nome,
       u.tipo,
       count(*) AS reservas,
       (SELECT s2.codigo                                -- correlacionada: depende de u.id
          FROM reserva r2 JOIN sala s2 ON s2.id = r2.sala_id
         WHERE r2.usuario_id = u.id
         GROUP BY s2.codigo
         ORDER BY count(*) DESC, s2.codigo
         LIMIT 1)                     AS sala_preferida
FROM usuario u
JOIN reserva r ON r.usuario_id = u.id
GROUP BY u.id, u.matricula, u.nome, u.tipo
HAVING count(*) > (SELECT avg(qtd)                       -- escalar: média por usuário
                     FROM (SELECT count(*) AS qtd FROM reserva GROUP BY usuario_id) t)
ORDER BY reservas DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- C3 — CTE (WITH)
-- Pergunta: qual o horário de pico por dia da semana? (faixa horária com
-- mais reservas ativas em cada dia, considerando só o histórico realizado)
-- ---------------------------------------------------------------------
-- @C3
WITH por_faixa AS (
    SELECT extract(isodow FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int AS dia_semana,
           extract(hour   FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int AS hora,
           count(*) AS reservas
    FROM reserva
    WHERE status = 'ATIVA'
      AND upper(periodo) < now()          -- só o que já aconteceu
    GROUP BY extract(isodow FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int,
             extract(hour   FROM lower(periodo) AT TIME ZONE 'America/Fortaleza')::int
),
pico AS (
    SELECT dia_semana, max(reservas) AS maximo
    FROM por_faixa
    GROUP BY dia_semana
)
SELECT CASE f.dia_semana WHEN 1 THEN 'seg' WHEN 2 THEN 'ter' WHEN 3 THEN 'qua'
                         WHEN 4 THEN 'qui' WHEN 5 THEN 'sex' WHEN 6 THEN 'sáb'
                         ELSE 'dom' END                                AS dia,
       lpad(f.hora::text, 2, '0') || 'h'                                AS faixa_de_pico,
       f.reservas
FROM por_faixa f
JOIN pico p ON p.dia_semana = f.dia_semana AND p.maximo = f.reservas
ORDER BY f.dia_semana, f.hora;

-- ---------------------------------------------------------------------
-- C4 — WINDOW FUNCTIONS: RANK() e LAG()
-- Pergunta: ranking de ocupação das salas dentro de cada tipo no último
-- mês fechado, com a variação em relação ao mês anterior.
-- ---------------------------------------------------------------------
-- @C4
WITH mensal AS (
    SELECT sala_codigo, sala_tipo, mes, taxa_ocupacao,
           LAG(taxa_ocupacao) OVER (PARTITION BY sala_id ORDER BY mes) AS taxa_mes_anterior
    FROM mv_ocupacao_mensal
)
SELECT sala_tipo,
       RANK() OVER (PARTITION BY sala_tipo ORDER BY taxa_ocupacao DESC) AS posicao,
       sala_codigo,
       taxa_ocupacao,
       round(taxa_ocupacao - taxa_mes_anterior, 2)                      AS variacao_pp
FROM mensal
WHERE mes = date_trunc('month', current_date - interval '1 month')::date
ORDER BY sala_tipo, posicao;

-- ---------------------------------------------------------------------
-- C5 — JOIN N:N + CTE + window (participação percentual)
-- Pergunta: quanto cada recurso é demandado (horas em salas que o têm) e
-- qual a taxa de cancelamento por tipo de usuário?
-- ---------------------------------------------------------------------
-- @C5
WITH horas_por_recurso AS (
    SELECT rc.nome AS recurso,
           count(DISTINCT sr.sala_id) AS salas_com_recurso,
           round(sum(extract(epoch FROM upper(r.periodo) - lower(r.periodo))) / 3600) AS horas
    FROM recurso rc
    JOIN sala_recurso sr ON sr.recurso_id = rc.id
    JOIN reserva r       ON r.sala_id = sr.sala_id AND r.status = 'ATIVA'
    GROUP BY rc.nome
)
SELECT recurso,
       salas_com_recurso,
       horas,
       round(100.0 * horas / sum(horas) OVER (), 1) AS pct_do_total
FROM horas_por_recurso
ORDER BY horas DESC;

-- @C5b
SELECT u.tipo,
       count(*)                                              AS reservas,
       SUM(CASE WHEN r.status = 'CANCELADA' THEN 1 ELSE 0 END) AS canceladas,
       round(100.0 * SUM(CASE WHEN r.status = 'CANCELADA' THEN 1 ELSE 0 END) / count(*), 1) AS pct_cancelamento
FROM reserva r
JOIN usuario u ON u.id = r.usuario_id
GROUP BY u.tipo
ORDER BY pct_cancelamento DESC;
