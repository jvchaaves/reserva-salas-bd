"""Permissões da role app_reservas, auditoria, relatório e volume de dados."""

from __future__ import annotations

import psycopg
import pytest
from psycopg import errors

from conftest import criar, quando


# --- Segurança: app_reservas sem acesso às tabelas ---------------------------

@pytest.mark.parametrize("sql", [
    "SELECT * FROM reserva LIMIT 1",
    "SELECT * FROM usuario LIMIT 1",
    "SELECT * FROM log_reserva LIMIT 1",
    "INSERT INTO reserva (usuario_id, sala_id, periodo, finalidade) VALUES (3, 1, tstzrange(now(), now() + interval '1h'), 'x')",
    "UPDATE reserva SET status = 'CANCELADA'",
    "DELETE FROM log_reserva",
    "SELECT horas_disponiveis_mes(current_date)",        # function interna, sem EXECUTE
    "REFRESH MATERIALIZED VIEW mv_ocupacao_mensal",       # só o dono
    "CREATE TABLE invasora (id int)",                     # sem CREATE no schema
])
def test_app_nao_acessa_tabelas_nem_funcoes_internas(app, sql):
    with pytest.raises(errors.InsufficientPrivilege):
        app.execute(sql)


@pytest.mark.parametrize("view", [
    "v_agenda_dia", "v_reservas_usuario", "v_salas", "v_usuarios", "mv_ocupacao_mensal"])
def test_app_le_as_views(app, view):
    app.execute(f"SELECT * FROM {view} LIMIT 1").fetchall()


# --- Auditoria ------------------------------------------------------------------

def test_auditoria_registra_insercao_e_cancelamento(app, owner):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    app.execute("SELECT cancelar_reserva(%s, 3, 'teste')", (rid,))
    app.commit()
    try:
        logs = owner.execute(
            "SELECT operacao::text, usuario_banco, status_novo::text "
            "FROM log_reserva WHERE reserva_id=%s ORDER BY id", (rid,)).fetchall()
        assert logs == [("INSERCAO", "app_reservas", "ATIVA"),
                        ("CANCELAMENTO", "app_reservas", "CANCELADA")]
    finally:
        owner.execute("DELETE FROM reserva WHERE id=%s", (rid,))
        ops = owner.execute(
            "SELECT operacao::text FROM log_reserva WHERE reserva_id=%s ORDER BY id", (rid,)).fetchall()
        assert ops[-1] == ("EXCLUSAO",)  # o DELETE também é auditado
        owner.execute("DELETE FROM log_reserva WHERE reserva_id=%s", (rid,))
        owner.commit()


def test_tentativa_recusada_nao_gera_log(owner):
    antes = owner.execute("SELECT count(*) FROM log_reserva").fetchone()[0]
    with pytest.raises(psycopg.Error):
        criar(owner, 3, "REU-03", quando("08:00"), quando("09:00"), pessoas=99)
    owner.rollback()
    depois = owner.execute("SELECT count(*) FROM log_reserva").fetchone()[0]
    assert antes == depois


def test_toda_reserva_tem_log_de_insercao(owner):
    sem_log = owner.execute(
        "SELECT count(*) FROM reserva r WHERE NOT EXISTS "
        "(SELECT 1 FROM log_reserva l WHERE l.reserva_id = r.id AND l.operacao = 'INSERCAO')").fetchone()[0]
    assert sem_log == 0


# --- Relatório e volume ----------------------------------------------------------

def test_taxa_ocupacao_bate_com_a_materialized_view(owner):
    owner.execute("REFRESH MATERIALIZED VIEW mv_ocupacao_mensal")
    linhas = owner.execute(
        "SELECT sala_id, mes, taxa_ocupacao, taxa_ocupacao(sala_id, mes) "
        "FROM mv_ocupacao_mensal").fetchall()
    assert linhas
    divergentes = [l for l in linhas if l[2] != l[3]]
    assert divergentes == []


def test_taxa_ocupacao_nao_depende_do_fuso_da_sessao(owner):
    """O mês é sempre o de Fortaleza, mesmo se a sessão estiver em outro fuso."""
    owner.execute("REFRESH MATERIALIZED VIEW mv_ocupacao_mensal")
    owner.execute("SET LOCAL timezone = 'Asia/Tokyo'")
    diferentes = owner.execute(
        "SELECT count(*) FROM mv_ocupacao_mensal WHERE taxa_ocupacao <> taxa_ocupacao(sala_id, mes)"
    ).fetchone()[0]
    assert diferentes == 0


def test_taxa_ocupacao_calculo_manual(owner, novo_usuario):
    """Uma reserva de 15 h num mês de 30 dias (30 × 15 h = 450 h) dá 15/450 = 3,33 %."""
    sala = owner.execute(
        "INSERT INTO sala (codigo, nome, tipo, bloco, capacidade) "
        "VALUES ('TST-01', 'Sala teste', 'REUNIAO', 'Z', 10) RETURNING id").fetchone()[0]
    uid = novo_usuario()
    for dia in ("2025-06-02", "2025-06-03", "2025-06-04", "2025-06-05"):  # 4 h + 4 h + 4 h + 3 h
        fim = "11:00" if dia == "2025-06-05" else "12:00"
        owner.execute(
            "INSERT INTO reserva (usuario_id, sala_id, periodo, finalidade) "
            "VALUES (%s, %s, tstzrange((%s::date + time '08:00') AT TIME ZONE 'America/Fortaleza', "
            "(%s::date + %s::time) AT TIME ZONE 'America/Fortaleza'), 'x')",
            (uid, sala, dia, dia, fim))
    taxa = owner.execute("SELECT taxa_ocupacao(%s, '2025-06-01')", (sala,)).fetchone()[0]
    assert float(taxa) == 3.33


def test_volume_minimo_de_reservas(owner):
    assert owner.execute("SELECT count(*) FROM reserva").fetchone()[0] >= 10_000


def test_esquema_tem_ao_menos_cinco_tabelas(owner):
    n = owner.execute(
        "SELECT count(*) FROM information_schema.tables "
        "WHERE table_schema='public' AND table_type='BASE TABLE'").fetchone()[0]
    assert n >= 5
