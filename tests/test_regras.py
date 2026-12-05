"""Regras de negócio e integridade — todas garantidas pelo banco."""

from __future__ import annotations

from datetime import datetime, timedelta

import psycopg
import pytest
from psycopg import errors

from conftest import DIA_LIVRE, FUSO, criar, quando


# --- Criar e conflito (EXCLUDE USING gist) ----------------------------------

def test_cria_reserva_e_aparece_na_agenda(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    linhas = app.execute(
        "SELECT reserva_id, inicio::text, fim::text FROM v_agenda_dia WHERE sala_codigo='LAB-02' AND dia=%s",
        (DIA_LIVRE,),
    ).fetchall()
    assert (rid, "08:00:00", "10:00:00") in linhas


def test_sobreposicao_parcial_e_recusada(app, novo_usuario):
    criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    with pytest.raises(errors.RaiseException, match="Conflito de horário"):
        criar(app, 2, "LAB-02", quando("09:00"), quando("11:00"))


def test_reserva_contida_na_outra_e_recusada(app):
    criar(app, 3, "LAB-02", quando("08:00"), quando("12:00"))
    with pytest.raises(errors.RaiseException, match="Conflito de horário"):
        criar(app, 2, "LAB-02", quando("09:00"), quando("10:00"))


def test_horarios_encostados_nao_conflitam(app):
    """[08:00, 10:00) e [10:00, 12:00) não se sobrepõem: intervalo meio-aberto."""
    criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    criar(app, 2, "LAB-02", quando("10:00"), quando("12:00"))


def test_mesmo_horario_em_salas_diferentes_pode(app):
    criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    criar(app, 2, "LAB-03", quando("08:00"), quando("10:00"))


def test_insert_direto_tambem_respeita_exclude(owner, novo_usuario):
    """Mesmo sem a function, a constraint barra: a regra é do banco, não da function."""
    sala = owner.execute("SELECT id FROM sala WHERE codigo='LAB-02'").fetchone()[0]
    sql = ("INSERT INTO reserva (usuario_id, sala_id, periodo, finalidade) "
           "VALUES (%s, %s, tstzrange(%s, %s), 'direto')")
    owner.execute(sql, (novo_usuario(), sala, quando("08:00"), quando("10:00")))
    with pytest.raises(errors.ExclusionViolation):
        owner.execute(sql, (novo_usuario(), sala, quando("09:30"), quando("10:30")))


# --- Cancelamento ------------------------------------------------------------

def test_cancelar_libera_o_horario(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    app.execute("SELECT cancelar_reserva(%s, %s, %s)", (rid, 3, "mudou a aula"))
    criar(app, 2, "LAB-02", quando("08:00"), quando("10:00"))  # agora pode


def test_cancelar_reserva_de_outro_usuario_e_recusado(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    with pytest.raises(psycopg.Error, match="pertence a outro usuário"):
        app.execute("SELECT cancelar_reserva(%s, %s, NULL)", (rid, 2))


def test_admin_pode_cancelar_reserva_de_outro(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    app.execute("SELECT cancelar_reserva(%s, %s, NULL)", (rid, 1))
    st = app.execute("SELECT status::text FROM v_reservas_usuario WHERE reserva_id=%s", (rid,)).fetchone()[0]
    assert st == "CANCELADA"


def test_cancelar_duas_vezes_e_recusado(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("10:00"))
    app.execute("SELECT cancelar_reserva(%s, 3, NULL)", (rid,))
    with pytest.raises(psycopg.Error, match="já está cancelada"):
        app.execute("SELECT cancelar_reserva(%s, 3, NULL)", (rid,))


def test_nao_cancela_reserva_que_ja_aconteceu(app, owner):
    rid = owner.execute(
        "SELECT reserva_id FROM v_reservas_usuario WHERE situacao='REALIZADA' LIMIT 1").fetchone()[0]
    dono = owner.execute("SELECT usuario_id FROM reserva WHERE id=%s", (rid,)).fetchone()[0]
    with pytest.raises(psycopg.Error, match="já começou ou terminou"):
        app.execute("SELECT cancelar_reserva(%s, %s, NULL)", (rid, dono))


def test_reserva_cancelada_nao_pode_ser_reativada(owner):
    rid = criar(owner, 3, "LAB-02", quando("08:00"), quando("10:00"))
    owner.execute("SELECT cancelar_reserva(%s, 3, NULL)", (rid,))
    with pytest.raises(psycopg.Error):
        owner.execute("UPDATE reserva SET status='ATIVA', cancelada_em=NULL WHERE id=%s", (rid,))


# --- Trigger de regra de negócio ----------------------------------------------

def test_limite_de_tres_reservas_futuras(app, owner, novo_usuario):
    uid = novo_usuario()
    owner.commit()  # o app (outra conexão) precisa enxergar o usuário
    try:
        for h in ("08:00", "10:00", "12:00"):
            criar(app, uid, "LAB-04", quando(h), quando(h.replace(":00", ":30")))
        with pytest.raises(psycopg.Error, match="Limite atingido.*Cancele uma"):
            criar(app, uid, "LAB-04", quando("15:00"), quando("16:00"))
    finally:
        app.rollback()
        owner.execute("DELETE FROM usuario WHERE id=%s", (uid,))
        owner.commit()


def test_cancelar_abre_vaga_no_limite(app, owner, novo_usuario):
    uid = novo_usuario()
    ids = [criar(owner, uid, "LAB-04", quando(h), quando(h.replace(":00", ":30")))
           for h in ("08:00", "10:00", "12:00")]
    owner.execute("SELECT cancelar_reserva(%s, %s, NULL)", (ids[0], uid))
    criar(owner, uid, "LAB-04", quando("15:00"), quando("16:00"))


def test_capacidade_excedida(app):
    with pytest.raises(psycopg.Error, match="Capacidade excedida"):
        criar(app, 3, "REU-03", quando("08:00"), quando("09:00"), pessoas=9)  # REU-03 comporta 8


def test_duracao_maxima(app):
    with pytest.raises(psycopg.Error, match="Duração inválida"):
        criar(app, 3, "LAB-02", quando("08:00"), quando("12:30"))


def test_duracao_minima(app):
    with pytest.raises(psycopg.Error, match="Duração inválida"):
        criar(app, 3, "LAB-02", quando("08:00"), quando("08:15"))


@pytest.mark.parametrize("ini,fim", [("06:00", "08:00"), ("21:00", "22:30")])
def test_fora_do_horario_de_funcionamento(app, ini, fim):
    with pytest.raises(psycopg.Error, match="Fora do horário"):
        criar(app, 3, "LAB-02", quando(ini), quando(fim))


def test_sala_inativa(app):
    with pytest.raises(psycopg.Error, match="desativada"):
        criar(app, 3, "SALA-108", quando("08:00"), quando("09:00"))


def test_usuario_inativo(app):
    with pytest.raises(psycopg.Error, match="inativo"):
        criar(app, 4, "LAB-02", quando("08:00"), quando("09:00"))


def test_trigger_vale_para_insert_direto(owner):
    """A capacidade é checada pelo trigger, então nem o dono do banco escapa."""
    sala = owner.execute("SELECT id FROM sala WHERE codigo='REU-03'").fetchone()[0]
    with pytest.raises(psycopg.Error, match="Capacidade excedida"):
        owner.execute(
            "INSERT INTO reserva (usuario_id, sala_id, periodo, qtd_participantes, finalidade) "
            "VALUES (2, %s, tstzrange(%s, %s), 50, 'direto')",
            (sala, quando("08:00"), quando("09:00")))


# --- Validações da function -----------------------------------------------------

def test_reserva_no_passado(app):
    ontem = datetime.now(FUSO).replace(hour=8, minute=0, second=0, microsecond=0) - timedelta(days=1)
    with pytest.raises(psycopg.Error, match="passado"):
        criar(app, 3, "LAB-02", ontem, ontem + timedelta(hours=1))


def test_fim_antes_do_inicio(app):
    with pytest.raises(psycopg.Error, match="deve ser depois do início"):
        criar(app, 3, "LAB-02", quando("10:00"), quando("08:00"))


def test_sala_inexistente(app):
    with pytest.raises(psycopg.Error, match="não existe"):
        criar(app, 3, "XYZ-99", quando("08:00"), quando("09:00"))


@pytest.mark.parametrize("pessoas", [0, -3])
def test_participantes_deve_ser_positivo(app, pessoas):
    with pytest.raises(errors.RaiseException, match="participantes deve ser maior que zero"):
        criar(app, 3, "LAB-02", quando("08:00"), quando("09:00"), pessoas=pessoas)


def test_finalidade_longa_demais(app):
    with pytest.raises(errors.RaiseException, match="no máximo 200 caracteres"):
        criar(app, 3, "LAB-02", quando("08:00"), quando("09:00"), finalidade="a" * 201)


def test_motivo_de_cancelamento_longo_demais(app):
    rid = criar(app, 3, "LAB-02", quando("08:00"), quando("09:00"))
    with pytest.raises(errors.RaiseException, match="no máximo 200 caracteres"):
        app.execute("SELECT cancelar_reserva(%s, %s, %s)", (rid, 3, "a" * 201))


# --- Integridade declarativa (CHECK, DOMAIN, ENUM) ---------------------------------

def test_domain_email_invalido(owner):
    with pytest.raises(errors.CheckViolation):
        owner.execute("INSERT INTO usuario (nome, email, matricula) VALUES ('Fulano', 'sem-arroba', 'X1')")


def test_enum_status_invalido(owner):
    with pytest.raises(errors.InvalidTextRepresentation):
        owner.execute("UPDATE reserva SET status='PENDENTE' WHERE id=1")


def test_check_cancelamento_coerente(owner):
    with pytest.raises(errors.CheckViolation):
        owner.execute("UPDATE reserva SET cancelada_em=now() WHERE id=(SELECT min(id) FROM reserva WHERE status='ATIVA')")


@pytest.mark.parametrize("limites", ["[]", "(]", "()"])
def test_check_periodo_exige_intervalo_meio_aberto(owner, novo_usuario, limites):
    """Só [início, fim) é aceito: é o que deixa uma reserva começar quando a anterior termina."""
    sala = owner.execute("SELECT id FROM sala WHERE codigo='LAB-02'").fetchone()[0]
    with pytest.raises(errors.CheckViolation, match="ck_reserva_periodo"):
        owner.execute(
            "INSERT INTO reserva (usuario_id, sala_id, periodo, finalidade) "
            "VALUES (%s, %s, tstzrange(%s, %s, %s), 'direto')",
            (novo_usuario(), sala, quando("08:00"), quando("10:00"), limites))


def test_fk_restrict_impede_apagar_sala_com_reservas(owner):
    with pytest.raises(errors.ForeignKeyViolation):
        owner.execute("DELETE FROM sala WHERE codigo='LAB-01'")
