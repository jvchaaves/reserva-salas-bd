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
