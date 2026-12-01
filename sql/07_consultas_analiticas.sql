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
