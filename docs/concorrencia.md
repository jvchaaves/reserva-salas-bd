# Concorrência: duas sessões, mesmo horário

**Objetivo:** mostrar que dois usuários não conseguem reservar a mesma sala no mesmo horário, mesmo agindo ao mesmo tempo.

## Roteiro manual (dois terminais, ao vivo na apresentação)

Nos dois terminais:

```bash
source scripts/env.sh
psql "$APP_URL"
```

(Os dois entram como `app_reservas`, o mesmo usuário da aplicação.)

Escolha uma data futura sem reservas, por exemplo daqui a 40 dias, e troque `2027-01-12` abaixo por ela.

| Passo | Terminal A | Terminal B |
| --- | --- | --- |
| 1 | `BEGIN;` | |
| 2 | `SELECT criar_reserva(3, 'LAB-03', '2027-01-12 08:00-03', '2027-01-12 10:00-03', 5, 'Sessão A');` → retorna o id. **Não dê COMMIT.** | |
| 3 | | `BEGIN;` |
| 4 | | `SELECT criar_reserva(2, 'LAB-03', '2027-01-12 09:00-03', '2027-01-12 11:00-03', 5, 'Sessão B');` → **fica travado**, sem resposta |
| 5 | `COMMIT;` | |
| 6 | | Na hora, recebe: `ERROR: Conflito de horário: a sala LAB-03 acabou de ser reservada por outra pessoa entre 12/01/2027 09:00 e 11:00. Consulte a agenda da sala.` |
| 7 | | `ROLLBACK;` |

**Variação:** no passo 5, dê `ROLLBACK;` em A. Aí B **consegue** reservar (é só dar `COMMIT;` em B).

Para ver a espera durante o passo 4, abra um terceiro terminal como superusuário (`psql "${SU_URL%/postgres}/reservas"`):

```sql
SELECT pid, locktype, mode, granted FROM pg_locks WHERE NOT granted;
SELECT pid, wait_event_type, wait_event, left(query, 60) FROM pg_stat_activity WHERE wait_event_type = 'Lock';
```

Para limpar depois (como dono): `DELETE FROM reserva WHERE finalidade IN ('Sessão A', 'Sessão B');`

## Roteiro automatizado

```bash
uv run python scripts/demo_concorrencia.py
```

Resultado registrado (também em [`explain/concorrencia_saida.txt`](explain/concorrencia_saida.txt)):

```
=== Cenário 1: A confirma, B é recusada ===
[t= 0.01s] A: (pid 18624) BEGIN; SELECT criar_reserva(3, 'LAB-03', 2027-01-17 08h, 10h, ...)
[t= 0.02s] A: reserva 12052 inserida, transação AINDA ABERTA
[t= 0.02s] B: (pid 18625) BEGIN; SELECT criar_reserva(... LAB-03 9h–11h ...)  -> aguardando...
[t= 2.03s] --: pg_locks: pedidos de lock NÃO concedidos (pid, tipo, modo) = [(18625, 'transactionid', 'ShareLock')]
[t= 2.04s] A: COMMIT
[t= 2.04s] B: ERRO [23P01] Conflito de horário: a sala LAB-03 acabou de ser reservada por outra pessoa entre 17/01/2027 09:00 e 11:00. Consulte a agenda da sala.

=== Cenário 2: A desiste, B consegue ===
[t= 2.06s] A: (pid 18631) BEGIN; SELECT criar_reserva(3, 'LAB-03', 2027-01-17 08h, 10h, ...)
[t= 2.06s] A: reserva 12054 inserida, transação AINDA ABERTA
[t= 2.07s] B: (pid 18632) BEGIN; SELECT criar_reserva(... LAB-03 9h–11h ...)  -> aguardando...
[t= 4.08s] --: pg_locks: pedidos de lock NÃO concedidos (pid, tipo, modo) = [(18632, 'transactionid', 'ShareLock')]
[t= 4.08s] A: ROLLBACK (desistiu)
[t= 4.08s] B: COMMIT ok — reserva 12055 criada

(reservas da demonstração removidas)
```

Os mesmos cenários são testes automáticos em `tests/test_concorrencia.py`.

## O que aconteceu por dentro

1. A insere sua linha. O índice GiST da constraint `sem_conflito` recebe a entrada, mas a transação de A não terminou.
2. B tenta inserir e o PostgreSQL verifica o EXCLUDE: procura no índice GiST linhas da mesma sala com período sobreposto (`&&`). Encontra a de A, **ainda não confirmada**.
3. O banco não sabe se A vai confirmar ou desistir, então **não pode decidir agora**: B espera um `ShareLock` no `transactionid` de A (é o que `pg_locks` mostra).
4. A confirma → a linha de A passa a valer → a constraint `sem_conflito` recusa a linha de B (SQLSTATE `23P01`, `exclusion_violation`). A `criar_reserva` captura esse erro num bloco `EXCEPTION WHEN exclusion_violation` e o relança com `RAISE EXCEPTION` em português, mantendo o mesmo SQLSTATE e o nome da constraint. Num `INSERT` direto na tabela, sem a function, a mensagem seria a interna do PostgreSQL: `conflicting key value violates exclusion constraint "sem_conflito"`.

Repare que B passou pela conferência `IF EXISTS (...)` da `criar_reserva` sem ver conflito: quando B conferiu, a linha de A ainda não estava confirmada, e um SELECT não enxerga linhas não confirmadas de outra transação. Essa conferência serve só para dar a mensagem clara ("Conflito de horário: ...") no caso comum, sem concorrência. Quem garante a regra é o EXCLUDE.
5. Se A desiste → a linha de A some → não há conflito → B insere normalmente.

## Por que a validação na aplicação não funcionaria

Uma aplicação que fizesse "SELECT para ver se está livre, depois INSERT" teria uma **condição de corrida** (*check-then-act*): A e B fazem o SELECT ao mesmo tempo, os dois veem o horário livre e os dois inserem. Isso acontece mesmo com o nível de isolamento padrão (READ COMMITTED), porque um SELECT não enxerga linhas não confirmadas de outra transação. A constraint EXCLUDE resolve porque é verificada **no momento da escrita** e **usa o índice**, que enxerga também as entradas ainda não confirmadas.

## Bônus: limite de 3 reservas sob concorrência

O limite de 3 reservas futuras é verificado num trigger com `COUNT(*)`, e um COUNT tem a mesma corrida: duas transações do **mesmo** usuário contam 2 e ambas inserem a 3ª, e o usuário fica com 4. A solução está no trigger: `SELECT ... FROM usuario WHERE id = NEW.usuario_id FOR UPDATE` trava a linha do usuário e serializa os pedidos dele. Pedidos de usuários diferentes continuam em paralelo. Testado em `test_limite_de_reservas_nao_e_furado_por_concorrencia`.
