# Consultas analíticas

SQL completo em [`../sql/07_consultas_analiticas.sql`](../sql/07_consultas_analiticas.sql); saída completa em [`explain/consultas_saida.txt`](explain/consultas_saida.txt). Os números mudam um pouco a cada carga, porque as datas são relativas ao dia em que a carga roda.

| # | Pergunta de negócio | Recursos SQL |
| --- | --- | --- |
| C1 | Quais salas passaram de 400 h reservadas nos últimos 90 dias, e por quantos usuários diferentes? | `JOIN`, `GROUP BY`, `HAVING`, `count(DISTINCT)` |
| C2 | Quem reservou mais que a média, e qual a sala preferida de cada um? | subconsulta **escalar** (no HAVING) e **correlacionada** (no SELECT) |
| C3 | Qual o horário de pico de cada dia da semana? | **CTE** encadeada (`WITH por_faixa, pico`) |
| C4 | Ranking de ocupação das salas dentro de cada tipo no último mês, com variação sobre o mês anterior | **window functions** `RANK() OVER (PARTITION BY ...)` e `LAG()` |
| C5 | Quanto cada recurso é demandado e qual a fatia de cada um? (+ C5b: taxa de cancelamento por tipo de usuário) | JOIN pela tabela N:N, `sum() OVER ()` (window sem partição), `SUM(CASE ...)` |

## Leitura dos resultados (carga de 03/12/2026)

- **C1:** 11 salas passam de 400 h em 90 dias: os 7 laboratórios e as 4 salas de aula mais procuradas (415–551 h). O HAVING corta auditórios e salas de reunião, que são usados para eventos pontuais.
- **C2:** o topo tem entre 74 e 85 reservas por usuário, acima da média (~60). A subconsulta correlacionada roda uma vez por usuário do resultado, e por isso é a parte mais cara da consulta.
- **C3:** o pico muda conforme o dia (07h na segunda, 15h na terça, 17h na quarta...). Na quinta há empate entre 07h e 19h, e por isso o dia aparece duas vezes. Sábado tem cerca de 1/3 do volume.
- **C4:** `RANK()` reinicia a cada `sala_tipo` (PARTITION BY) e dá a mesma posição em caso de empate (LAB-04 e LAB-06 em 6º). `LAG()` busca a taxa do mês anterior **da mesma sala** (PARTITION BY sala_id ORDER BY mes). A SALA-108 está desativada e aparece com 0%, graças ao CROSS JOIN com a série de meses na visão materializada.
- **C5:** o Projetor responde por ~27% das horas reservadas, porque está em 13 salas. Videoconferência só existe em uma sala.
- **C5b:** o cancelamento fica entre 6% e 7% para todos os tipos, perto da taxa usada na carga (`random() < 0.07`).

## Diferenças que costumam cair na prova

- **WHERE vs HAVING:** WHERE filtra linhas **antes** de agrupar; HAVING filtra **grupos** depois do GROUP BY e pode usar agregados (`sum`, `count`).
- **Subconsulta escalar vs correlacionada:** a escalar roda uma vez e devolve um valor. A correlacionada referencia a consulta de fora (`u.id`) e é avaliada para cada linha.
- **CTE:** dá nome a um passo intermediário e deixa a consulta legível. No PG12+ uma CTE usada uma vez é "inlined" pelo planejador (não vira tabela temporária), salvo com `MATERIALIZED`.
- **Window function vs GROUP BY:** GROUP BY junta linhas e devolve uma por grupo. Window calcula sobre um conjunto de linhas **sem juntá-las**: cada linha continua no resultado com o valor calculado ao lado.
- **RANK vs DENSE_RANK vs ROW_NUMBER:** empate em 1º → RANK: 1,1,3; DENSE_RANK: 1,1,2; ROW_NUMBER: 1,2,3.
