-- =====================================================================
-- 06_seed.sql — dados para testes e demonstração
-- =====================================================================
-- Recursos, 20 salas, 200 usuários e mais de 10 mil reservas geradas com
-- generate_series + random(). As datas são relativas a current_date, então
-- a carga funciona em qualquer dia: ~6 meses de passado + próximos dias.
-- setseed torna a sequência de random() reproduzível.
-- =====================================================================
SELECT setseed(0.2026);

-- ---------------------------------------------------------------------
-- Recursos
-- ---------------------------------------------------------------------
INSERT INTO recurso (nome, descricao) VALUES
    ('Projetor',               'Projetor multimídia com HDMI'),
    ('Computadores',           'Estações de trabalho para alunos'),
    ('Quadro branco',          'Quadro para pincel'),
    ('Ar-condicionado',        'Climatização'),
    ('Lousa digital',          'Tela interativa sensível ao toque'),
    ('Sistema de som',         'Caixas de som e microfone'),
    ('Bancada de eletrônica',  'Osciloscópio, fonte e gerador de sinais'),
    ('Videoconferência',       'Câmera, microfone de mesa e TV');

-- ---------------------------------------------------------------------
-- Salas (SALA-108 desativada, para testar a regra de sala inativa)
-- ---------------------------------------------------------------------
INSERT INTO sala (codigo, nome, tipo, bloco, capacidade, ativa) VALUES
    ('SALA-101', 'Sala de Aula 101',              'SALA_AULA',   'A', 50,  true),
    ('SALA-102', 'Sala de Aula 102',              'SALA_AULA',   'A', 50,  true),
    ('SALA-103', 'Sala de Aula 103',              'SALA_AULA',   'A', 40,  true),
    ('SALA-104', 'Sala de Aula 104',              'SALA_AULA',   'A', 40,  true),
    ('SALA-105', 'Sala de Aula 105',              'SALA_AULA',   'B', 60,  true),
    ('SALA-106', 'Sala de Aula 106',              'SALA_AULA',   'B', 60,  true),
    ('SALA-107', 'Sala de Aula 107',              'SALA_AULA',   'B', 45,  true),
    ('SALA-108', 'Sala de Aula 108 (em reforma)', 'SALA_AULA',   'B', 45,  false),
    ('LAB-01',   'Laboratório de Programação 1',  'LABORATORIO', 'C', 30,  true),
    ('LAB-02',   'Laboratório de Programação 2',  'LABORATORIO', 'C', 30,  true),
    ('LAB-03',   'Laboratório de Redes',          'LABORATORIO', 'C', 25,  true),
    ('LAB-04',   'Laboratório de Banco de Dados', 'LABORATORIO', 'C', 30,  true),
    ('LAB-05',   'Laboratório de Eletrônica',     'LABORATORIO', 'D', 20,  true),
    ('LAB-06',   'Laboratório de Física',         'LABORATORIO', 'D', 24,  true),
    ('LAB-07',   'Laboratório de Hardware',       'LABORATORIO', 'D', 20,  true),
    ('AUD-01',   'Auditório Central',             'AUDITORIO',   'E', 300, true),
    ('AUD-02',   'Miniauditório',                 'AUDITORIO',   'E', 120, true),
    ('REU-01',   'Sala de Reuniões 1',            'REUNIAO',     'F', 12,  true),
    ('REU-02',   'Sala de Reuniões 2',            'REUNIAO',     'F', 10,  true),
    ('REU-03',   'Sala de Videoconferência',      'REUNIAO',     'F', 8,   true);

-- ---------------------------------------------------------------------
-- sala_recurso (N:N)
-- ---------------------------------------------------------------------
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id, x.qtd
FROM (VALUES
    -- salas de aula: projetor, quadro, ar
    ('SALA-101','Projetor',1), ('SALA-101','Quadro branco',1), ('SALA-101','Ar-condicionado',2),
    ('SALA-102','Projetor',1), ('SALA-102','Quadro branco',1), ('SALA-102','Ar-condicionado',2),
    ('SALA-103','Quadro branco',1), ('SALA-103','Ar-condicionado',1),
    ('SALA-104','Projetor',1), ('SALA-104','Quadro branco',1),
    ('SALA-105','Projetor',1), ('SALA-105','Lousa digital',1), ('SALA-105','Ar-condicionado',2),
    ('SALA-106','Projetor',1), ('SALA-106','Quadro branco',2), ('SALA-106','Ar-condicionado',2),
    ('SALA-107','Projetor',1), ('SALA-107','Quadro branco',1),
    ('SALA-108','Quadro branco',1),
    -- laboratórios
    ('LAB-01','Computadores',30), ('LAB-01','Projetor',1), ('LAB-01','Ar-condicionado',2),
    ('LAB-02','Computadores',30), ('LAB-02','Projetor',1), ('LAB-02','Ar-condicionado',2),
    ('LAB-03','Computadores',25), ('LAB-03','Projetor',1), ('LAB-03','Quadro branco',1),
    ('LAB-04','Computadores',30), ('LAB-04','Lousa digital',1), ('LAB-04','Ar-condicionado',2),
    ('LAB-05','Bancada de eletrônica',10), ('LAB-05','Quadro branco',1),
    ('LAB-06','Bancada de eletrônica',6), ('LAB-06','Projetor',1),
    ('LAB-07','Computadores',10), ('LAB-07','Bancada de eletrônica',5),
    -- auditórios e reuniões
    ('AUD-01','Projetor',2), ('AUD-01','Sistema de som',1), ('AUD-01','Ar-condicionado',4),
    ('AUD-02','Projetor',1), ('AUD-02','Sistema de som',1), ('AUD-02','Ar-condicionado',2),
    ('REU-01','Projetor',1), ('REU-01','Quadro branco',1),
    ('REU-02','Quadro branco',1),
    ('REU-03','Videoconferência',1), ('REU-03','Ar-condicionado',1)
) AS x(codigo, recurso, qtd)
JOIN sala    s ON s.codigo = x.codigo
JOIN recurso r ON r.nome   = x.recurso;

