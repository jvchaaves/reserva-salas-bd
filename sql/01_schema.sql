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
