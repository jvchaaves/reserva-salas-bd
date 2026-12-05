# Modelagem

## 1. DER conceitual

Entidades e relacionamentos, sem tipos nem chaves físicas. O mesmo diagrama está exportado como imagem em [`img/der_conceitual.png`](img/der_conceitual.png).

```mermaid
erDiagram
    USUARIO ||--o{ RESERVA : "faz"
    SALA    ||--o{ RESERVA : "é reservada em"
    SALA    }o--o{ RECURSO : "possui (com quantidade)"
    RESERVA ||--o{ LOG_RESERVA : "é auditada por"
```

| Relacionamento | Cardinalidade | Leitura |
| --- | --- | --- |
| USUARIO — RESERVA | 1 : N | Um usuário faz zero ou mais reservas; cada reserva é de exatamente um usuário. |
| SALA — RESERVA | 1 : N | Uma sala tem zero ou mais reservas; cada reserva é de exatamente uma sala. |
| SALA — RECURSO | N : N | Uma sala tem vários recursos; um recurso existe em várias salas. O relacionamento tem atributo próprio (`quantidade`), por isso vira a tabela `sala_recurso`. |
| RESERVA — LOG_RESERVA | 1 : N | Cada reserva gera um ou mais registros de auditoria (inserção, cancelamento...). |

**Regra que não cabe no DER e é garantida por constraint:** duas reservas ATIVAS da mesma sala não podem ter períodos sobrepostos (`EXCLUDE USING gist`).

## 2. DER lógico (modelo relacional)

O mesmo diagrama está exportado como imagem em [`img/der_logico.png`](img/der_logico.png).

```mermaid
erDiagram
    usuario {
        serial id PK
        varchar nome "NOT NULL, CHECK >= 3 chars"
        email_institucional email "UNIQUE, DOMAIN"
        varchar matricula "UNIQUE"
        tipo_usuario tipo "ENUM"
        boolean ativo
        timestamptz criado_em
    }
    sala {
        serial id PK
        varchar codigo "UNIQUE"
        varchar nome
        tipo_sala tipo "ENUM"
        varchar bloco
        quantidade_positiva capacidade "DOMAIN, CHECK <= 500"
        boolean ativa
    }
    recurso {
        serial id PK
        varchar nome "UNIQUE"
        varchar descricao
    }
    sala_recurso {
        integer sala_id PK,FK "ON DELETE CASCADE"
        integer recurso_id PK,FK "ON DELETE RESTRICT"
        quantidade_positiva quantidade
    }
    reserva {
        serial id PK
        integer usuario_id FK "ON DELETE RESTRICT"
        integer sala_id FK "ON DELETE RESTRICT"
        tstzrange periodo "[inicio, fim)"
        quantidade_positiva qtd_participantes
        varchar finalidade
        status_reserva status "ENUM ATIVA/CANCELADA"
        timestamptz criada_em
        timestamptz cancelada_em
        varchar motivo_cancelamento
    }
    log_reserva {
        serial id PK
        integer reserva_id "sem FK (de propósito)"
        operacao_log operacao "ENUM"
        status_reserva status_anterior
        status_reserva status_novo
        tstzrange periodo_anterior
        tstzrange periodo_novo
        varchar usuario_banco
        timestamptz data_hora
    }
    usuario ||--o{ reserva : usuario_id
    sala    ||--o{ reserva : sala_id
    sala    ||--o{ sala_recurso : sala_id
    recurso ||--o{ sala_recurso : recurso_id
    reserva ||--o{ log_reserva : reserva_id
```

### Constraints de `reserva`

| Constraint | Tipo | O que garante |
| --- | --- | --- |
| `pk_reserva` | PRIMARY KEY | identidade |
| `usuario_id`, `sala_id` | FOREIGN KEY | reserva aponta para usuário e sala existentes |
| `ck_reserva_periodo` | CHECK | início e fim preenchidos, fim depois do início e intervalo meio-aberto `[início, fim)` (`lower_inc` e `NOT upper_inc`) |
| `ck_reserva_cancelamento` | CHECK | `cancelada_em` preenchido se e só se `status = 'CANCELADA'` |
| `sem_conflito` | EXCLUDE USING gist | nenhuma sobreposição (`&&`) de reservas ATIVAS na mesma sala (`=`) |
| `qtd_participantes` | DOMAIN `quantidade_positiva` | > 0 |
| `status` | ENUM `status_reserva` | só ATIVA ou CANCELADA |

Tipos criados: **ENUM** `status_reserva`, `tipo_usuario`, `tipo_sala`, `operacao_log`; **DOMAIN** `email_institucional` (formato de e-mail conferido com `LIKE`) e `quantidade_positiva` (> 0).