-- ---------------------------------------------------------------------
-- Usuários: 4 fixos para a demonstração + 196 gerados (ids 5 a 200)
-- ---------------------------------------------------------------------
INSERT INTO usuario (nome, email, matricula, tipo, ativo) VALUES
    ('Administrador do Sistema', 'admin@reservas.edu.br',     'ADM0001', 'ADMIN',     true),  -- id 1
    ('Maria Oliveira',           'maria.oliveira@reservas.edu.br', 'PRF0002', 'PROFESSOR', true),  -- id 2
    ('Joao Pereira',             'joao.pereira@reservas.edu.br',   '20260003', 'ALUNO',     true),  -- id 3
    ('Carlos Inativo',           'carlos.inativo@reservas.edu.br', '20260004', 'ALUNO',     false); -- id 4

INSERT INTO usuario (nome, email, matricula, tipo, ativo)
SELECT
    N.nome || ' ' || SN.sobrenome,
    lower(N.nome) || '.' || lower(SN.sobrenome) || G.i || '@reservas.edu.br',
    CASE WHEN G.i % 5 = 0 THEN 'PRF' || lpad(G.i::TEXT, 4, '0')
         ELSE '2026' || lpad(G.i::TEXT, 4, '0') END,
    CASE WHEN G.i % 5 = 0  THEN 'PROFESSOR'::tipo_usuario
         WHEN G.i % 19 = 0 THEN 'TECNICO'::tipo_usuario
         ELSE 'ALUNO'::tipo_usuario END,
    TRUE
FROM generate_series(5, 200) AS G(i)
INNER JOIN (VALUES (0,'Ana'), (1,'Bruno'), (2,'Camila'), (3,'Diego'), (4,'Eduarda'),
                   (5,'Felipe'), (6,'Gabriela'), (7,'Henrique'), (8,'Isabela'), (9,'Lucas'),
                   (10,'Mariana'), (11,'Nicolas'), (12,'Paula'), (13,'Rafael'), (14,'Sofia'),
                   (15,'Thiago'), (16,'Vitoria'), (17,'Yuri'), (18,'Larissa'), (19,'Pedro'))
           AS N(k, nome) ON N.k = (G.i * 7) % 20
INNER JOIN (VALUES (0,'Silva'), (1,'Santos'), (2,'Souza'), (3,'Lima'), (4,'Costa'),
                   (5,'Ferreira'), (6,'Almeida'), (7,'Ribeiro'), (8,'Carvalho'), (9,'Gomes'),
                   (10,'Martins'), (11,'Araujo'), (12,'Rocha'), (13,'Barbosa'), (14,'Cavalcanti'))
           AS SN(k, sobrenome) ON SN.k = (G.i * 11) % 15;

-- ---------------------------------------------------------------------
-- Reservas PASSADAS em massa (~7 meses). Inseridas direto na tabela
-- (sem criar_reserva, que recusa datas passadas), mas o GATILHO de regras
-- e o EXCLUDE continuam valendo para cada linha.
-- Sem conflito por construção: cada sala usa faixas fixas de 2 h
-- (07, 09, ..., 19 h), e cada reserva cabe dentro da sua faixa (1 h ou 2 h).
-- Cada sala tem uma "popularidade" diferente, para o ranking ter graça.
-- Os usuários gerados (ids 5 a 200) estão todos ativos.
-- ---------------------------------------------------------------------
INSERT INTO reserva (usuario_id, sala_id, periodo, qtd_participantes, finalidade,
                     status, criada_em, cancelada_em, motivo_cancelamento)
SELECT
    E.usuario_id,
    E.sala_id,
    tstzrange(E.inicio, E.inicio + E.horas * INTERVAL '1 hour', '[)'),
    E.participantes,
    F.finalidade,
    CASE WHEN E.cancelada THEN 'CANCELADA'::status_reserva ELSE 'ATIVA'::status_reserva END,
    E.inicio - (1 + E.antecedencia) * INTERVAL '1 day',
    CASE WHEN E.cancelada THEN E.inicio - INTERVAL '5 hours' END,
    CASE WHEN E.cancelada THEN 'Evento remarcado' END
