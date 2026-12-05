# Sistema de Reserva de Salas e Laboratórios

Projeto de Banco de Dados: interface web mínima em Python (FastAPI + psycopg 3, HTML gerado no servidor, SQL escrito à mão, sem ORM) cujo núcleo é o **PostgreSQL**. Conflito de horário, limite de reservas, capacidade, duração, auditoria e permissões são garantidos pelo banco. A aplicação só repassa as mensagens dele.

## Como rodar

Requisitos: PostgreSQL 16 e [uv](https://docs.astral.sh/uv/). Os comandos abaixo rodam em macOS, Linux e Windows (no Windows, pelo Git Bash).

| Sistema | Instalar o PostgreSQL 16 | Pasta dos binários |
| --- | --- | --- |
| macOS | `brew install postgresql@16` | `/opt/homebrew/opt/postgresql@16/bin` |
| Linux (Debian/Ubuntu) | `sudo apt install postgresql-16` | `/usr/lib/postgresql/16/bin` |
| Windows | `winget install PostgreSQL.PostgreSQL.16` | `C:\Program Files\PostgreSQL\16\bin` |

O `scripts/env.sh` procura os binários nessas pastas. Se o PostgreSQL estiver em outro lugar, informe a pasta antes de rodar os scripts, por exemplo `export PG_BIN="/caminho/do/postgresql/bin"`.

```bash
bash scripts/setup_db.sh
```

Cria um PostgreSQL só do projeto (pasta `.pgdata`, porta 55432), cria as roles e recria o banco `reservas` com schema, regras, views, segurança, carga de quase 12 mil reservas e índices. Pode rodar de novo quando quiser voltar ao estado inicial.

```bash
uv sync
```

```bash
uv run python app/web.py
```

Abra http://127.0.0.1:8000. Páginas: Agenda, Reservar, Cancelar, Ocupação e Minhas reservas. Quando o banco recusa algo, a mensagem do `RAISE EXCEPTION` aparece na tela como veio.

```bash
uv run pytest -q
```

```bash
bash scripts/stop_db.sh
```

Conexões (senhas de desenvolvimento): depois de `source scripts/env.sh`, use `psql "$OWNER_URL"` (dono) ou `psql "$APP_URL"` (aplicação).

## Mapa do enunciado → entrega

| Requisito | Onde |
| --- | --- |
| 4 funcionalidades (agenda, criar, cancelar, relatório) | `app/web.py` (interface web) |
| ≥ 5 tabelas, DER conceitual e lógico, 3FN | `sql/01_schema.sql`, `docs/modelagem.md` |
| PK, FK com ON DELETE justificado, UNIQUE, NOT NULL, CHECK, DOMAIN, ENUM | `sql/01_schema.sql`, `docs/modelagem.md` §3 |
| EXCLUDE USING gist + tstzrange | `sql/01_schema.sql` (`sem_conflito`) |
| Trigger de auditoria + trigger de regra de negócio | `sql/03_triggers.sql` |
| `criar_reserva(...)` e `taxa_ocupacao(sala, mes)` (+ `cancelar_reserva`) | `sql/02_funcoes.sql` |
| RAISE EXCEPTION com mensagens claras | `sql/02_funcoes.sql`, `sql/03_triggers.sql` |
| `v_agenda_dia`, `v_reservas_usuario`, MV de ocupação mensal | `sql/04_views.sql` |
| 5 consultas analíticas (JOIN, GROUP BY/HAVING, subconsulta, CTE, window) | `sql/07_consultas_analiticas.sql`, `docs/consultas.md` |
| ≥ 10 mil reservas com generate_series/random() | `sql/06_seed.sql` (11.955) |
| 2 índices + EXPLAIN ANALYZE antes/depois | `sql/08_indices.sql`, `scripts/explain_antes_depois.sh`, `docs/desempenho.md` |
| Duas sessões simultâneas | `docs/concorrencia.md`, `scripts/demo_concorrencia.py`, `tests/test_concorrencia.py` |
| Role `app_reservas` (só EXECUTE nas functions e SELECT nas views) | `sql/00_roles.sql`, `sql/05_seguranca.sql` |

## Estrutura

```
sql/       00_roles → 01_schema → 02_funcoes → 03_triggers → 04_views → 05_seguranca → 06_seed → 08_indices
           07_consultas_analiticas (rodar à parte)
app/       interface web (casca)
scripts/   setup, parada, EXPLAIN antes/depois, demo de concorrência
tests/     65 testes automatizados (regras do banco e interface web)
docs/      modelagem, desempenho, consultas, concorrência
```