## 3. Justificativa dos `ON DELETE`

| FK | Ação | Por quê |
| --- | --- | --- |
| `reserva.usuario_id → usuario` | **RESTRICT** | Reserva é histórico e base do relatório. Apagar o usuário apagaria (CASCADE) ou deixaria órfão (SET NULL) esse histórico. Usuário que sai é **desativado** (`ativo = false`). |
| `reserva.sala_id → sala` | **RESTRICT** | Mesmo motivo: o relatório de ocupação perderia dados. Sala em reforma fica `ativa = false`. |
| `sala_recurso.sala_id → sala` | **CASCADE** | A associação "esta sala tem 2 projetores" não tem sentido sem a sala. Se uma sala sem reservas for removida, suas associações vão junto. |
| `sala_recurso.recurso_id → recurso` | **RESTRICT** | Apagar um tipo de recurso ainda instalado em salas é provavelmente um engano. Obriga a remover as associações antes, de forma consciente. |
| `log_reserva.reserva_id` | **sem FK** | Auditoria precisa sobreviver à exclusão do registro auditado. Com FK, ou o DELETE seria barrado (RESTRICT) ou o log seria apagado junto (CASCADE), e as duas coisas anulam a auditoria. |

## 4. Por que o esquema está na 3FN

**1FN — valores atômicos, sem grupos repetidos.** Cada coluna guarda um único valor. Os recursos da sala não ficam numa coluna "projetor, computadores": são linhas de `sala_recurso`. O `tstzrange` é um valor atômico do PostgreSQL (um intervalo), com operadores próprios (`&&`, `*`, `lower`, `upper`), assim como uma data é atômica apesar de ter dia/mês/ano.

**2FN — 1FN + nenhum atributo depende de parte da chave.** Só `sala_recurso` tem chave composta (`sala_id, recurso_id`), e seu único atributo não-chave, `quantidade`, depende da chave inteira: "quantos projetores *esta* sala tem". As demais tabelas têm chave simples, então já estão na 2FN.

**3FN — 2FN + nenhum atributo não-chave depende de outro atributo não-chave (sem dependência transitiva).**

- Em `reserva` não há `nome_sala`, `capacidade_sala` nem `nome_usuario`: eles dependem de `sala_id`/`usuario_id`, e não da reserva. Ficam em `sala` e `usuario` e chegam por JOIN.
- Não há colunas derivadas: `duracao`, `dia` e `situacao` (futura/realizada) são calculadas nas views. `situacao` muda sozinha com o tempo; gravá-la geraria inconsistência.
- Em `sala`, `capacidade`, `tipo` e `bloco` dependem só do `id`. (Se o bloco tivesse atributos próprios, como endereço ou responsável, viraria tabela; hoje é só um rótulo.)
- Em `usuario`, `email` e `matricula` são chaves candidatas (UNIQUE). Dependências entre chaves candidatas não violam a 3FN (a tabela está até na FNBC).

**Exceção consciente:** `log_reserva` guarda uma *cópia* do status e do período da reserva antes e depois de cada operação. Não é redundância a eliminar: auditoria é um retrato do passado e precisa ficar congelada mesmo que a reserva mude ou suma. A `mv_ocupacao_mensal` também é redundante de propósito: é cache de leitura, recalculado por `REFRESH`.

## 5. Onde cada regra mora

| Regra | Onde | Por quê ali |
| --- | --- | --- |
| Sem sobreposição na sala | `EXCLUDE` (constraint) | Declarativa, usa índice GiST e é segura sob concorrência |
| Período válido, cancelamento coerente | `CHECK` | Depende só da própria linha |
| E-mail válido, quantidades > 0 | `DOMAIN` | Regra reaproveitável por tipo |
| Duração 30 min–4 h, 07h–22h, capacidade, sala/usuário ativos, máximo 3 futuras | Trigger `reserva_regras` | Precisa consultar outras tabelas/linhas, o que CHECK não pode; vale para qualquer INSERT/UPDATE |
| Não reservar no passado, sala existe, mensagem clara de conflito | Function `criar_reserva` | É regra do *ato* de reservar. Se ficasse no trigger, impediria carregar histórico. |
| Só o dono/ADMIN cancela, só antes do início | Function `cancelar_reserva` | Depende de quem pede (parâmetro), que o trigger não conhece |
| Auditoria | Trigger `reserva_auditoria` | Não pode ser esquecida por nenhum caminho de escrita |
| App não toca em tabela | `GRANT`/`REVOKE` + `SECURITY DEFINER` | Menor privilégio |