FROM (
    SELECT C.sala_id,
           (C.dia + C.hora * INTERVAL '1 hour') AT TIME ZONE 'America/Fortaleza' AS inicio,
           CASE WHEN random() < 0.7 THEN 2 ELSE 1 END                          AS horas,
           5 + floor(random() * 196)::INTEGER                                  AS usuario_id,
           1 + floor(random() * C.capacidade)::INTEGER                         AS participantes,
           floor(random() * 8)::INTEGER                                        AS k_finalidade,
           floor(random() * 14)::INTEGER                                       AS antecedencia,
           random() < 0.07                                                     AS cancelada
    FROM (
        SELECT S.id AS sala_id, S.capacidade, D::DATE AS dia, H AS hora,
               extract(isodow FROM D) AS dia_semana,
               CASE S.tipo WHEN 'LABORATORIO' THEN 0.80
                           WHEN 'SALA_AULA'   THEN 0.65
                           WHEN 'AUDITORIO'   THEN 0.30
                           ELSE 0.50 END - (S.id % 4) * 0.05 AS popularidade
        FROM sala S
        CROSS JOIN generate_series(current_date - 210, current_date - 1, INTERVAL '1 day') AS D
        CROSS JOIN generate_series(7, 19, 2) AS H
        WHERE S.ativa
    ) C
    WHERE C.dia_semana < 7                                            -- sem domingos
      AND random() < C.popularidade * CASE WHEN C.dia_semana = 6 THEN 0.3 ELSE 1 END
) E
INNER JOIN (VALUES (0,'Aula'), (1,'Monitoria'), (2,'Reunião de projeto'), (3,'Prova'),
                   (4,'Defesa de TCC'), (5,'Grupo de estudos'), (6,'Minicurso'), (7,'Palestra'))
           AS F(k, finalidade) ON F.k = E.k_finalidade;

-- ---------------------------------------------------------------------
-- Reservas FUTURAS da demonstração, pelo caminho oficial (criar_reserva).
-- ---------------------------------------------------------------------
SELECT criar_reserva(2, 'LAB-01', (current_date + 1 + TIME '08:00') AT TIME ZONE 'America/Fortaleza',
                     (current_date + 1 + TIME '10:00') AT TIME ZONE 'America/Fortaleza', 25, 'Aula de Banco de Dados');
SELECT criar_reserva(2, 'LAB-01', (current_date + 1 + TIME '14:00') AT TIME ZONE 'America/Fortaleza',
                     (current_date + 1 + TIME '16:00') AT TIME ZONE 'America/Fortaleza', 25, 'Laboratório de SQL');
SELECT criar_reserva(3, 'LAB-01', (current_date + 1 + TIME '10:00') AT TIME ZONE 'America/Fortaleza',
                     (current_date + 1 + TIME '11:30') AT TIME ZONE 'America/Fortaleza', 6,  'Grupo de estudos');

-- ---------------------------------------------------------------------
-- Demais reservas FUTURAS (próximos 14 dias), também sem conflito por
-- construção: no máximo uma reserva por sala e dia, às 09:00 ou às 14:00.
-- ROW_NUMBER() distribui os usuários 5..200 em rodízio, então ninguém
-- passa do limite de 3 reservas futuras. O gatilho confere cada linha.
-- ---------------------------------------------------------------------
INSERT INTO reserva (usuario_id, sala_id, periodo, qtd_participantes, finalidade)
SELECT
    5 + (ROW_NUMBER() OVER (ORDER BY C.dia, C.sala_id) - 1) % 196,
    C.sala_id,
    tstzrange((C.dia + C.hora * INTERVAL '1 hour') AT TIME ZONE 'America/Fortaleza',
              (C.dia + (C.hora + 2) * INTERVAL '1 hour') AT TIME ZONE 'America/Fortaleza', '[)'),
    1 + floor(random() * least(C.capacidade, 20))::INTEGER,
    'Reserva gerada na carga'
FROM (
    SELECT S.id AS sala_id, S.codigo, S.capacidade, D::DATE AS dia,
           CASE WHEN (S.id + extract(day FROM D)::INTEGER) % 2 = 0 THEN 9 ELSE 14 END AS hora
    FROM sala S
    CROSS JOIN generate_series(current_date + 1, current_date + 14, INTERVAL '1 day') AS D
    WHERE S.ativa
      AND extract(isodow FROM D) < 7
      AND random() < 0.5
) C
WHERE NOT (C.codigo = 'LAB-01' AND C.dia = current_date + 1);   -- LAB-01 amanhã é da demonstração

-- Materializa o relatório e atualiza as estatísticas usadas pelo planejador.
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
ANALYZE usuario, sala, recurso, sala_recurso, reserva, log_reserva, mv_ocupacao_mensal;
