-- =====================================================================
-- 01_schema.sql — tipos, tabelas e restrições de integridade
-- =====================================================================
-- btree_gist permite usar "=" sobre inteiros dentro de um índice GiST,
-- necessário para o EXCLUDE (sala_id WITH =, periodo WITH &&).
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- ---------------------------------------------------------------------
-- Tipos: ENUMs (lista fixa de valores) e DOMAINs (tipo + restrição
-- reutilizável em várias colunas)
-- ---------------------------------------------------------------------
CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');
CREATE TYPE tipo_usuario   AS ENUM ('ALUNO', 'PROFESSOR', 'TECNICO', 'ADMIN');
CREATE TYPE tipo_sala      AS ENUM ('SALA_AULA', 'LABORATORIO', 'AUDITORIO', 'REUNIAO');
CREATE TYPE operacao_log   AS ENUM ('INSERCAO', 'ALTERACAO', 'CANCELAMENTO', 'EXCLUSAO');

CREATE DOMAIN email_institucional AS VARCHAR(120)
    CHECK (VALUE LIKE '%_@_%._%');

CREATE DOMAIN quantidade_positiva AS INTEGER
    CHECK (VALUE > 0);

-- ---------------------------------------------------------------------
-- usuario
-- ---------------------------------------------------------------------
CREATE TABLE usuario (
    id         SERIAL,
    nome       VARCHAR(120)        NOT NULL,
    email      email_institucional NOT NULL,
    matricula  VARCHAR(20)         NOT NULL,
    tipo       tipo_usuario        NOT NULL DEFAULT 'ALUNO',
    ativo      BOOLEAN             NOT NULL DEFAULT TRUE,
    criado_em  TIMESTAMPTZ         NOT NULL DEFAULT now(),
    CONSTRAINT pk_usuario PRIMARY KEY (id),
    CONSTRAINT uq_usuario_email UNIQUE (email),
    CONSTRAINT uq_usuario_matricula UNIQUE (matricula),
    CONSTRAINT ck_usuario_nome CHECK (length(trim(nome)) >= 3)
);

-- ---------------------------------------------------------------------
-- sala
-- ---------------------------------------------------------------------
CREATE TABLE sala (
    id          SERIAL,
    codigo      VARCHAR(20)          NOT NULL,      -- ex.: LAB-01
    nome        VARCHAR(100)         NOT NULL,
    tipo        tipo_sala            NOT NULL,
    bloco       VARCHAR(10)          NOT NULL,
    capacidade  quantidade_positiva  NOT NULL,
    ativa       BOOLEAN              NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_sala PRIMARY KEY (id),
    CONSTRAINT uq_sala_codigo UNIQUE (codigo),
    CONSTRAINT ck_sala_capacidade CHECK (capacidade <= 500)
);

-- ---------------------------------------------------------------------
-- recurso (projetor, computadores, ...)
-- ---------------------------------------------------------------------
CREATE TABLE recurso (
    id         SERIAL,
    nome       VARCHAR(60)  NOT NULL,
    descricao  VARCHAR(200),
    CONSTRAINT pk_recurso PRIMARY KEY (id),
    CONSTRAINT uq_recurso_nome UNIQUE (nome)
);

-- ---------------------------------------------------------------------
-- sala_recurso (relacionamento N:N entre sala e recurso, com atributo)
-- ON DELETE CASCADE na sala: a associação não existe sem a sala.
-- ON DELETE RESTRICT no recurso: não se apaga um tipo de recurso ainda
-- instalado em salas; obriga uma decisão explícita.
-- ---------------------------------------------------------------------
CREATE TABLE sala_recurso (
    sala_id     INTEGER             NOT NULL,
    recurso_id  INTEGER             NOT NULL,
    quantidade  quantidade_positiva NOT NULL DEFAULT 1,
    CONSTRAINT pk_sala_recurso PRIMARY KEY (sala_id, recurso_id),
    CONSTRAINT fk_sala_recurso_sala FOREIGN KEY (sala_id)
        REFERENCES sala (id) ON DELETE CASCADE,
    CONSTRAINT fk_sala_recurso_recurso FOREIGN KEY (recurso_id)
        REFERENCES recurso (id) ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- reserva
-- ON DELETE RESTRICT em usuario e sala: reserva é histórico. Usuário ou
-- sala que sai de uso é desativado (ativo = FALSE), nunca apagado.
-- periodo é um intervalo de tempo tstzrange meio-aberto [início, fim):
-- [08:00, 10:00) não conflita com [10:00, 12:00).
-- ---------------------------------------------------------------------
CREATE TABLE reserva (
    id                   SERIAL,
    usuario_id           INTEGER             NOT NULL,
    sala_id              INTEGER             NOT NULL,
    periodo              TSTZRANGE           NOT NULL,
    qtd_participantes    quantidade_positiva NOT NULL DEFAULT 1,
    finalidade           VARCHAR(200)        NOT NULL,
    status               status_reserva      NOT NULL DEFAULT 'ATIVA',
    criada_em            TIMESTAMPTZ         NOT NULL DEFAULT now(),
    cancelada_em         TIMESTAMPTZ,
    motivo_cancelamento  VARCHAR(200),
    CONSTRAINT pk_reserva PRIMARY KEY (id),
    CONSTRAINT fk_reserva_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (id) ON DELETE RESTRICT,
    CONSTRAINT fk_reserva_sala FOREIGN KEY (sala_id)
        REFERENCES sala (id) ON DELETE RESTRICT,
    -- início e fim preenchidos, o fim depois do início e intervalo
    -- meio-aberto [início, fim): o início faz parte da reserva, o fim não
    CONSTRAINT ck_reserva_periodo CHECK (
        lower(periodo) IS NOT NULL AND upper(periodo) IS NOT NULL
        AND lower(periodo) < upper(periodo)
        AND lower_inc(periodo) AND NOT upper_inc(periodo)
    ),
    -- cancelada_em preenchido se, e somente se, a reserva está cancelada
    CONSTRAINT ck_reserva_cancelamento CHECK (
        (status = 'CANCELADA' AND cancelada_em IS NOT NULL)
        OR (status = 'ATIVA' AND cancelada_em IS NULL)
    ),
    -- NÚCLEO DO PROJETO: duas reservas ATIVAS da mesma sala não podem se
    -- sobrepor (&&). As canceladas ficam de fora (WHERE), liberando o horário.
    CONSTRAINT sem_conflito EXCLUDE USING gist (
        sala_id WITH =,
        periodo WITH &&
    ) WHERE (status = 'ATIVA')
);

-- ---------------------------------------------------------------------
-- log_reserva (auditoria, preenchida só pelo trigger)
-- reserva_id SEM foreign key, de propósito: o log precisa continuar
-- existindo mesmo que a reserva seja apagada.
-- ---------------------------------------------------------------------
CREATE TABLE log_reserva (
    id                SERIAL,
    reserva_id        INTEGER        NOT NULL,
    operacao          operacao_log   NOT NULL,
    status_anterior   status_reserva,
    status_novo       status_reserva,
    periodo_anterior  TSTZRANGE,
    periodo_novo      TSTZRANGE,
    usuario_banco     VARCHAR(63)    NOT NULL DEFAULT session_user,
    data_hora         TIMESTAMPTZ    NOT NULL DEFAULT now(),
    CONSTRAINT pk_log_reserva PRIMARY KEY (id)
);
