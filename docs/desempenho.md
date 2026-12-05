# Índices e EXPLAIN ANALYZE: antes e depois

Base: 11.955 reservas. Reproduzir: `bash scripts/explain_antes_depois.sh`. O script remove os dois índices, mede, cria os índices (`sql/08_indices.sql`) e mede de novo. Cada consulta roda duas vezes e só a segunda é registrada, para as duas medições partirem do mesmo cache. Os tempos variam alguns centésimos de milissegundo a cada execução; os planos (tipo de scan, páginas lidas) não. Os planos completos estão em [`explain/antes.txt`](explain/antes.txt) e [`explain/depois.txt`](explain/depois.txt). Os "prints" pedidos no trabalho estão em [`img/explain_antes.png`](img/explain_antes.png) e [`img/explain_depois.png`](img/explain_depois.png): são imagens geradas a partir desses dois arquivos de saída, com o mesmo conteúdo.

## Índices que já existiam (criados automaticamente)

| Índice | Origem |
| --- | --- |
| `pk_reserva` | PRIMARY KEY |
| `sem_conflito` | a constraint EXCLUDE cria um índice **GiST** em `(sala_id, periodo)` |

Por isso a agenda de uma sala (`WHERE sala_id = ? AND periodo && ?`) **já era rápida**: o índice do EXCLUDE serve a consulta. Os índices novos foram escolhidos para consultas que esse índice **não** atende.

> PostgreSQL não cria índice para FOREIGN KEY. `reserva.usuario_id` é FK e, sem índice, toda busca "reservas do usuário X" lia a tabela inteira.

## Índices criados

```sql
CREATE INDEX idx_reserva_usuario_inicio ON reserva (usuario_id, lower(periodo));
CREATE INDEX idx_reserva_inicio         ON reserva (lower(periodo));
```

## Resultados

| Consulta | Antes | Depois | Ganho | Plano antes → depois |
| --- | --- | --- | --- | --- |
| Q1: `v_reservas_usuario` de um usuário | 1,315 ms | 0,466 ms | ~3× | Seq Scan em reserva (descarta 11.882 linhas) → Bitmap Index Scan em `idx_reserva_usuario_inicio` |
| Q2: contagem de reservas futuras (a que o **trigger** faz a cada reserva) | 1,034 ms | 0,025 ms | ~41× | Seq Scan, 155 páginas lidas → Index Scan, **3 páginas** |
| Q3: reservas de uma semana em todas as salas | 1,853 ms | 0,306 ms | ~6× | Seq Scan → Bitmap Index Scan em `idx_reserva_inicio` |

### Q2 em detalhe (a mais importante)

Antes:
```
Aggregate (actual time=1.014..1.015 rows=1 loops=1)
  Buffers: shared hit=155
  ->  Seq Scan on reserva (actual time=0.996..1.003 rows=1 loops=1)
        Filter: ((usuario_id = 42) AND (status = 'ATIVA') AND (lower(periodo) > now()))
        Rows Removed by Filter: 11954
Execution Time: 1.034 ms
```

Depois:
```
Aggregate (actual time=0.011..0.011 rows=1 loops=1)
  Buffers: shared hit=3
  ->  Index Scan using idx_reserva_usuario_inicio on reserva (actual time=0.004..0.004 rows=1 loops=1)
        Index Cond: ((usuario_id = 42) AND (lower(periodo) > now()))
        Filter: (status = 'ATIVA')
Execution Time: 0.025 ms
```

## Análise

1. **Por que Q2 importa mais:** ela roda dentro do trigger `reserva_regras` a **cada** reserva criada. Sem índice, o custo de criar uma reserva cresce com o tamanho da tabela (O(n)). Com o índice composto, depende só de quantas reservas o usuário tem (O(log n)). Com 1 milhão de reservas, a diferença deixaria de ser décimos de milissegundo e passaria a dezenas de milissegundos por reserva, com a linha do usuário travada (FOR UPDATE) durante esse tempo.
2. **Por que composto `(usuario_id, lower(periodo))`:** a coluna de igualdade vem primeiro e a de intervalo/ordenação depois. Assim o mesmo índice atende `usuario_id = ?` sozinho (Q1) e `usuario_id = ? AND lower(periodo) > now()` (Q2) direto no `Index Cond`.
3. **Índice de expressão:** `lower(periodo)` só é usado se a consulta escrever exatamente `lower(periodo)`. Um filtro `periodo && tstzrange(...)` não usaria esse índice: usaria o GiST.
4. **Bitmap vs Index Scan:** em Q1 (73 linhas espalhadas pela tabela) o planejador escolheu Bitmap: junta os endereços, ordena por página e lê cada página uma vez. Em Q2 (1 linha) o Index Scan simples é mais barato.
5. **Com tabela pequena** (ex.: `sala`, 20 linhas) o Seq Scan continua sendo a melhor escolha: ler 1 página é mais barato que percorrer um índice. O planejador decide pelo custo estimado, e o `ANALYZE` mantém as estatísticas que ele usa.
6. **Custo dos índices:** cada INSERT/UPDATE em `reserva` passa a atualizar mais dois índices e eles ocupam disco. Vale aqui porque a leitura é muito mais frequente que a escrita.
